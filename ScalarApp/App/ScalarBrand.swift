import AppKit
import SwiftUI

// MARK: - Scalar Brand

/// Scalar's brand system, shared by the welcome tour and the rest of the app.
/// See `docs/brand/README.md` for the reasoning behind each choice.
///
/// - **Mark:** the geometric italic ƒ from `docs/brand/app-icon.svg`, always drawn as one stroke.
/// - **Colour:** one accent, *Scalar Blue*, shipped as the `AccentColor` asset so
///   `Color.accentColor` resolves to it (unless the user picked their own accent in System
///   Settings). The deep sapphire tile colours belong to the app icon only.
/// - **Neutrals:** quiet, very slightly cool greys that follow the system appearance.
/// - **Type:** SF Pro for interface text, the serif math renderer for anything mathematical,
///   SF Mono for literal input.
/// - **Motif:** engineering paper, used sparingly and never animated.
enum ScalarBrand {
    // MARK: Icon tile (fixed, independent of appearance)

    static let sapphire = Color(red: 0.243, green: 0.337, blue: 0.729)     // #3E56BA
    static let indigo = Color(red: 0.153, green: 0.212, blue: 0.502)       // #273680
    static let midnight = Color(red: 0.090, green: 0.114, blue: 0.322)     // #171D52
    static let periwinkle = Color(red: 0.482, green: 0.588, blue: 1.0)     // #7B96FF

    // MARK: Neutrals (adapt to light / dark)

    /// Window canvas behind every Scalar surface.
    static let canvasNSColor = NSColor.scalarDynamic(
        light: NSColor(srgbRed: 0.976, green: 0.979, blue: 0.988, alpha: 1),   // #F9FAFC
        dark: NSColor(srgbRed: 0.110, green: 0.118, blue: 0.137, alpha: 1)     // #1C1E23
    )
    static let canvas = Color(nsColor: canvasNSColor)

    /// Raised cards and controls that sit on the canvas.
    static let surface = Color(nsColor: .scalarDynamic(
        light: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),
        dark: NSColor(srgbRed: 0.153, green: 0.161, blue: 0.184, alpha: 1)     // #272930
    ))

    /// Recessed wells inside a card (e.g. a math preview).
    static let well = Color(nsColor: .scalarDynamic(
        light: NSColor(srgbRed: 0.953, green: 0.957, blue: 0.969, alpha: 1),   // #F3F4F7
        dark: NSColor(srgbRed: 0.118, green: 0.125, blue: 0.145, alpha: 1)     // #1E2025
    ))

    /// Hairline borders around cards and keys.
    static let border = Color(nsColor: .scalarDynamic(
        light: NSColor(white: 0, alpha: 0.09),
        dark: NSColor(white: 1, alpha: 0.09)
    ))

    // MARK: Menu bar

    /// The ƒ mark as a template image for the menu bar status item.
    static func menuBarImage() -> NSImage {
        let canvas = NSSize(width: 18, height: 18)
        let image = NSImage(size: canvas, flipped: true) { rect in
            let glyphHeight: CGFloat = 15.5
            let s = glyphHeight / ScalarGlyph.glyphBounds.height
            let ox = rect.midX - ScalarGlyph.glyphBounds.midX * s
            let oy = rect.midY - ScalarGlyph.glyphBounds.midY * s
            func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
                NSPoint(x: ox + x * s, y: oy + y * s)
            }

            let path = NSBezierPath()
            path.move(to: p(642, 322))
            path.curve(to: p(536, 334), controlPoint1: p(618, 272), controlPoint2: p(554, 274))
            path.curve(to: p(488, 688), controlPoint1: p(520, 388), controlPoint2: p(504, 590))
            path.curve(to: p(384, 712), controlPoint1: p(474, 752), controlPoint2: p(416, 758))
            path.move(to: p(432, 472))
            path.line(to: p(598, 472))
            path.lineWidth = max(1.6, ScalarGlyph.strokeWidth * s)
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Scalar"
        return image
    }
}

extension NSColor {
    /// A colour that resolves to `light` or `dark` with the drawing appearance.
    static func scalarDynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }
}

// MARK: - The ƒ Mark

/// The ƒ from `docs/brand/app-icon.svg` as a stroke centreline.
///
/// `.fit` scales the stroked glyph to fill `rect` (keeping its proportions); `.tile` maps the
/// icon's 824pt squircle onto `rect`, so the glyph lands exactly where it sits in the app icon.
struct ScalarGlyph: Shape {
    enum Part { case stem, crossbar, whole }
    enum Framing { case fit, tile }

    var part: Part = .whole
    var framing: Framing = .fit

