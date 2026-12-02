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

/// Menu bar icon plus a panel attached flush to the bottom of the menu bar.
/// `MenuBarExtra(.window)` always leaves a system gap below the bar, so the
/// panel is positioned manually here.
@MainActor
final class StatusPanelController: NSObject {
    static let panelSize = NSSize(width: 560, height: 620)

    private let store: AppStore
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel: StatusPanel
    private var observers: Set<AnyCancellable> = []
    private var globalMonitor: Any?
    private var localMonitor: Any?

    init(store: AppStore, updater: AppUpdater, actions: AppActions) {
        self.store = store
        panel = StatusPanel(contentRect: NSRect(origin: .zero, size: Self.panelSize),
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
        let root = QuickStatusView(store: store, dismiss: { [weak self] in self?.close() })
            .environmentObject(updater)
            .environment(\.appActions, actions)
            .environment(\.locale, Locale(identifier: "pt_BR"))
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: Self.panelSize)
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
        panel.isVisible ? close() : open()
    }

    private func open() {
        guard let button = statusItem.button, let barWindow = button.window,
              let screen = barWindow.screen ?? NSScreen.main else { return }
        let size = Self.panelSize
        let anchor = barWindow.convertToScreen(button.convert(button.bounds, to: nil))
        // The status item window can be taller than the bar itself; the visible frame ends exactly at the
        // bar's bottom edge. With an auto-hiding menu bar there is no reserved area, so use the item window.
        let top = screen.visibleFrame.maxY < screen.frame.maxY ? screen.visibleFrame.maxY : barWindow.frame.minY
        let margin: CGFloat = 6
        let x = min(max(anchor.midX - size.width / 2, screen.frame.minX + margin), screen.frame.maxX - size.width - margin)
        panel.setFrame(NSRect(x: x, y: top - size.height, width: size.width, height: size.height), display: true)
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
            Task { @MainActor in self?.close() }
        }
        // Clicks in this app's other windows (dashboard, settings) also dismiss it.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }
                if event.window !== self.panel && event.window !== self.statusItem.button?.window { self.close() }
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
