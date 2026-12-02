import AppKit
import Combine
import Foundation
#if canImport(Sparkle)
import Sparkle
#endif

@MainActor
final class AppUpdater: ObservableObject {
    @Published private(set) var canCheckForUpdates = false
    @Published private(set) var automaticallyChecks = false
    let configured: Bool
    let configurationMessage: String?

    var versionLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "local"
        return "PR Pulse \(version) (\(build))"
    }

    #if canImport(Sparkle)
    private let controller: SPUStandardUpdaterController
    #endif

    init() {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? ""
        let isApp = Bundle.main.bundleURL.pathExtension == "app"
        let hasConfiguration = Data(base64Encoded: key)?.count == 32 && URL(string: feed)?.scheme == "https"
        #if canImport(Sparkle)
        configured = isApp && hasConfiguration
        configurationMessage = configured ? nil : "Atualizações disponíveis nos builds de distribuição configurados."
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
        controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main).assign(to: &$canCheckForUpdates)
        controller.updater.publisher(for: \.automaticallyChecksForUpdates)
            .receive(on: RunLoop.main).assign(to: &$automaticallyChecks)
        if configured && !CommandLine.arguments.contains("--demo") { controller.startUpdater() }
        #else
        _ = (isApp, hasConfiguration)
        configured = false
        configurationMessage = "Build offline de desenvolvimento: atualizador não incluído."
        #endif
    }

    func checkForUpdates() {
        #if canImport(Sparkle)
        guard configured, canCheckForUpdates else { return }
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
        #endif
    }

    func setAutomaticChecks(_ enabled: Bool) {
        #if canImport(Sparkle)
        guard configured else { return }
        controller.updater.automaticallyChecksForUpdates = enabled
        #endif
    }
}