    /// Stroke width in icon units (1024pt canvas).
    static let strokeWidth: CGFloat = 58
    /// Bounds of the stroked glyph in icon units.
    static let glyphBounds = CGRect(x: 355, y: 257.6, width: 316, height: 513.4)
    /// The icon squircle in icon units.
    static let tileBounds = CGRect(x: 100, y: 100, width: 824, height: 824)

    static func scale(in rect: CGRect, framing: Framing) -> CGFloat {
        let source = framing == .tile ? tileBounds : glyphBounds
        return min(rect.width / source.width, rect.height / source.height)
    }

    func path(in rect: CGRect) -> Path {
        let source = framing == .tile ? Self.tileBounds : Self.glyphBounds
        let s = Self.scale(in: rect, framing: framing)
        let ox = rect.midX - source.midX * s
        let oy = rect.midY - source.midY * s
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: ox + x * s, y: oy + y * s)
        }

        var path = Path()
        if part != .crossbar {
            path.move(to: p(642, 322))
            path.addCurve(to: p(536, 334), control1: p(618, 272), control2: p(554, 274))
            path.addCurve(to: p(488, 688), control1: p(520, 388), control2: p(504, 590))
            path.addCurve(to: p(384, 712), control1: p(474, 752), control2: p(416, 758))
        }
        if part != .stem {
            path.move(to: p(432, 472))
            path.addLine(to: p(598, 472))
        }
        return path
    }
}

/// The ƒ mark on its own, tinted by the current foreground style.
/// `size` is the glyph's height; it sits centred in a `size × size` square.
struct ScalarMark: View {
    var size: CGFloat = 18
    /// Multiplies the icon's stroke weight; small sizes read better slightly heavier.
    var weight: CGFloat = 1

    var body: some View {
        let s = size / ScalarGlyph.glyphBounds.height
        ScalarGlyph()
            .stroke(style: StrokeStyle(
                lineWidth: ScalarGlyph.strokeWidth * s * weight,
                lineCap: .round,
                lineJoin: .round
            ))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Scalar's app icon rebuilt in vectors, so it stays crisp at any size and the ƒ can be
/// written stroke by stroke (`stemProgress`, `barProgress`).
struct ScalarAppIcon: View {
    var size: CGFloat = 64
    var stemProgress: CGFloat = 1
    var barProgress: CGFloat = 1

    var body: some View {
        let k = size / ScalarGlyph.tileBounds.width
        let tile = RoundedRectangle(cornerRadius: 186 * k, style: .continuous)
        let stroke = StrokeStyle(lineWidth: ScalarGlyph.strokeWidth * k, lineCap: .round, lineJoin: .round)

        ZStack {
            tile.fill(
                LinearGradient(
                    stops: [
                        .init(color: ScalarBrand.sapphire, location: 0),
                        .init(color: ScalarBrand.indigo, location: 0.52),
                        .init(color: ScalarBrand.midnight, location: 1)
                    ],
                    startPoint: UnitPoint(x: 0.07, y: 0),
                    endPoint: UnitPoint(x: 0.93, y: 1)
                )
            )
            tile.fill(
                RadialGradient(
                    colors: [ScalarBrand.periwinkle.opacity(0.22), ScalarBrand.periwinkle.opacity(0)],
                    center: UnitPoint(x: 0.30, y: 0.22),
                    startRadius: 0,
                    endRadius: size * 0.65
                )
            )
            tile.strokeBorder(
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0.24), location: 0),
                        .init(color: .white.opacity(0.06), location: 0.45),
                        .init(color: .white.opacity(0.02), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: max(0.5, 3 * k)
            )

            ZStack {
                ScalarGlyph(part: .stem, framing: .tile)
                    .trim(from: 0, to: stemProgress)
                    .stroke(Color.white, style: stroke)
                ScalarGlyph(part: .crossbar, framing: .tile)
                    .trim(from: 0, to: barProgress)
                    .stroke(Color.white, style: stroke)
            }
            .shadow(color: Color(red: 0.035, green: 0.055, blue: 0.17).opacity(0.26), radius: 12 * k, y: 8 * k)
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Scalar")
    }
}

// MARK: - Depth

/// The brand's lighting, borrowed from the app icon: light falls from the top left through
/// sapphire glass. Canvases get a faint wash of Scalar Blue, raised surfaces catch it on their
/// top edge, and their shadows take the icon's midnight tint instead of neutral black.
/// Everything here is static; depth never animates on its own.

/// A soft, static wash of Scalar Blue from the top of a canvas, with a slightly deeper floor,
/// so flat windows read as lit from above.
struct ScalarAmbientLight: View {
    /// Where the light comes from, in unit coordinates of the view.
    var source: UnitPoint = UnitPoint(x: 0.32, y: -0.08)
    /// Scales the wash; 1 for full-window canvases, lower for small or busy surfaces.
    var intensity: Double = 1

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        let light = dark ? ScalarBrand.sapphire : ScalarBrand.periwinkle

        ZStack {
            EllipticalGradient(
                colors: [
                    light.opacity((dark ? 0.24 : 0.15) * intensity),
                    light.opacity(0)
                ],
                center: source,
                startRadiusFraction: 0,
                endRadiusFraction: 0.85
            )
            LinearGradient(
                colors: [
                    ScalarBrand.midnight.opacity(0),
                    ScalarBrand.midnight.opacity((dark ? 0.16 : 0.03) * intensity)
                ],
                startPoint: UnitPoint(x: 0.5, y: 0.45),
                endPoint: .bottom
            )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// How far a raised surface sits above its canvas.
enum ScalarElevation {
    /// Groups and inline cards: a short, tight shadow.
    case low
    /// Hero cards and demos: a longer, softer shadow.
    case medium
}

private struct ScalarRaisedModifier: ViewModifier {
    let cornerRadius: CGFloat
    let isSelected: Bool
    let elevation: ScalarElevation
    let clips: Bool

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let dark = colorScheme == .dark
        let low = elevation == .low
        let borderWidth: CGFloat = isSelected ? 1.5 : 0.5

        content
            .background {
                shape
                    .fill(ScalarBrand.surface)
                    .overlay(
                        // The top of every surface catches a little of the blue light.
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    ScalarBrand.periwinkle.opacity(dark ? 0.07 : 0.05),
                                    ScalarBrand.periwinkle.opacity(0)
                                ],
                                startPoint: .top,
                                endPoint: UnitPoint(x: 0.5, y: 0.6)
                            )
                        )
                    )
            }
            .modifier(ScalarOptionalClip(shape: shape, isActive: clips))
            .overlay {
                ZStack {
                    shape.strokeBorder(
                        isSelected ? Color.accentColor : ScalarBrand.border,
                        lineWidth: borderWidth
                    )
                    // Specular rim along the top edge, like the app icon's.
                    shape
                        .inset(by: borderWidth)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(dark ? 0.10 : 0.9), Color.white.opacity(0)],
                                startPoint: .top,
                                endPoint: UnitPoint(x: 0.5, y: 0.3)
                            ),
                            lineWidth: 1
                        )
                }
                .allowsHitTesting(false)
            }
            .shadow(
                color: ScalarBrand.midnight.opacity(dark ? 0.55 : 0.10),
                radius: low ? 0.5 : 1,
                y: low ? 0.5 : 1
            )
            .shadow(
                color: isSelected
                    ? Color.accentColor.opacity(dark ? 0.30 : 0.22)
                    : ScalarBrand.midnight.opacity(dark ? 0.40 : (low ? 0.07 : 0.10)),
                radius: low ? 6 : 14,
                y: low ? 2 : 6
            )
    }
}

