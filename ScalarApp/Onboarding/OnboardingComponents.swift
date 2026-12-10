import AppKit
import SwiftUI

// MARK: - Palette

/// Scalar's signature deep-sapphire palette (mirrors `docs/brand/app-icon.svg`).
enum OnboardingPalette {
    static let sapphire = Color(red: 0.243, green: 0.337, blue: 0.729)     // #3E56BA
    static let indigo = Color(red: 0.153, green: 0.212, blue: 0.502)       // #273680
    static let midnight = Color(red: 0.090, green: 0.114, blue: 0.322)     // #171D52
    static let periwinkle = Color(red: 0.482, green: 0.588, blue: 1.0)     // #7B96FF
    static let electric = Color(red: 0.310, green: 0.420, blue: 1.0)       // #4F6BFF
    static let cyan = Color(red: 0.235, green: 0.741, blue: 0.957)         // #3CBDF4
    static let violet = Color(red: 0.494, green: 0.361, blue: 0.996)       // #7E5CFE
    static let success = Color(red: 0.302, green: 0.851, blue: 0.541)      // #4DD98A
    static let amber = Color(red: 1.0, green: 0.690, blue: 0.282)          // #FFB048

    static let baseTop = Color(red: 0.047, green: 0.059, blue: 0.161)      // #0C0F29
    static let baseBottom = Color(red: 0.020, green: 0.027, blue: 0.086)   // #050716

    static let ink = Color.white
    static let inkSecondary = Color.white.opacity(0.64)
    static let inkTertiary = Color.white.opacity(0.40)
    static let hairline = Color.white.opacity(0.09)

    static let accentGradient = LinearGradient(
        colors: [periwinkle, electric],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let accentGradientSoft = LinearGradient(
        colors: [periwinkle.opacity(0.55), electric.opacity(0.55)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let tileGradient = LinearGradient(
        colors: [sapphire, indigo, midnight],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let titleGradient = LinearGradient(
        colors: [Color.white, Color.white.opacity(0.72)],
        startPoint: .top,
        endPoint: .bottom
    )
}

// MARK: - Animated Aurora Backdrop

/// Full-bleed animated aurora: slow-drifting sapphire / violet / cyan light fields over a
/// midnight base, a faint engineering grid, and a soft vignette. Freezes under Reduce Motion.
struct OnboardingBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Blob {
        let color: Color
        let opacity: Double
        let radius: CGFloat        // fraction of the larger window dimension
        let anchor: CGPoint        // unit-space resting position
        let drift: CGSize          // unit-space drift amplitude
        let speed: Double
        let phase: Double
    }

    private static let blobs: [Blob] = [
        Blob(color: OnboardingPalette.sapphire, opacity: 0.80, radius: 0.62, anchor: CGPoint(x: 0.22, y: 0.18), drift: CGSize(width: 0.10, height: 0.08), speed: 0.071, phase: 0.0),
        Blob(color: OnboardingPalette.violet, opacity: 0.42, radius: 0.48, anchor: CGPoint(x: 0.86, y: 0.30), drift: CGSize(width: 0.08, height: 0.12), speed: 0.053, phase: 1.7),
        Blob(color: OnboardingPalette.cyan, opacity: 0.24, radius: 0.42, anchor: CGPoint(x: 0.62, y: 0.96), drift: CGSize(width: 0.14, height: 0.06), speed: 0.061, phase: 3.1),
        Blob(color: OnboardingPalette.electric, opacity: 0.34, radius: 0.36, anchor: CGPoint(x: 0.12, y: 0.86), drift: CGSize(width: 0.06, height: 0.10), speed: 0.083, phase: 4.4)
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas(opaque: true) { context, size in
                draw(in: &context, size: size, time: t)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, time: Double) {
        let full = CGRect(origin: .zero, size: size)

        context.fill(
            Path(full),
            with: .linearGradient(
                Gradient(colors: [OnboardingPalette.baseTop, OnboardingPalette.baseBottom]),
                startPoint: .zero,
                endPoint: CGPoint(x: size.width, y: size.height)
            )
        )

        let longest = max(size.width, size.height)
        for blob in Self.blobs {
            let angle = time * blob.speed * 2 * .pi + blob.phase
            let center = CGPoint(
                x: (blob.anchor.x + blob.drift.width * cos(angle)) * size.width,
                y: (blob.anchor.y + blob.drift.height * sin(angle * 1.3)) * size.height
            )
            let radius = blob.radius * longest * (1.0 + 0.06 * sin(angle * 0.7))
            let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            context.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: blob.color.opacity(blob.opacity), location: 0),
                        .init(color: blob.color.opacity(blob.opacity * 0.35), location: 0.45),
                        .init(color: blob.color.opacity(0), location: 1)
                    ]),
                    center: center,
                    startRadius: 0,
                    endRadius: radius
                )
            )
        }

