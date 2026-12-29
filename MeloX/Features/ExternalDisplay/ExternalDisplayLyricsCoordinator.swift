import Observation
import OSLog
import SwiftUI
import UIKit

private let externalDisplayLogger = Logger(
    subsystem: "com.gouzuang.meloX",
    category: "ExternalDisplay"
)

@MainActor
@Observable
final class ExternalDisplayLyricsCoordinator {
    static let shared = ExternalDisplayLyricsCoordinator()

    private(set) var isExternalDisplayConnected = false
    private(set) var isCastingLyrics = false

    @ObservationIgnored
    private weak var connectedScene: UIWindowScene?

    @ObservationIgnored
    private weak var sceneDelegate: ExternalDisplaySceneDelegate?

    @ObservationIgnored
    private var externalWindow: UIWindow?

    @ObservationIgnored
    private var settings: AppSettings?

    @ObservationIgnored
    private var player: PlayerStore?

    @ObservationIgnored
    private var lyricsStore: LyricsStore?

    @ObservationIgnored
    private var library: LibraryStore?

    @ObservationIgnored
    private var observers: [NSObjectProtocol] = []

    nonisolated static func isExternalDisplayRole(_ role: UISceneSession.Role) -> Bool {
        role == .windowExternalDisplayNonInteractive
            || role.rawValue == "UIWindowSceneSessionRoleExternalDisplay"
    }

    private init() {}

    func configure(
        settings: AppSettings,
        player: PlayerStore,
        lyricsStore: LyricsStore,
        library: LibraryStore
    ) {
        self.settings = settings
        self.player = player
        self.lyricsStore = lyricsStore
        self.library = library

        if #available(iOS 27.0, *) {
            return
        }

        installObserversIfNeeded()
        refreshConnectedScenes()
    }

    func updateAccessoryAvailability(_ isAvailable: Bool) {
        isExternalDisplayConnected = isAvailable
        if !isAvailable {
            isCastingLyrics = false
        }
        externalDisplayLogger.info("External display accessory available: \(isAvailable)")
    }

    func updateAccessoryPresentation(_ isPresenting: Bool) {
        isCastingLyrics = isPresenting
        externalDisplayLogger.info("External display accessory presenting: \(isPresenting)")
    }

    func sceneDidConnect(
        _ windowScene: UIWindowScene,
        delegate: ExternalDisplaySceneDelegate? = nil
    ) {
        connectedScene = windowScene
        if let delegate {
            sceneDelegate = delegate
        } else if let attached = windowScene.delegate as? ExternalDisplaySceneDelegate {
            sceneDelegate = attached
        }
        isExternalDisplayConnected = true
        synchronizeWindow()
    }

    func sceneDidDisconnect(_ windowScene: UIWindowScene) {
        guard connectedScene === windowScene || externalWindow?.windowScene === windowScene else {
            return
        }
        tearDownWindow()
        connectedScene = nil
        sceneDelegate = nil
        isExternalDisplayConnected = false
        refreshConnectedScenes()
    }

    func refreshConnectedScenes() {
        if #available(iOS 27.0, *) {
            if settings?.externalDisplayLyricsEnabled != true {
                isCastingLyrics = false
            }
            return
        }

        let externalScene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { Self.isExternalDisplayRole($0.session.role) }

        if let externalScene {
            connectedScene = externalScene
            if let attached = externalScene.delegate as? ExternalDisplaySceneDelegate {
                sceneDelegate = attached
            }
            isExternalDisplayConnected = true
        } else {
            connectedScene = nil
            sceneDelegate = nil
            isExternalDisplayConnected = false
        }
        synchronizeWindow()
    }

    func synchronizeWindow() {
        if #available(iOS 27.0, *) {
            if settings?.externalDisplayLyricsEnabled != true {
                isCastingLyrics = false
            }
            return
        }

        if connectedScene == nil {
            let externalScene = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first { Self.isExternalDisplayRole($0.session.role) }
            if let externalScene {
                connectedScene = externalScene
                if let attached = externalScene.delegate as? ExternalDisplaySceneDelegate {
                    sceneDelegate = attached
                }
                isExternalDisplayConnected = true
            }
        }

        guard let settings,
              let player,
              let lyricsStore,
              let library,
              let scene = connectedScene else {
            if connectedScene == nil {
                tearDownWindow()
            }
            return
        }

        // Default OFF: do NOT create or attach any UIWindow so iPadOS keeps normal external display behavior.
        guard settings.externalDisplayLyricsEnabled else {
            tearDownWindow()
            return
        }

        if let existing = externalWindow, existing.windowScene === scene {
            existing.frame = scene.coordinateSpace.bounds
            existing.isHidden = false
            sceneDelegate?.window = existing
            isCastingLyrics = true
            return
        }

        tearDownWindow()

        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.overrideUserInterfaceStyle = .dark
        window.backgroundColor = .black

        let rootView = ExternalDisplayLyricsView()
            .environment(settings)
            .environment(player)
            .environment(lyricsStore)
            .environment(library)
            .environment(\.effectiveLyricsRefreshRate, settings.lyricsRefreshRate)
            .environment(\.locale, settings.appLanguage.locale)
            .tint(.red)
            .preferredColorScheme(.dark)

        let hostingController = UIHostingController(rootView: rootView)
        hostingController.view.backgroundColor = .black
        window.rootViewController = hostingController

        externalWindow = window
        sceneDelegate?.window = window
        window.isHidden = false
        window.makeKeyAndVisible()
        isCastingLyrics = true
    }

    private func installObserversIfNeeded() {
        guard observers.isEmpty else { return }
        let names: [Notification.Name] = [
            UIScene.willConnectNotification,
            UIScene.didActivateNotification,
            UIScene.didDisconnectNotification,
            UIScreen.didConnectNotification,
            UIScreen.didDisconnectNotification,
        ]
        let center = NotificationCenter.default
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshConnectedScenes()
                }
            }
        }
    }

    private func tearDownWindow() {
        guard let window = externalWindow else {
            sceneDelegate?.window = nil
            isCastingLyrics = false
            return
        }
        window.isHidden = true
        window.rootViewController = nil
        window.windowScene = nil
        sceneDelegate?.window = nil
        externalWindow = nil
        isCastingLyrics = false
    }
}

