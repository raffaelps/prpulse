import AppKit
import Combine
import SwiftUI
import PRPulseCore

/// Borderless panel that can take keyboard focus (for search) without activating the app.
private final class StatusPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var onCancel: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Menu bar icon plus a rounded panel centered just below it. The panel is positioned manually
/// (instead of `MenuBarExtra(.window)`) to control its gap, width and content-driven height.
@MainActor
final class StatusPanelController: NSObject {
    /// Space between the bottom of the menu bar and the panel.
    private static let gap: CGFloat = 5
    private var height: CGFloat = 320

    private let store: AppStore
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel: StatusPanel
    private var observers: Set<AnyCancellable> = []
    private var globalMonitor: Any?
    private var localMonitor: Any?
    /// When an outside click last closed the panel. A click on the menu bar icon can reach the
    /// global monitor (on press) before the icon's action (on release); without this the same
    /// click would close the panel and immediately reopen it.
    private var closedByOutsideClick: Date?

    init(store: AppStore, updater: AppUpdater, actions: AppActions) {
        self.store = store
        panel = StatusPanel(contentRect: NSRect(x: 0, y: 0, width: QuickStatusView.width, height: 320),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        super.init()

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

        panel.onCancel = { [weak self] in self?.close() }
        let root = QuickStatusView(store: store, dismiss: { [weak self] in self?.close() },
                                   onHeightChange: { [weak self] height in
                                       // Resize after SwiftUI finishes the current update.
                                       DispatchQueue.main.async { self?.resize(to: height) }
                                   })
            .environmentObject(updater)
            .environment(\.appActions, actions)
            .environment(\.locale, Locale(identifier: "pt_BR"))
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(toggle)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        }
        store.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateButton() }
            .store(in: &observers)
        updateButton()
    }

    private func updateButton() {
        guard let button = statusItem.button else { return }
        let alert = store.attentionCount > 0 || store.errorMessage != nil
        let image = NSImage(systemSymbolName: alert ? "exclamationmark.bubble" : "arrow.triangle.pull",
                            accessibilityDescription: "PR Pulse")
        image?.isTemplate = true
        button.image = image
        button.title = store.errorMessage != nil ? "!" : "\(store.pullRequests.count)"
        button.toolTip = "PR Pulse · \(store.attentionCount) precisam de atenção · \(store.readyCount) prontos"
    }

    @objc private func toggle() {
        if panel.isVisible {
            close()
        } else if let closed = closedByOutsideClick, Date.now.timeIntervalSince(closed) < 0.5 {
            closedByOutsideClick = nil
        } else {
            open()
        }
    }

    /// The menu bar icon's area on screen, where a click toggles the panel instead of dismissing it.
    private var statusItemFrame: NSRect? {
        guard let button = statusItem.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    private func closeForOutsideClick() {
        guard panel.isVisible else { return }
        if let frame = statusItemFrame, frame.contains(NSEvent.mouseLocation) { return }
        close()
        closedByOutsideClick = .now
    }

    private func open() {
        guard let button = statusItem.button, let barWindow = button.window,
              let screen = barWindow.screen ?? NSScreen.main else { return }
        let width = QuickStatusView.width
        let anchor = barWindow.convertToScreen(button.convert(button.bounds, to: nil))
        // The status item window can be taller than the bar itself; the visible frame ends exactly at the
        // bar's bottom edge. With an auto-hiding menu bar there is no reserved area, so use the item window.
        let barBottom = screen.visibleFrame.maxY < screen.frame.maxY ? screen.visibleFrame.maxY : barWindow.frame.minY
        let top = barBottom - Self.gap
        let margin: CGFloat = 6
        let x = min(max(anchor.midX - width / 2, screen.frame.minX + margin), screen.frame.maxX - width - margin)
        panel.setFrame(NSRect(x: x, y: top - height, width: width, height: height), display: true)
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 1
        }
        button.highlight(true)
        installMonitors()
    }

    /// Follows the content height while keeping the panel's top edge under the menu bar.
    private func resize(to newHeight: CGFloat) {
        let newHeight = min(QuickStatusView.maxHeight, newHeight.rounded(.up))
        guard abs(newHeight - height) >= 0.5 else { return }
        height = newHeight
        guard panel.isVisible else { return }
        var frame = panel.frame
        frame.origin.y = frame.maxY - newHeight
        frame.size.height = newHeight
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    func close() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        statusItem.button?.highlight(false)
        removeMonitors()
    }

    private func installMonitors() {
        removeMonitors()
        // Clicks in other apps, the desktop or other menu bar items dismiss the panel.
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.closeForOutsideClick() }
        }
        // Clicks in this app's other windows (dashboard, settings) also dismiss it.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }
                if event.window !== self.panel && event.window !== self.statusItem.button?.window { self.closeForOutsideClick() }
            }
            return event
        }
    }

    private func removeMonitors() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil; localMonitor = nil
    }
}