        // Faint engineering grid, like graph paper under glass.
        var grid = Path()
        let spacing: CGFloat = 32
        var x: CGFloat = spacing
        while x < size.width {
            grid.move(to: CGPoint(x: x, y: 0))
            grid.addLine(to: CGPoint(x: x, y: size.height))
            x += spacing
        }
        var y: CGFloat = spacing
        while y < size.height {
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: size.width, y: y))
            y += spacing
        }
        context.stroke(grid, with: .color(.white.opacity(0.028)), lineWidth: 0.5)

        // Vignette keeps the edges deep so the centre content glows.
        context.fill(
            Path(full),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: .black.opacity(0), location: 0.45),
                    .init(color: .black.opacity(0.55), location: 1)
                ]),
                center: CGPoint(x: size.width * 0.5, y: size.height * 0.45),
                startRadius: 0,
                endRadius: longest * 0.78
            )
        )
    }
}

// MARK: - Floating Math Glyph Field

/// Slowly drifting, twinkling serif math glyphs used behind the Welcome hero.
struct FloatingGlyphField: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Glyph {
        let text: String
        let position: CGPoint
        let size: CGFloat
        let speed: Double
        let phase: Double
    }

    private static let glyphs: [Glyph] = {
        let symbols = ["∫", "∑", "π", "√", "∂", "∞", "λ", "ω", "θ", "Δ", "≈", "∠", "ƒ", "∇", "μ", "Ω"]
        let positions: [CGPoint] = [
            CGPoint(x: 0.08, y: 0.22), CGPoint(x: 0.20, y: 0.70), CGPoint(x: 0.86, y: 0.18),
            CGPoint(x: 0.92, y: 0.62), CGPoint(x: 0.30, y: 0.12), CGPoint(x: 0.72, y: 0.84),
            CGPoint(x: 0.14, y: 0.46), CGPoint(x: 0.80, y: 0.40), CGPoint(x: 0.40, y: 0.88),
            CGPoint(x: 0.62, y: 0.10), CGPoint(x: 0.05, y: 0.84), CGPoint(x: 0.95, y: 0.88),
            CGPoint(x: 0.26, y: 0.34), CGPoint(x: 0.74, y: 0.66), CGPoint(x: 0.52, y: 0.06),
            CGPoint(x: 0.56, y: 0.94)
        ]
        return symbols.enumerated().map { index, symbol in
            Glyph(
                text: symbol,
                position: positions[index % positions.count],
                size: CGFloat(18 + (index * 7) % 22),
                speed: 0.05 + Double(index % 5) * 0.012,
                phase: Double(index) * 0.83
            )
        }
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                for glyph in Self.glyphs {
                    let angle = t * glyph.speed * 2 * .pi + glyph.phase
                    let point = CGPoint(
                        x: glyph.position.x * size.width + 10 * cos(angle),
                        y: glyph.position.y * size.height + 14 * sin(angle * 0.8)
                    )
                    let twinkle = 0.05 + 0.07 * (0.5 + 0.5 * sin(angle * 1.6))
                    let text = Text(glyph.text)
                        .font(.system(size: glyph.size, weight: .light, design: .serif).italic())
                        .foregroundStyle(Color.white.opacity(twinkle))
                    context.draw(context.resolve(text), at: point, anchor: .center)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Scalar ƒ Mark (stroke-drawn)

/// The ƒ curve from `docs/brand/app-icon.svg`, mapped from the 824pt icon tile into `rect`.
struct ScalarGlyphCurve: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 824
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + (x - 100) * s, y: rect.minY + (y - 100) * s)
        }
        var path = Path()
        path.move(to: p(642, 322))
        path.addCurve(to: p(536, 334), control1: p(618, 272), control2: p(554, 274))
        path.addCurve(to: p(488, 688), control1: p(520, 388), control2: p(504, 590))
        path.addCurve(to: p(384, 712), control1: p(474, 752), control2: p(416, 758))
        return path
    }
}

