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
            let root = SettingsView(store: store, onSizeChange: { [weak self] size in
                // Deferred: resizing the window inside SwiftUI's layout pass loops AppKit's constraint
                // updates when the app is linked against the macOS 26 SDK (and aborts the app).
                DispatchQueue.main.async { self?.resizeSettings(to: size) }
            })
                .environmentObject(updater)
                .environment(\.locale, Locale(identifier: "pt_BR"))
                .preferredColorScheme(.dark)
            let controller = NSHostingController(rootView: root)
            // Not .preferredContentSize: with the macOS 26 SDK it crashes the app (see onSizeChange above).
            controller.sizingOptions = []
            if let settings {
                settings.contentViewController = controller
            } else {
                let window = NSWindow(contentViewController: controller)
                window.styleMask = [.titled, .closable]
                window.title = "Ajustes do PR Pulse"
                window.appearance = NSAppearance(named: .darkAqua)
                window.isReleasedWhenClosed = false
                settings = window
            }
            settings?.setContentSize(controller.view.fittingSize)
            settings?.center()
        }
        present(settings)
    }

    /// Keeps the title bar in place while the content grows or shrinks.
    private func resizeSettings(to size: CGSize) {
        guard let settings, size.width > 0, size.height > 0 else { return }
        let current = settings.contentRect(forFrameRect: settings.frame).size
        guard abs(current.height - size.height) >= 0.5 || abs(current.width - size.width) >= 0.5 else { return }
        var frame = settings.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: settings.frame.minX, y: settings.frame.maxY - frame.height)
        settings.setFrame(frame, display: true, animate: settings.isVisible)
    }

    private func present(_ window: NSWindow?) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
