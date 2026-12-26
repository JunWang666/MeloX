import CoreML
import Foundation

nonisolated enum VocalSeparatorModelError: Error {
    case modelNotFound
    case invalidOutput
}

/// Thread-safe lazy loader & serialized inference runner for the bundled
/// MDX-Net CoreML model (`MDXVocalSeparator.mlpackage` -> `.mlmodelc`).
/// Sharing one instance across both AutoMix decks avoids duplicating model
/// weights in memory on iOS.
nonisolated final class VocalSeparatorModelStore: @unchecked Sendable {
    static let shared = VocalSeparatorModelStore()

    private let lock = NSLock()
    private var model: MLModel?
    private var cachedDimT: Int?
    private var didFailToLoad = false
    private var customModelURL: URL?

    private init() {}

    /// Optional override used by standalone verification harnesses.
    func setModelURL(_ url: URL?) {
        lock.lock()
        defer { lock.unlock() }
        customModelURL = url
        model = nil
        cachedDimT = nil
        didFailToLoad = false
    }

    var isAvailable: Bool {
        lock.lock()
        defer { lock.unlock() }
        if model != nil { return true }
        if didFailToLoad { return false }
        return resolveModelURL() != nil
    }

    func dimT() throws -> Int {
        let (_, dimT) = try loadModelAndDimT()
        return dimT
    }

    func preload() throws {
        _ = try loadModelAndDimT()
    }

    func predict(spectrogram: MLMultiArray) throws -> MLMultiArray {
        lock.lock()
        defer { lock.unlock() }
        let loaded = try loadModelLocked().0
        let input = try MLDictionaryFeatureProvider(dictionary: [
            "spectrogram": MLFeatureValue(multiArray: spectrogram),
        ])
        let output = try loaded.prediction(from: input)
        guard let result = output.featureValue(for: "vocal_spectrogram")?.multiArrayValue else {
            throw VocalSeparatorModelError.invalidOutput
        }
        return result
    }

    private func loadModelAndDimT() throws -> (MLModel, Int) {
        lock.lock()
        defer { lock.unlock() }
        return try loadModelLocked()
    }

    private func loadModelLocked() throws -> (MLModel, Int) {
        if let model, let cachedDimT {
            return (model, cachedDimT)
        }
        guard let url = resolveModelURL() else {
            didFailToLoad = true
            throw VocalSeparatorModelError.modelNotFound
        }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        let loaded: MLModel
        do {
            loaded = try MLModel(contentsOf: url, configuration: configuration)
        } catch {
            // Fall back to CPU+GPU if ANE compilation fails on a given OS/device.
            configuration.computeUnits = .cpuAndGPU
            loaded = try MLModel(contentsOf: url, configuration: configuration)
        }
        let shape = loaded.modelDescription.inputDescriptionsByName["spectrogram"]?
            .multiArrayConstraint?.shape.map(\.intValue)
        let dimT = (shape?.count == 4 && shape![3] > 0) ? shape![3] : MDXSTFTProcessor.defaultDimT
        model = loaded
        cachedDimT = dimT
        didFailToLoad = false
        return (loaded, dimT)
    }

    private func resolveModelURL() -> URL? {
        if let customModelURL {
            return FileManager.default.fileExists(atPath: customModelURL.path) ? customModelURL : nil
        }
        return Bundle.main.url(forResource: "MDXVocalSeparator", withExtension: "mlmodelc")
    }
}