/// The ƒ crossbar from `docs/brand/app-icon.svg`.
struct ScalarGlyphCrossbar: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 824
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + (432 - 100) * s, y: rect.minY + (472 - 100) * s))
        path.addLine(to: CGPoint(x: rect.minX + (598 - 100) * s, y: rect.minY + (472 - 100) * s))
        return path
    }
}

/// Scalar's app-icon tile, rebuilt in vectors so the ƒ can be drawn stroke-by-stroke,
/// followed by a specular sheen sweep and a slow breathing halo.
struct AnimatedScalarMark: View {
    var size: CGFloat = 112
    var animated: Bool = true

    @State private var tileShown = false
    @State private var curveProgress: CGFloat = 0
    @State private var barProgress: CGFloat = 0
    @State private var sheenOffset: CGFloat = -1.4
    @State private var breathe = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let scale = size / 824
        let corner = 186 * scale
        let lineWidth = 58 * scale

        ZStack {
            // Breathing halo
            Circle()
                .fill(OnboardingPalette.electric.opacity(0.55))
                .frame(width: size * 1.25, height: size * 1.25)
                .blur(radius: size * 0.42)
                .scaleEffect(breathe ? 1.08 : 0.92)
                .opacity(tileShown ? (breathe ? 0.95 : 0.65) : 0)

            ZStack {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(OnboardingPalette.tileGradient)

                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [OnboardingPalette.periwinkle.opacity(0.30), .clear],
                            center: UnitPoint(x: 0.3, y: 0.22),
                            startRadius: 0,
                            endRadius: size * 0.75
                        )
                    )

                // Specular sheen sweep
                LinearGradient(
                    colors: [.clear, .white.opacity(0.28), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: size * 0.45)
                .rotationEffect(.degrees(20))
                .offset(x: sheenOffset * size)
                .blendMode(.plusLighter)
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))

                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.34), .white.opacity(0.06), .white.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: max(1, 3 * scale)
                    )

                ZStack {
                    ScalarGlyphCurve()
                        .trim(from: 0, to: curveProgress)
                        .stroke(.white, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                    ScalarGlyphCrossbar()
                        .trim(from: 0, to: barProgress)
                        .stroke(.white, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                }
                .shadow(color: Color(red: 0.035, green: 0.055, blue: 0.17).opacity(0.45), radius: 24 * scale, y: 16 * scale)
            }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.45), radius: size * 0.16, y: size * 0.10)
            .scaleEffect(tileShown ? 1 : 0.82)
            .opacity(tileShown ? 1 : 0)
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Scalar")
        .onAppear(perform: play)
    }

    private func play() {
        guard animated, !reduceMotion else {
            tileShown = true
            curveProgress = 1
            barProgress = 1
            sheenOffset = 1.4
            return
        }
        withAnimation(.spring(response: 0.7, dampingFraction: 0.72)) {
            tileShown = true
        }
        withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: 0.95).delay(0.25)) {
            curveProgress = 1
        }
        withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.38).delay(1.05)) {
            barProgress = 1
        }
        withAnimation(.easeInOut(duration: 1.1).delay(1.35)) {
            sheenOffset = 1.4
        }
        withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true).delay(0.6)) {
            breathe = true
        }
    }
}

