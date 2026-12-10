import AppKit
import SwiftUI

// MARK: - Engineering Paper

/// Static engineering-paper grid behind the tour: minor lines every 20pt, a heavier line every
/// fifth, centred on the window and fading out before the footer. Never animated.
struct OnboardingPaper: View {
    private static let minor: CGFloat = 20
    private static let majorEvery = 5

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // Resolved here (not inside the Canvas) so the grid always matches the appearance.
        let minorColor = colorScheme == .dark
            ? Color.white.opacity(0.032)
            : Color(red: 0.24, green: 0.30, blue: 0.55).opacity(0.055)
        let majorColor = colorScheme == .dark
            ? Color.white.opacity(0.06)
            : Color(red: 0.24, green: 0.30, blue: 0.55).opacity(0.10)

        Canvas { context, size in
            var minorPath = Path()
            var majorPath = Path()
            let step = Self.minor
            let centerX = (size.width / 2).rounded()

            // Vertical lines, symmetric about the centre so the hero sits on a major line.
            let columns = Int((size.width / 2) / step) + 1
            for i in -columns...columns {
                let x = centerX + CGFloat(i) * step + 0.25
                guard x >= 0, x <= size.width else { continue }
                if i % Self.majorEvery == 0 {
                    majorPath.move(to: CGPoint(x: x, y: 0))
                    majorPath.addLine(to: CGPoint(x: x, y: size.height))
                } else {
                    minorPath.move(to: CGPoint(x: x, y: 0))
                    minorPath.addLine(to: CGPoint(x: x, y: size.height))
                }
            }

            var row = 0
            var y: CGFloat = 0.25
            while y <= size.height {
                if row % Self.majorEvery == 0 {
                    majorPath.move(to: CGPoint(x: 0, y: y))
                    majorPath.addLine(to: CGPoint(x: size.width, y: y))
                } else {
                    minorPath.move(to: CGPoint(x: 0, y: y))
                    minorPath.addLine(to: CGPoint(x: size.width, y: y))
                }
                row += 1
                y += step
            }

            context.stroke(minorPath, with: .color(minorColor), lineWidth: 0.5)
            context.stroke(majorPath, with: .color(majorColor), lineWidth: 0.5)
        }
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black.opacity(0.55), location: 0.45),
                    .init(color: .clear, location: 0.86)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Icon

/// The app icon for the Welcome step: fades in, then writes the ƒ once, like a pen stroke.
struct OnboardingAppIcon: View {
    var size: CGFloat = 92

    @State private var shown = false
    @State private var stem: CGFloat = 0
    @State private var bar: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScalarAppIcon(size: size, stemProgress: stem, barProgress: bar)
            .shadow(color: .black.opacity(0.10), radius: 1, y: 1)
            .shadow(color: ScalarBrand.midnight.opacity(0.22), radius: size * 0.12, y: size * 0.06)
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown ? 1 : 0.97)
            .onAppear(perform: play)
    }

    private func play() {
        guard !reduceMotion else {
            shown = true
            stem = 1
            bar = 1
            return
        }
        withAnimation(.easeOut(duration: 0.35)) {
            shown = true
        }
        withAnimation(.timingCurve(0.55, 0, 0.3, 1, duration: 0.8).delay(0.2)) {
            stem = 1
        }
        withAnimation(.easeOut(duration: 0.26).delay(0.92)) {
            bar = 1
        }
    }
}

// MARK: - Staggered Reveal

/// Quiet fade-and-settle entrance; lower `order` values appear first.
private struct OnboardingRevealModifier: ViewModifier {
    let order: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 6)
            .onAppear {
                let animation: Animation = reduceMotion
                    ? .easeOut(duration: 0.15)
                    : .easeOut(duration: 0.4).delay(0.04 + Double(order) * 0.05)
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

// MARK: - Step Layout

/// Shared layout for every step after Welcome: the title block sits at the same height on each
/// step, and the step's figure follows it with a consistent gap (20–56pt, never drifting away
/// from the text on steps with a small figure).
struct OnboardingStepLayout<Figure: View>: View {
    let title: String
    let message: String
    @ViewBuilder var figure: () -> Figure

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                OnboardingTitle(text: title)
                    .onboardingReveal(0)
                OnboardingMessage(text: message)
                    .onboardingReveal(1)
            }
            .padding(.top, 22)

            Color.clear
                .frame(minHeight: 20, maxHeight: 56)
            figure()
            Spacer(minLength: 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Typography

struct OnboardingTitle: View {
    let text: String
    var size: CGFloat = 26

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .semibold))
            .tracking(size >= 30 ? -0.7 : -0.35)
            .foregroundStyle(.primary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct OnboardingMessage: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14))
            .lineSpacing(2)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 460)
    }
}

// MARK: - Surfaces

extension View {
    /// Raised card on the canvas (see `scalarRaised`): lit from above with a specular top rim and
    /// a midnight-tinted shadow. Selection draws an accent border and turns the shadow blue.
    func onboardingCard(cornerRadius: CGFloat = 12, isSelected: Bool = false) -> some View {
        scalarRaised(cornerRadius: cornerRadius, isSelected: isSelected, elevation: .medium, clips: true)
    }
}

// MARK: - Buttons

/// Quiet text button for secondary navigation (Back, Skip).
struct OnboardingGhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        OnboardingGhostButtonBody(configuration: configuration)
    }
}

