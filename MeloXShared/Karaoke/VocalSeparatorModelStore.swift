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
///
/// Lock separation:
/// - `stateLock` guards only fast availability/URL metadata and is NEVER held
///   during CoreML compilation or inference so callers querying `isAvailable`
///   never stall behind ongoing separation.
/// - `inferenceLock` serializes model loading and prediction calls.
nonisolated final class VocalSeparatorModelStore: @unchecked Sendable {
    static let shared = VocalSeparatorModelStore()

    private let stateLock = NSLock()
    private let inferenceLock = NSLock()

    private var model: MLModel?
    private var cachedDimT: Int?
    private var hasLoadedModel = false
    private var didFailToLoad = false
    private var customModelURL: URL?
    private var cachedURLAvailable: Bool?

    private init() {}

    /// Optional override used by standalone verification harnesses.
    func setModelURL(_ url: URL?) {
        stateLock.lock()
        customModelURL = url
        hasLoadedModel = false
        didFailToLoad = false
        cachedURLAvailable = nil
        stateLock.unlock()

        inferenceLock.lock()
        model = nil
        cachedDimT = nil
        inferenceLock.unlock()
    }

    var isAvailable: Bool {
        stateLock.lock()
        if hasLoadedModel {
            stateLock.unlock()
            return true
        }
        if didFailToLoad {
            stateLock.unlock()
            return false
        }
        if let cachedURLAvailable {
            stateLock.unlock()
            return cachedURLAvailable
        }
        let custom = customModelURL
        stateLock.unlock()

        let available = Self.resolveModelURL(customModelURL: custom) != nil
        stateLock.lock()
        if customModelURL == custom {
            cachedURLAvailable = available
        }
        stateLock.unlock()
        return available
    }

    func dimT() throws -> Int {
        let (_, dimT) = try loadModelAndDimT()
        return dimT
    }

    func preload() throws {
        _ = try loadModelAndDimT()
    }

    func predict(spectrogram: MLMultiArray) throws -> MLMultiArray {
        inferenceLock.lock()
        defer { inferenceLock.unlock() }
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
        inferenceLock.lock()
        defer { inferenceLock.unlock() }
        return try loadModelLocked()
    }

    private func loadModelLocked() throws -> (MLModel, Int) {
        if let model, let cachedDimT {
            return (model, cachedDimT)
        }
        stateLock.lock()
        let custom = customModelURL
        stateLock.unlock()

        guard let url = Self.resolveModelURL(customModelURL: custom) else {
            stateLock.lock()
            if customModelURL == custom {
                didFailToLoad = true
                cachedURLAvailable = false
            }
            stateLock.unlock()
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
        stateLock.lock()
        if customModelURL == custom {
            hasLoadedModel = true
            didFailToLoad = false
            cachedURLAvailable = true
        }
        stateLock.unlock()
        return (loaded, dimT)
    }

    private static func resolveModelURL(customModelURL: URL?) -> URL? {
        if let customModelURL {
            return FileManager.default.fileExists(atPath: customModelURL.path) ? customModelURL : nil
        }
        return Bundle.main.url(forResource: "MDXVocalSeparator", withExtension: "mlmodelc")
    }
}