// MARK: - Staggered Reveal

/// Blur-and-rise entrance used to stagger each element of an onboarding step.
private struct OnboardingRevealModifier: ViewModifier {
    let order: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .blur(radius: shown || reduceMotion ? 0 : 8)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .onAppear {
                let delay = 0.06 + Double(order) * 0.07
                let animation: Animation = reduceMotion
                    ? .easeOut(duration: 0.2).delay(delay * 0.5)
                    : .spring(response: 0.62, dampingFraction: 0.86).delay(delay)
                withAnimation(animation) {
                    shown = true
                }
            }
    }
}

extension View {
    /// Staggers this element's entrance; lower `order` values appear first.
    func onboardingReveal(_ order: Int) -> some View {
        modifier(OnboardingRevealModifier(order: order))
    }
}

// MARK: - Step Transition

private struct OnboardingStepTransitionModifier: ViewModifier {
    let blur: CGFloat
    let opacity: Double
    let scale: CGFloat
    let yOffset: CGFloat

    func body(content: Content) -> some View {
        content
            .blur(radius: blur)
            .opacity(opacity)
            .scaleEffect(scale)
            .offset(y: yOffset)
    }
}

extension AnyTransition {
    /// Depth-of-field cross-fade between onboarding steps: the outgoing step blurs forward and
    /// dissolves while the incoming one pulls into focus from slightly behind.
    static func onboardingStep(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        let identity = OnboardingStepTransitionModifier(blur: 0, opacity: 1, scale: 1, yOffset: 0)
        return .asymmetric(
            insertion: .modifier(
                active: OnboardingStepTransitionModifier(blur: 14, opacity: 0, scale: 0.97, yOffset: 12),
                identity: identity
            ),
            removal: .modifier(
                active: OnboardingStepTransitionModifier(blur: 14, opacity: 0, scale: 1.03, yOffset: -8),
                identity: identity
            )
        )
    }
}

// MARK: - Typography helpers

struct OnboardingEyebrow: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(1.6)
            .foregroundStyle(OnboardingPalette.accentGradient)
    }
}

struct OnboardingTitle: View {
    let text: String
    var size: CGFloat = 30

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .semibold))
            .tracking(-0.4)
            .foregroundStyle(OnboardingPalette.titleGradient)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct OnboardingSubtitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14.5))
            .lineSpacing(2.5)
            .foregroundStyle(OnboardingPalette.inkSecondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 470)
    }
}

// MARK: - Glass Surfaces

extension View {
    /// Dark frosted card: translucent fill, hairline specular rim, and a soft drop shadow.
    func onboardingGlassCard(cornerRadius: CGFloat = 16, highlighted: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(
                shape
                    .fill(Color.white.opacity(highlighted ? 0.085 : 0.055))
                    .background(shape.fill(.ultraThinMaterial).opacity(0.55))
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(highlighted ? 0.28 : 0.18), .white.opacity(0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
            )
            .clipShape(shape)
            .shadow(color: .black.opacity(0.35), radius: 24, y: 14)
    }
}

/// Small capsule badge (e.g. "100% Offline").
struct OnboardingBadge: View {
    let symbolName: String
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbolName)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(OnboardingPalette.periwinkle)
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(OnboardingPalette.ink.opacity(0.82))
        }
        .padding(.horizontal, 11)
        .frame(height: 26)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.11), lineWidth: 0.75))
    }
}

// MARK: - Buttons

/// Raycast-style primary CTA: bright pill with dark ink, optional ↩ hint, hover glow and press dip.
struct OnboardingPrimaryButtonStyle: ButtonStyle {
    var large: Bool = false
    var showsReturnHint: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        OnboardingPrimaryButtonBody(configuration: configuration, large: large, showsReturnHint: showsReturnHint)
    }
}

