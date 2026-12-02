import AppKit
import SwiftUI

/// Window actions available to every SwiftUI view, whether it lives in the menu bar panel or a window.
struct AppActions {
    var openDashboard: @MainActor () -> Void = {}
    var openSettings: @MainActor () -> Void = {}
}

extension EnvironmentValues {
    @Entry var appActions = AppActions()
}

/// Owns the dashboard and settings windows. They are AppKit windows hosting SwiftUI so the
/// AppKit menu bar panel can open them reliably (SwiftUI's openWindow/SettingsLink depend on
/// being inside a SwiftUI scene).
@MainActor
final class WindowCoordinator {
    private let store: AppStore
    private let updater: AppUpdater
    private var dashboard: NSWindow?
    private var settings: NSWindow?

    init(store: AppStore, updater: AppUpdater) {
        self.store = store
        self.updater = updater
    }

    var actions: AppActions {
        AppActions(openDashboard: { [weak self] in self?.showDashboard() },
                   openSettings: { [weak self] in self?.showSettings() })
    }

    func showDashboard() {
        if dashboard == nil {
            let root = DashboardView(store: store)
                .environmentObject(updater)
                .environment(\.appActions, actions)
                .environment(\.locale, Locale(identifier: "pt_BR"))
            let controller = NSHostingController(rootView: root)
            controller.sizingOptions = [.minSize]
            let window = NSWindow(contentViewController: controller)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.title = "PR Pulse"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.appearance = NSAppearance(named: .darkAqua)
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 1080, height: 760))
            if !window.setFrameUsingName("PRPulseDashboard") { window.center() }
            window.setFrameAutosaveName("PRPulseDashboard")
            dashboard = window
        }
        present(dashboard)
    }

    func showSettings() {
        if settings?.isVisible != true {
            // A fresh view each time the window opens reloads the saved values and drops unsaved edits.
            let root = SettingsView(store: store)
                .environmentObject(updater)
                .environment(\.locale, Locale(identifier: "pt_BR"))
                .preferredColorScheme(.dark)
            let controller = NSHostingController(rootView: root)
            controller.sizingOptions = [.preferredContentSize]
            if let settings {
                settings.contentViewController = controller
            } else {
                let window = NSWindow(contentViewController: controller)
                window.styleMask = [.titled, .closable]
                window.title = "Ajustes do PR Pulse"
                window.appearance = NSAppearance(named: .darkAqua)
                window.isReleasedWhenClosed = false
                window.center()
                settings = window
            }
        }
        present(settings)
    }

    private func present(_ window: NSWindow?) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