/// Clips to `shape` only when `isActive`, leaving shadows and overhanging content intact otherwise.
private struct ScalarOptionalClip<S: Shape>: ViewModifier {
    let shape: S
    let isActive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isActive {
            content.clipShape(shape)
        } else {
            content
        }
    }
}

extension View {
    /// A surface raised off the canvas: lit from above, with a specular top rim and a
    /// midnight-tinted shadow. Selection draws an accent border and lifts the shadow into blue.
    /// - Parameter clips: clip the content to the surface's rounded shape.
    func scalarRaised(
        cornerRadius: CGFloat = 12,
        isSelected: Bool = false,
        elevation: ScalarElevation = .medium,
        clips: Bool = false
    ) -> some View {
        modifier(ScalarRaisedModifier(
            cornerRadius: cornerRadius,
            isSelected: isSelected,
            elevation: elevation,
            clips: clips
        ))
    }
}

private struct ScalarWellModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let dark = colorScheme == .dark

        content
            .background(shape.fill(ScalarBrand.well))
            .overlay(
                // Inner shadow along the top edge: the well sits below the surface around it.
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                ScalarBrand.midnight.opacity(dark ? 0.55 : 0.10),
                                ScalarBrand.midnight.opacity(0)
                            ],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.35)
                        ),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
            )
    }
}

extension View {
    /// A recessed well inside a raised surface (e.g. a math preview), shaded along its top edge.
    func scalarWell(cornerRadius: CGFloat = 8) -> some View {
        modifier(ScalarWellModifier(cornerRadius: cornerRadius))
    }
}

/// Scalar Blue with the app icon's lighting: bright at the top, a fine specular rim, and a soft
/// blue shadow, so a selected pill or badge sits just above its surface.
struct ScalarAccentGloss<S: InsettableShape>: View {
    let shape: S
    /// Shadow scale; 0 draws no shadow (for very small marks such as progress segments).
    var lift: CGFloat = 1