private struct OnboardingPrimaryButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let large: Bool
    let showsReturnHint: Bool
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 10) {
            configuration.label
                .font(.system(size: large ? 15 : 13.5, weight: .semibold))
            if showsReturnHint {
                Text("↩")
                    .font(.system(size: large ? 12 : 11, weight: .bold, design: .rounded))
                    .frame(width: large ? 22 : 20, height: large ? 20 : 18)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color.black.opacity(0.09))
                    )
            }
        }
        .foregroundStyle(Color(red: 0.06, green: 0.07, blue: 0.16))
        .padding(.leading, large ? 24 : 18)
        .padding(.trailing, showsReturnHint ? (large ? 10 : 9) : (large ? 24 : 18))
        .frame(height: large ? 44 : 36)
        .background(
            Capsule().fill(
                LinearGradient(
                    colors: [.white, Color(white: hovered ? 0.95 : 0.88)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        )
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.7), lineWidth: 0.5))
        .shadow(color: OnboardingPalette.periwinkle.opacity(hovered ? 0.55 : 0.30), radius: hovered ? 22 : 14, y: 4)
        .scaleEffect(configuration.isPressed ? 0.965 : (hovered ? 1.015 : 1))
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
        .animation(.easeOut(duration: 0.15), value: hovered)
        .contentShape(Capsule())
        .onHover { hovered = $0 }
    }
}

/// Quiet text button for secondary navigation (Back, Skip).
struct OnboardingGhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        OnboardingGhostButtonBody(configuration: configuration)
    }
}

private struct OnboardingGhostButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovered = false

    var body: some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(OnboardingPalette.ink.opacity(hovered ? 0.92 : 0.58))
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.12 : (hovered ? 0.07 : 0))))
            .contentShape(Capsule())
            .animation(.easeOut(duration: 0.12), value: hovered)
            .onHover { hovered = $0 }
    }
}

// MARK: - Progress Indicator

/// Morphing capsule progress dots: the active step stretches into a glowing pill.
struct OnboardingProgressDots: View {
    let steps: [OnboardingModel.Step]
    let current: OnboardingModel.Step
    var onSelect: (OnboardingModel.Step) -> Void

    var body: some View {
        HStack(spacing: 7) {
            ForEach(steps) { step in
                let isCurrent = step == current
                let isDone = step.rawValue < current.rawValue
                Button {
                    onSelect(step)
                } label: {
                    Capsule()
                        .fill(isCurrent ? AnyShapeStyle(OnboardingPalette.accentGradient) : AnyShapeStyle(Color.white.opacity(isDone ? 0.50 : 0.18)))
                        .frame(width: isCurrent ? 24 : 7, height: 7)
                        .shadow(color: OnboardingPalette.periwinkle.opacity(isCurrent ? 0.7 : 0), radius: 8)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(step.rawValue > current.rawValue)
                .help(step.eyebrow)
                .accessibilityLabel("Step \(step.rawValue + 1): \(step.eyebrow)")
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.78), value: current)
    }
}

// MARK: - Keycaps

/// Description of one physical key in a shortcut, e.g. ⌥ option or the wide space bar.
struct KeycapSpec: Identifiable, Equatable {
    let id: String
    let symbol: String
    let word: String?
    let width: CGFloat
    /// Carbon modifier flag for modifier keys; `nil` for the shortcut's main key.
    let carbonModifier: UInt32?

