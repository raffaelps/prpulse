import SwiftUI
import AppKit
import PRPulseCore

@main
enum Launcher {
    @MainActor static func main() async {
        if CommandLine.arguments.contains("--diagnose") {
            do {
                let snapshot = try await GHClient().fetch()
                print("Conta: \(snapshot.login) · \(snapshot.pullRequests.count) PRs abertos")
                for pr in snapshot.pullRequests {
                    print("\(pr.repository)#\(pr.number) · \(pr.reviewLabel) · \(pr.ciLabel) · \(pr.mergeLabel)")
                }
                if let warning = snapshot.warning { print(warning) }
            } catch {
                print(error.localizedDescription)
                exit(1)
            }
        } else {
            PRPulseApp.main()
        }
    }
}

struct PRPulseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // The menu bar panel, dashboard and settings are AppKit-hosted (StatusPanelController and
        // WindowCoordinator) so the panel can sit flush under the menu bar. SwiftUI opens the first window
        // scene at launch unless the first scene is a MenuBarExtra; this one is never inserted.
        MenuBarExtra("PR Pulse", systemImage: "arrow.triangle.pull", isInserted: .constant(false)) { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = AppStore(demo: CommandLine.arguments.contains("--demo"))
    let updater = AppUpdater()
    private lazy var windows = WindowCoordinator(store: store, updater: updater)
    private var statusPanel: StatusPanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusPanel = StatusPanelController(store: store, updater: updater, actions: windows.actions)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // The menu bar is the first scene; do not restore a previously open
    // dashboard over the user's workspace at the next launch.
    func applicationShouldRestoreSecureApplicationState(_ app: NSApplication) -> Bool { false }
}