private struct OnboardingGhostButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.system(size: 13))
            .foregroundStyle(hovered && isEnabled ? Color.primary : Color.secondary)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.10 : (hovered && isEnabled ? 0.06 : 0)))
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .animation(.easeOut(duration: 0.12), value: hovered)
            .onHover { hovered = $0 }
    }
}

/// Inline text action in the accent colour ("Use a different shortcut").
struct OnboardingLinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.accentColor)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

// MARK: - Progress

/// Five short segments, one per step after Welcome; reached steps fill with glossy Scalar Blue.
/// Earlier steps are clickable to jump back.
struct OnboardingProgress: View {
    let steps: [OnboardingModel.Step]
    let current: OnboardingModel.Step
    var onSelect: (OnboardingModel.Step) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                let reached = step.rawValue <= current.rawValue
                Button {
                    onSelect(step)
                } label: {
                    ZStack {
                        Capsule()
                            .fill(Color.primary.opacity(0.13))
                        ScalarAccentGloss(shape: Capsule(), lift: 0.4)
                            .opacity(reached ? 1 : 0)
                    }
                    .frame(width: 20, height: 4)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(step.rawValue > current.rawValue)
                .help(step.shortTitle)
                .accessibilityLabel("Step \(index + 1) of \(steps.count): \(step.shortTitle)")
            }
        }
        .animation(.easeOut(duration: 0.25), value: current)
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
            caps.append(KeycapSpec(id: entry.word, symbol: entry.symbol, word: entry.word, width: 78, carbonModifier: entry.flag))
        }

        let name = HotKeyFormatter.keyName(for: keyCode)
        if name == "Space" {
            caps.append(KeycapSpec(id: "main", symbol: "", word: "space", width: 214, carbonModifier: nil))
        } else {
            caps.append(KeycapSpec(id: "main", symbol: name, word: nil, width: name.count > 2 ? 78 : 64, carbonModifier: nil))
        }
        return caps
    }
}

/// A keyboard key with real travel: the face drops onto its base while held.
/// Once the shortcut has worked, legends and edge take the accent colour.
struct OnboardingKeycap: View {
    let spec: KeycapSpec
    var height: CGFloat = 60
    var isPressed: Bool = false
    var isLit: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    private let travel: CGFloat = 4

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let dark = colorScheme == .dark

        ZStack(alignment: .top) {
            // Base: the part of the key you only see below the face.
            shape
                .fill(dark ? Color(red: 0.055, green: 0.063, blue: 0.10) : Color(red: 0.78, green: 0.80, blue: 0.865))
                .frame(height: height)
                .offset(y: travel)

            // Face
            shape
                .fill(
                    LinearGradient(
                        colors: dark
                            ? [Color(white: 0.245), Color(white: 0.205)]
                            : [Color.white, Color(red: 0.965, green: 0.968, blue: 0.976)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(shape.fill(Color.accentColor.opacity(isLit ? (dark ? 0.14 : 0.07) : 0)))
                .overlay(
                    shape.strokeBorder(
                        isLit ? Color.accentColor.opacity(0.75) : (dark ? Color.white.opacity(0.08) : Color.black.opacity(0.10)),
                        lineWidth: isLit ? 1 : 0.5
                    )
                )
                .overlay(
                    // Specular rim where the light from above hits the face.
                    shape
                        .inset(by: isLit ? 1 : 0.5)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(dark ? 0.12 : 0.9), Color.white.opacity(0)],
                                startPoint: .top,
                                endPoint: UnitPoint(x: 0.5, y: 0.3)
                            ),
                            lineWidth: 1
                        )
                )
                .overlay(legend)
                .frame(height: height)
                .offset(y: isPressed ? travel - 0.5 : 0)
        }
        .frame(width: spec.width, height: height + travel, alignment: .top)
        .shadow(
            color: isLit
                ? Color.accentColor.opacity(dark ? 0.30 : 0.22)
                : ScalarBrand.midnight.opacity(dark ? 0.50 : 0.12),
            radius: isLit ? 10 : 7,
            y: 5
        )
        .animation(.spring(response: 0.16, dampingFraction: 0.7), value: isPressed)
        .animation(.easeOut(duration: 0.25), value: isLit)
        .accessibilityElement()
        .accessibilityLabel(spec.word ?? spec.symbol)
    }

    private var legendColor: Color {
        if isLit { return .accentColor }
        return colorScheme == .dark ? Color.white.opacity(0.85) : Color.black.opacity(0.70)
    }

    @ViewBuilder
    private var legend: some View {
        if spec.carbonModifier != nil {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer(minLength: 0)
                    Text(spec.symbol)
                        .font(.system(size: 15))
                }
                Spacer(minLength: 0)
                if let word = spec.word {
                    Text(word)
                        .font(.system(size: 10.5, weight: .medium))
                }
            }
            .foregroundStyle(legendColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        } else if let word = spec.word {
            Text(word)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(legendColor)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 9)
        } else {
            Text(spec.symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(legendColor)
        }
    }
}

/// Compact inline keycap for hints like "⌘ ↩".
struct MiniKeycap: View {
    let text: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .frame(minWidth: 21, minHeight: 20)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(ScalarBrand.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(ScalarBrand.border, lineWidth: 0.5)
            )
            .shadow(color: ScalarBrand.midnight.opacity(colorScheme == .dark ? 0.70 : 0.16), radius: 0, y: 1)
    }
}