extension View {
    @ViewBuilder
    func externalDisplayLyricsAccessory(
        settings: AppSettings,
        player: PlayerStore,
        lyrics: LyricsStore,
        library: LibraryStore,
        effectiveLyricsRefreshRate: LyricsRefreshRate
    ) -> some View {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        if #available(iOS 27.0, *) {
            modifier(
                ExternalDisplayLyricsAccessoryModifier(
                    settings: settings,
                    player: player,
                    lyrics: lyrics,
                    library: library,
                    effectiveLyricsRefreshRate: effectiveLyricsRefreshRate
                )
            )
        } else {
            self
        }
        #else
        self
        #endif
    }
}

@available(iOS 27.0, *)
private struct ExternalDisplayLyricsAccessoryModifier: ViewModifier {
    let settings: AppSettings
    let player: PlayerStore
    let lyrics: LyricsStore
    let library: LibraryStore
    let effectiveLyricsRefreshRate: LyricsRefreshRate

    func body(content: Content) -> some View {
        let isEnabled = settings.externalDisplayLyricsEnabled
        content.sceneAccessory {
            ExternalNonInteractiveAccessory(
                isEnabled: Binding(
                    get: { isEnabled },
                    set: { _ in }
                )
            ) {
                ExternalDisplayLyricsView()
                    .environment(settings)
                    .environment(player)
                    .environment(lyrics)
                    .environment(library)
                    .environment(\.effectiveLyricsRefreshRate, effectiveLyricsRefreshRate)
                    .environment(\.locale, settings.appLanguage.locale)
                    .tint(.red)
                    .preferredColorScheme(.dark)
                    .onAppear {
                        ExternalDisplayLyricsCoordinator.shared.updateAccessoryPresentation(true)
                    }
                    .onDisappear {
                        ExternalDisplayLyricsCoordinator.shared.updateAccessoryPresentation(false)
                    }
            }
            .onAvailabilityChange { isAvailable in
                ExternalDisplayLyricsCoordinator.shared.updateAccessoryAvailability(isAvailable)
            }
        }
    }
}
