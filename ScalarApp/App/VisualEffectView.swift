import SwiftUI
import AppKit

// MARK: - Authentic Apple Liquid Glass (macOS 26+) with macOS 14-15 Fallback

/// Native macOS vibrancy fallback for macOS 14–15 (used only when macOS 26 Liquid Glass is unavailable).
struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active
    var isEmphasized: Bool = true

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.isEmphasized = isEmphasized
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material { nsView.material = material }
        if nsView.blendingMode != blendingMode { nsView.blendingMode = blendingMode }
        if nsView.state != state { nsView.state = state }
        if nsView.isEmphasized != isEmphasized { nsView.isEmphasized = isEmphasized }
    }
}

/// Wrapper around SwiftUI's `GlassEffectContainer` on macOS 26+ so sibling Liquid Glass
/// controls physically merge and share specular refraction passes.
struct ScalarGlassContainer<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: () -> Content

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

extension View {
    /// Applies authentic Apple Liquid Glass (`glassEffect`) on macOS 26+ with a refined material fallback on older macOS.
    /// Note: Applying any optional tint fill *before* `.glassEffect(.regular.interactive())` preserves
    /// macOS 26/27 `GlassEffectContainer` batch compositing without tint-layer occlusion.
    @ViewBuilder
    func scalarGlass<S: InsettableShape>(
        in shape: S,
        interactive: Bool = false,
        clear: Bool = false,
        tint: Color? = nil
    ) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let base: Glass = clear ? .clear : .regular
            let configured: Glass = interactive ? base.interactive() : base
            if let tint {
                self
                    .background(tint, in: shape)
                    .glassEffect(configured, in: shape)
            } else {
                self.glassEffect(configured, in: shape)
            }
        } else {
            self.scalarLegacyGlass(in: shape)
        }
        #else
        self.scalarLegacyGlass(in: shape)
        #endif
    }

    @ViewBuilder
    private func scalarLegacyGlass<S: InsettableShape>(in shape: S) -> some View {
        self
            .background(.ultraThinMaterial, in: shape)
            .overlay(
                shape
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                    .allowsHitTesting(false)
            )
    }

    /// Applies interactive Liquid Glass capsule styling for pills, toggles, and tab items.
    @ViewBuilder
    func scalarGlassCapsule(interactive: Bool = true, tint: Color? = nil) -> some View {
        self.scalarGlass(in: Capsule(), interactive: interactive, tint: tint)
    }

    /// Applies interactive Liquid Glass circular styling for icon buttons.
    @ViewBuilder
    func scalarGlassCircle(interactive: Bool = true, tint: Color? = nil) -> some View {
        self.scalarGlass(in: Circle(), interactive: interactive, tint: tint)
    }

    /// Applies `.buttonStyle(.glass)` on macOS 26+ with a quiet hover style fallback.
    @ViewBuilder
    func scalarGlassButtonStyle(prominent: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            self.buttonStyle(ScalarHoverButtonStyle(cornerRadius: 12, isActive: prominent, accentTint: prominent))
        }
        #else
        self.buttonStyle(ScalarHoverButtonStyle(cornerRadius: 12, isActive: prominent, accentTint: prominent))
        #endif
    }
}

/// True 0.5pt Retina hairline separator matching native macOS dividers.
struct HairlineDivider: View {
    var axis: Axis = .horizontal
    var inset: CGFloat = 0

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Rectangle()
            .fill(colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.075))
            .frame(
                width: axis == .vertical ? 0.5 : nil,
                height: axis == .horizontal ? 0.5 : nil
            )
            .padding(axis == .horizontal ? .horizontal : .vertical, inset)
    }
}

/// Quiet, borderless-at-rest macOS hover button style with subtle fill on hover/press.
struct ScalarHoverButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 8
    var isActive: Bool = false
    var accentTint: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        ScalarHoverButtonBody(
            configuration: configuration,
            cornerRadius: cornerRadius,
            isActive: isActive,
            accentTint: accentTint
        )
    }

    private struct ScalarHoverButtonBody: View {
        let configuration: Configuration
        let cornerRadius: CGFloat
        let isActive: Bool
        let accentTint: Bool

        @State private var isHovered: Bool = false
        @Environment(\.colorScheme) private var colorScheme

        var body: some View {
            configuration.label
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(backgroundColor(isPressed: configuration.isPressed))
                )
                .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.11)) {
                        isHovered = hovering
                    }
                }
                .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
        }

        private func backgroundColor(isPressed: Bool) -> Color {
            if isActive {
                let base = accentTint ? ScalarBrand.accent : Color.primary
                if isPressed { return base.opacity(accentTint ? 0.20 : 0.13) }
                if isHovered { return base.opacity(accentTint ? 0.16 : 0.10) }
                return base.opacity(accentTint ? 0.12 : 0.08)
            }
            if isPressed {
                return colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.085)
            }
            if isHovered {
                return Color.primary.opacity(0.06)
            }
            return .clear
        }
    }
}

/// Tactile copy icon button that confirms with a checkmark in the accent text colour.
struct CopyFeedbackButton: View {
    var helpText: String = "Copy"
    var iconSize: CGFloat = 12
    var buttonSize: CGFloat = 26
    var cornerRadius: CGFloat = 7
    var action: () -> Void

    @State private var copied: Bool = false
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        Button {
            action()
            withAnimation(.snappy(duration: 0.18, extraBounce: 0.0)) {
                copied = true
            }
            resetTask?.cancel()
            resetTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1150))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    copied = false
                }
            }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: iconSize, weight: copied ? .semibold : .regular))
                .foregroundStyle(copied ? ScalarBrand.accentText : Color.secondary)
                .frame(width: buttonSize, height: buttonSize)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(ScalarHoverButtonStyle(cornerRadius: cornerRadius))
        .help(helpText)
        .accessibilityLabel(helpText)
    }
}