    static func keycaps(keyCode: UInt32, modifiers: UInt32) -> [KeycapSpec] {
        var caps: [KeycapSpec] = []
        let modifierOrder: [(flag: UInt32, symbol: String, word: String)] = [
            (UInt32(0x1000), "⌃", "control"),   // controlKey
            (UInt32(0x0800), "⌥", "option"),    // optionKey
            (UInt32(0x0200), "⇧", "shift"),     // shiftKey
            (UInt32(0x0100), "⌘", "command")    // cmdKey
        ]
        for entry in modifierOrder where modifiers & entry.flag != 0 {
            caps.append(KeycapSpec(id: entry.word, symbol: entry.symbol, word: entry.word, width: 86, carbonModifier: entry.flag))
        }

        let name = HotKeyFormatter.keyName(for: keyCode)
        if name == "Space" {
            caps.append(KeycapSpec(id: "main", symbol: "", word: "space", width: 236, carbonModifier: nil))
        } else {
            caps.append(KeycapSpec(id: "main", symbol: name, word: nil, width: name.count > 2 ? 86 : 72, carbonModifier: nil))
        }
        return caps
    }
}

/// Tactile 3D keycap: sculpted face, visible key skirt, press travel, and a lit glow.
struct OnboardingKeycap: View {
    let spec: KeycapSpec
    var height: CGFloat = 72
    var isPressed: Bool = false
    var isLit: Bool = false

    private let travel: CGFloat = 5

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)

        ZStack(alignment: .top) {
            // Key skirt (visible depth)
            shape
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.10), Color(white: 0.03)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: height)
                .offset(y: travel)

            // Key face
            shape
                .fill(
                    LinearGradient(
                        colors: isLit
                            ? [Color(red: 0.36, green: 0.45, blue: 0.95), Color(red: 0.20, green: 0.27, blue: 0.70)]
                            : [Color(white: 0.24), Color(white: 0.15)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(isLit ? 0.55 : 0.22), .white.opacity(0.03)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                )
                .overlay(legend)
                .frame(height: height)
                .offset(y: isPressed ? travel - 1 : 0)
        }
        .frame(width: spec.width, height: height + travel, alignment: .top)
        .shadow(color: OnboardingPalette.electric.opacity(isLit ? 0.75 : 0), radius: isLit ? 26 : 0)
        .shadow(color: .black.opacity(0.5), radius: 10, y: 8)
        .animation(.spring(response: 0.16, dampingFraction: 0.62), value: isPressed)
        .animation(.easeOut(duration: 0.25), value: isLit)
        .accessibilityElement()
        .accessibilityLabel(spec.word ?? spec.symbol)
    }

    @ViewBuilder
    private var legend: some View {
        if spec.carbonModifier != nil {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer(minLength: 0)
                    Text(spec.symbol)
                        .font(.system(size: 17, weight: .regular))
                }
                Spacer(minLength: 0)
                if let word = spec.word {
                    Text(word)
                        .font(.system(size: 11, weight: .medium))
                }
            }
            .foregroundStyle(.white.opacity(isLit ? 1 : 0.86))
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
        } else if let word = spec.word {
            Text(word)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(isLit ? 1 : 0.78))
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 10)
        } else {
            Text(spec.symbol)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.white.opacity(isLit ? 1 : 0.9))
        }
    }
}

/// Compact inline keycap for hints like "⌘ ↩".
struct MiniKeycap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(OnboardingPalette.ink.opacity(0.86))
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 21)
            .background(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.16), Color.white.opacity(0.08)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.35), radius: 0, y: 1.5)
    }
}

// MARK: - Expanding Success Ring

/// One-shot ring that expands and fades each time `trigger` increases (nothing while it is `0`).
struct PulseRing: View {
    let trigger: Int
    var color: Color = OnboardingPalette.success
    var cornerRadius: CGFloat = 22

    var body: some View {
        ZStack {
            if trigger > 0 {
                PulseRingShot(color: color, cornerRadius: cornerRadius)
                    .id(trigger)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PulseRingShot: View {
    let color: Color
    let cornerRadius: CGFloat
    @State private var expanded = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(color, lineWidth: 2)
            .scaleEffect(expanded ? 1.14 : 1.0)
            .opacity(expanded ? 0 : 0.9)
            .onAppear {
                withAnimation(.easeOut(duration: 0.75)) {
                    expanded = true
                }
            }
    }
}