    var body: some View {
        shape
            .fill(Color.accentColor)
            .overlay(
                shape.fill(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.22), location: 0),
                            .init(color: .white.opacity(0), location: 0.55),
                            .init(color: .black.opacity(0.10), location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.40), .white.opacity(0)],
                        startPoint: .top,
                        endPoint: .center
                    ),
                    lineWidth: 0.75
                )
            )
            .shadow(color: Color.accentColor.opacity(lift > 0 ? 0.32 : 0), radius: 4 * lift, y: 2 * lift)
    }
}

/// Scalar's primary action button: Scalar Blue, lit from the top like the app icon, resting on
/// a soft blue shadow. Pressing settles it onto the surface.
struct ScalarProminentButtonStyle: ButtonStyle {
    enum Size {
        case small, regular, large
    }

    var size: Size = .regular

    func makeBody(configuration: Configuration) -> some View {
        ScalarProminentButtonBody(configuration: configuration, size: size)
    }
}

private struct ScalarProminentButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let size: ScalarProminentButtonStyle.Size

    @State private var hovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme

    private var height: CGFloat {
        switch size {
        case .small: return 22
        case .regular: return 28
        case .large: return 32
        }
    }

    private var horizontalPadding: CGFloat {
        switch size {
        case .small: return 10
        case .regular: return 14
        case .large: return 18
        }
    }

    private var fontSize: CGFloat {
        size == .small ? 11.5 : 13
    }

    private var cornerRadius: CGFloat {
        switch size {
        case .small: return 6
        case .regular: return 7
        case .large: return 8
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let pressed = configuration.isPressed
        let dark = colorScheme == .dark

        configuration.label
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, horizontalPadding)
            .frame(height: height)
            .background {
                ZStack {
                    shape.fill(Color.accentColor)
                    shape.fill(
                        LinearGradient(
                            stops: [
                                .init(color: .white.opacity(pressed ? 0.06 : (hovered ? 0.27 : 0.20)), location: 0),
                                .init(color: .white.opacity(0), location: 0.55),
                                .init(color: .black.opacity(pressed ? 0.16 : 0.10), location: 1)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(pressed ? 0.14 : 0.38), .white.opacity(0)],
                            startPoint: .top,
                            endPoint: .center
                        ),
                        lineWidth: 0.75
                    )
                    shape.strokeBorder(Color.black.opacity(dark ? 0.28 : 0.12), lineWidth: 0.5)
                }
            }
            .compositingGroup()
            .shadow(color: ScalarBrand.midnight.opacity(dark ? 0.55 : 0.18), radius: 0.5, y: 0.5)
            .shadow(
                color: Color.accentColor.opacity(pressed ? 0.14 : (dark ? 0.30 : 0.34)),
                radius: pressed ? 2 : 6,
                y: pressed ? 1 : 3
            )
            .scaleEffect(pressed ? 0.985 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(shape)
            .animation(.easeOut(duration: 0.12), value: hovered)
            .animation(.easeOut(duration: 0.08), value: pressed)
            .onHover { hovered = $0 }
    }
}

/// An SF Symbol on a small tile of the app icon's material: sapphire glass lit from the top
/// left. `isProminent: false` draws the same tile in neutral, for unselected states.
struct ScalarIconTile: View {
    let systemName: String
    var size: CGFloat = 28
    var isProminent: Bool = true

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        // Same corner ratio as the app icon's squircle (186 / 824).
        let shape = RoundedRectangle(cornerRadius: size * 0.2257, style: .continuous)

        ZStack {
            if isProminent {
                shape.fill(
                    LinearGradient(
                        colors: [ScalarBrand.sapphire, ScalarBrand.indigo],
                        startPoint: UnitPoint(x: 0.1, y: 0),
                        endPoint: UnitPoint(x: 0.9, y: 1)
                    )
                )
                shape.fill(
                    RadialGradient(
                        colors: [ScalarBrand.periwinkle.opacity(0.35), ScalarBrand.periwinkle.opacity(0)],
                        center: UnitPoint(x: 0.30, y: 0.20),
                        startRadius: 0,
                        endRadius: size * 0.75
                    )
                )
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.32), .white.opacity(0.04)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
            } else {
                shape.fill(ScalarBrand.surface)
                shape.fill(
                    LinearGradient(
                        colors: [Color.white.opacity(dark ? 0.05 : 0), Color.black.opacity(dark ? 0 : 0.035)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                shape.strokeBorder(ScalarBrand.border, lineWidth: 0.5)
            }

            Image(systemName: systemName)
                .font(.system(size: size * 0.46, weight: .medium))
                .foregroundStyle(isProminent ? Color.white : Color.secondary)
        }
        .frame(width: size, height: size)
        .shadow(
            color: ScalarBrand.midnight.opacity(isProminent ? (dark ? 0.55 : 0.25) : (dark ? 0.45 : 0.08)),
            radius: max(1, size * 0.07),
            y: max(0.5, size * 0.04)
        )
        .accessibilityHidden(true)
    }
}
