import SwiftUI

/// Group the glass surfaces of one control region for native compositing.
struct GlassControls<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 6) { content }
        } else {
            content
        }
    }
}

extension View {
    @ViewBuilder
    func dashboardWindowMaterial() -> some View {
        if #available(macOS 15.0, *) {
            containerBackground(.ultraThinMaterial, for: .window)
        } else {
            background(.ultraThinMaterial)
        }
    }

    @ViewBuilder
    func pulseGlass(cornerRadius: CGFloat = 10, tint: Color = .clear, interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular.tint(tint).interactive(interactive),
                        in: RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
        }
    }

    /// Capsule glass pill for the dashboard's account menu and toolbar buttons. Applied to the
    /// padded label of a plain button or menu, so all of them share one shape, height and glass.
    @ViewBuilder
    func pulseGlassPill() -> some View {
        let pill = padding(.horizontal, 14).frame(height: 34).contentShape(Capsule())
        if #available(macOS 26.0, *) {
            pill.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            pill.background(.regularMaterial, in: Capsule())
        }
    }

    @ViewBuilder
    func pulseGlassButton() -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }
}
