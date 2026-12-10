import AppKit
import SwiftUI

// MARK: - Scalar Brand

/// Scalar's brand system: "a drop of liquid glass that answers". Every colour the app draws comes
/// from here (or from the `AccentColor` asset, which holds Molten orange).
/// See `docs/brand/README.md` for the reasoning behind each choice.
///
/// - **Mark:** the geometric italic ƒ from `docs/brand/app-icon.svg`, always drawn as one stroke,
///   poured in molten glass (amber at the top, orange through the body, ember where it pools).
/// - **Colour:** one hue, *Molten orange*, shipped as the `AccentColor` asset so
///   `Color.accentColor` resolves to it (unless the user picked their own accent in System
///   Settings). It reads as glass, light or a stroke, never as a large flat fill. Orange text
///   always uses `accentText` (Kiln), which passes WCAG AA in both appearances.
/// - **Neutrals:** porcelain by day, graphite by night; no tint of any other hue.
/// - **Type:** SF Pro for interface text, the serif math renderer for anything mathematical,
///   SF Mono for literal input.
/// - **Motif:** engineering paper, used sparingly and never animated.
enum ScalarBrand {
    // MARK: Molten glass (fixed, independent of appearance)

    /// The cool, lit end of the glass: tops of strokes, the start of plot curves. `#FFC21A`
    static let amberNSColor = NSColor.scalarHex(0xFFC21A)
    /// The body of the glass. Same value as the `AccentColor` asset. `#FF6A10`
    static let moltenNSColor = NSColor.scalarHex(0xFF6A10)
    /// The deep, pooled end of the glass: feet of strokes, the tail of plot curves. `#E8261A`
    static let emberNSColor = NSColor.scalarHex(0xE8261A)

    static let amber = Color(nsColor: amberNSColor)
    static let molten = Color(nsColor: moltenNSColor)
    static let ember = Color(nsColor: emberNSColor)

    /// Amber → orange → ember: the colour of the glass along a stroke.
    static let moltenGradient = Gradient(stops: [
        .init(color: amber, location: 0),
        .init(color: molten, location: 0.5),
        .init(color: ember, location: 1)
    ])

    /// The molten gradient poured top to bottom, for the ƒ and other glyphs.
    static let moltenVertical = LinearGradient(gradient: moltenGradient, startPoint: .top, endPoint: .bottom)

    /// The molten gradient along x, for the primary plot curve.
    static func moltenShading(across rect: CGRect) -> GraphicsContext.Shading {
        .linearGradient(
            moltenGradient,
            startPoint: CGPoint(x: rect.minX, y: rect.midY),
            endPoint: CGPoint(x: rect.maxX, y: rect.midY)
        )
    }

    // MARK: Accent

    /// Molten orange, through the `AccentColor` asset: strokes, carets, focus, selection, tints.
    /// Graphics only; it fails text contrast on porcelain.
    static let accent = Color.accentColor

    /// Kiln: the one orange that may set text, links and small symbols.
    /// `#B93C0A` (5.2:1 on porcelain) by day, `#FF8A3D` (8.3:1 on graphite) by night.
    static let accentText = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xB93C0A),
        dark: .scalarHex(0xFF8A3D)
    ))

    // MARK: Neutrals (adapt to light / dark)

    /// Window ground behind every Scalar surface: porcelain `#F4F5F7` / graphite `#0B0C0E`.
    static let canvasNSColor = NSColor.scalarDynamic(
        light: .scalarHex(0xF4F5F7),
        dark: .scalarHex(0x0B0C0E)
    )
    static let canvas = Color(nsColor: canvasNSColor)

    /// Raised cards and controls that sit on the ground: `#FFFFFF` / `#17181C`.
    static let surface = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xFFFFFF),
        dark: .scalarHex(0x17181C)
    ))

    /// Recessed wells inside a card (e.g. a math preview): sunken porcelain `#ECEEF1` by day.
    /// The brand defines no night well; `#101114` sits between graphite and its surface.
    static let well = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xECEEF1),
        dark: .scalarHex(0x101114)
    ))

    /// Hairline borders around cards and keys.
    static let border = Color(nsColor: .scalarDynamic(
        light: NSColor(white: 0, alpha: 0.09),
        dark: NSColor(white: 1, alpha: 0.09)
    ))

    /// Headlines, body emphasis and the primary button: `#0E0F13` / `#F2F3F5`.
    static let ink = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0x0E0F13),
        dark: .scalarHex(0xF2F3F5)
    ))

    /// Body copy and secondary plot curves: `#50545E` / `#A6AAB3`.
    static let inkSecondary = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0x50545E),
        dark: .scalarHex(0xA6AAB3)
    ))

    /// Meta lines, axis labels, line numbers: `#686D78` / `#8A8E98`.
    static let inkTertiary = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0x686D78),
        dark: .scalarHex(0x8A8E98)
    ))

    /// Text and symbols on an `ink` fill (the primary button, selected pills).
    static let onInk = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xFFFFFF),
        dark: .scalarHex(0x0E0F13)
    ))

    /// The neutral colour every shadow takes. Nothing casts a coloured shadow except glass,
    /// which throws molten light (`castLight`).
    static let shade = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0x0E0F13),
        dark: .scalarHex(0x000000)
    ))

    /// The orange light a glass object throws onto the ground beneath it.
    static let castLight = molten.opacity(0.32)

    // MARK: Icon plate

    /// Top of the app icon's neutral plate: `#FFFFFF` by day, `#2A2C33` by night.
    static let plateTop = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xFFFFFF),
        dark: .scalarHex(0x2A2C33)
    ))

    /// Bottom of the app icon's neutral plate: `#E7E9EE` by day, `#0B0C0E` by night.
    static let plateBottom = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xE7E9EE),
        dark: .scalarHex(0x0B0C0E)
    ))

    // MARK: Menu bar

    /// The ƒ mark as a template image for the menu bar status item, so macOS tints it.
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

    /// An opaque sRGB colour from a 24-bit hex value, e.g. `0xFF6A10`.
    static func scalarHex(_ value: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension View {
    /// Maps the hierarchical text styles (`.primary`, `.secondary`, `.tertiary`) onto the brand
    /// inks. Apply once at the root of each window.
    func scalarInk() -> some View {
        foregroundStyle(ScalarBrand.ink, ScalarBrand.inkSecondary, ScalarBrand.inkTertiary)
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

/// The ƒ mark poured in molten glass (amber at the top to ember at the foot), as it appears in
/// the Quick Bar and the welcome tour.
struct ScalarMoltenMark: View {
    var size: CGFloat = 18
    var weight: CGFloat = 1

    var body: some View {
        ScalarMark(size: size, weight: weight)
            .foregroundStyle(ScalarBrand.moltenVertical)
    }
}

/// Scalar's app icon rebuilt in vectors, so it stays crisp at any size and the ƒ can be
/// written stroke by stroke (`stemProgress`, `barProgress`): a neutral plate that follows the
/// appearance, and the ƒ in molten glass throwing its own orange light.
struct ScalarAppIcon: View {
    var size: CGFloat = 64
    var stemProgress: CGFloat = 1
    var barProgress: CGFloat = 1

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let k = size / ScalarGlyph.tileBounds.width
        let dark = colorScheme == .dark
        let tile = RoundedRectangle(cornerRadius: 186 * k, style: .continuous)
        let stroke = StrokeStyle(lineWidth: ScalarGlyph.strokeWidth * k, lineCap: .round, lineJoin: .round)
        // The glyph spans y 257.6…771 of the 1024pt canvas; map the gradient onto it.
        let glyphTop = (ScalarGlyph.glyphBounds.minY - ScalarGlyph.tileBounds.minY) / ScalarGlyph.tileBounds.height
        let glyphBottom = (ScalarGlyph.glyphBounds.maxY - ScalarGlyph.tileBounds.minY) / ScalarGlyph.tileBounds.height
        let glass = LinearGradient(
            gradient: ScalarBrand.moltenGradient,
            startPoint: UnitPoint(x: 0.5, y: glyphTop),
            endPoint: UnitPoint(x: 0.5, y: glyphBottom)
        )

        ZStack {
            tile.fill(
                LinearGradient(
                    colors: [ScalarBrand.plateTop, ScalarBrand.plateBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            tile.strokeBorder(
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(dark ? 0.22 : 0.95), location: 0),
                        .init(color: .white.opacity(dark ? 0.05 : 0.30), location: 0.45),
                        .init(color: ScalarBrand.shade.opacity(dark ? 0.30 : 0.06), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: max(0.5, 3 * k)
            )

            ZStack {
                strokes(stroke).foregroundStyle(glass)
                // Specular highlight along the top-left of each stroke, kept inside the glass.
                strokes(StrokeStyle(lineWidth: stroke.lineWidth * 0.26, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .offset(x: -stroke.lineWidth * 0.14, y: -stroke.lineWidth * 0.18)
                    .mask { strokes(stroke) }
            }
            .shadow(color: ScalarBrand.castLight, radius: 24 * k, y: 18 * k)
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Scalar")
    }

    private func strokes(_ style: StrokeStyle) -> some View {
        ZStack {
            ScalarGlyph(part: .stem, framing: .tile)
                .trim(from: 0, to: stemProgress)
                .stroke(style: style)
            ScalarGlyph(part: .crossbar, framing: .tile)
                .trim(from: 0, to: barProgress)
                .stroke(style: style)
        }
    }
}

// MARK: - Depth

/// The brand's lighting: one neutral light from above. Light only takes a colour where glass
/// throws it, so canvases get a faint neutral sheen from the top and a slightly deeper floor,
/// never a coloured haze. Everything here is static; depth never animates on its own.

/// A soft, static sheen from the top of a canvas, with a slightly deeper floor, so flat windows
/// read as lit from above.
struct ScalarAmbientLight: View {
    /// Where the light comes from, in unit coordinates of the view.
    var source: UnitPoint = UnitPoint(x: 0.32, y: -0.08)
    /// Scales the sheen; 1 for full-window canvases, lower for small or busy surfaces.
    var intensity: Double = 1

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark

        ZStack {
            EllipticalGradient(
                colors: [
                    Color.white.opacity((dark ? 0.045 : 0.30) * intensity),
                    Color.white.opacity(0)
                ],
                center: source,
                startRadiusFraction: 0,
                endRadiusFraction: 0.85
            )
            LinearGradient(
                colors: [
                    ScalarBrand.shade.opacity(0),
                    ScalarBrand.shade.opacity((dark ? 0.16 : 0.025) * intensity)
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
                        // The top of every surface catches a little of the light from above.
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(dark ? 0.035 : 0),
                                    Color.white.opacity(0)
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
                        isSelected ? ScalarBrand.accent : ScalarBrand.border,
                        lineWidth: borderWidth
                    )
                    // Specular rim along the top edge.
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
            // Tight contact shadow, then a long soft drop.
            .shadow(
                color: ScalarBrand.shade.opacity(dark ? 0.55 : 0.08),
                radius: low ? 0.5 : 1,
                y: low ? 0.5 : 1
            )
            .shadow(
                color: isSelected
                    ? ScalarBrand.accent.opacity(dark ? 0.30 : 0.22)
                    : ScalarBrand.shade.opacity(dark ? 0.40 : (low ? 0.06 : 0.08)),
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
    /// A surface raised off the canvas: lit from above, with a specular top rim and a neutral
    /// two-part shadow. Selection draws an accent border and the light a drop of glass throws.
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
                                ScalarBrand.shade.opacity(dark ? 0.55 : 0.09),
                                ScalarBrand.shade.opacity(0)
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

/// A small mark of molten glass: the molten gradient lit from the top, a fine specular rim and
/// the orange light it throws. For marks that carry no text (progress segments).
struct ScalarAccentGloss<S: InsettableShape>: View {
    let shape: S
    /// Shadow scale; 0 draws no shadow (for very small marks such as progress segments).
    var lift: CGFloat = 1

    var body: some View {
        shape
            .fill(ScalarBrand.moltenVertical)
            .overlay(
                shape.fill(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.28), location: 0),
                            .init(color: .white.opacity(0), location: 0.55)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.45), .white.opacity(0)],
                        startPoint: .top,
                        endPoint: .center
                    ),
                    lineWidth: 0.75
                )
            )
            .shadow(color: ScalarBrand.castLight.opacity(lift > 0 ? 1 : 0), radius: 4 * lift, y: 2 * lift)
    }
}

/// The primary capsule's material for selected pills that carry text: an `ink` fill (graphite by
/// day, white by night) with a specular top edge. Set the label in `ScalarBrand.onInk`.
struct ScalarInkGloss<S: InsettableShape>: View {
    let shape: S
    /// Shadow scale; 0 draws no shadow.
    var lift: CGFloat = 1

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark

        shape
            .fill(ScalarBrand.ink)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(dark ? 0.9 : 0.28), .white.opacity(0)],
                        startPoint: .top,
                        endPoint: .center
                    ),
                    lineWidth: 0.75
                )
            )
            .shadow(color: ScalarBrand.shade.opacity(dark ? 0.5 : 0.22 * lift), radius: 0.5 * lift, y: 0.5 * lift)
            .shadow(color: ScalarBrand.shade.opacity(dark ? 0.35 : 0.14 * lift), radius: 4 * lift, y: 2 * lift)
    }
}

/// Scalar's primary action button: a graphite capsule with white text by day, a white capsule
/// with ink text by night, a specular top edge, and on hover a sliver of molten light rising
/// inside it. Pressing settles it onto the surface.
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

    var body: some View {
        let shape = Capsule(style: .continuous)
        let pressed = configuration.isPressed
        let dark = colorScheme == .dark
        let lit = hovered && isEnabled && !pressed

        configuration.label
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(ScalarBrand.onInk)
            .padding(.horizontal, horizontalPadding)
            .frame(height: height)
            .background {
                ZStack {
                    shape.fill(ScalarBrand.ink)
                    // A sliver of molten light rising from the foot of the capsule on hover.
                    shape.fill(
                        LinearGradient(
                            colors: [ScalarBrand.molten.opacity(0), ScalarBrand.molten.opacity(lit ? 0.38 : 0)],
                            startPoint: UnitPoint(x: 0.5, y: 0.55),
                            endPoint: .bottom
                        )
                    )
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(pressed ? 0.10 : (dark ? 0.9 : 0.30)),
                                .white.opacity(0)
                            ],
                            startPoint: .top,
                            endPoint: .center
                        ),
                        lineWidth: 0.75
                    )
                }
            }
            .compositingGroup()
            .shadow(color: ScalarBrand.shade.opacity(dark ? 0.55 : 0.18), radius: 1, y: 1)
            .shadow(
                color: ScalarBrand.shade.opacity(pressed ? 0.08 : (dark ? 0.40 : 0.22)),
                radius: pressed ? 2 : 6,
                y: pressed ? 1 : 4
            )
            .scaleEffect(pressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(shape)
            .animation(.easeOut(duration: 0.18), value: hovered)
            .animation(.easeOut(duration: 0.08), value: pressed)
            .onHover { hovered = $0 }
    }
}

/// An SF Symbol on a small tile of the app icon's material: the neutral plate with the symbol
/// in molten glass. `isProminent: false` draws a plain surface tile with a secondary symbol, for
/// unselected states.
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
                        colors: [ScalarBrand.plateTop, ScalarBrand.plateBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(dark ? 0.22 : 0.95), ScalarBrand.shade.opacity(dark ? 0.30 : 0.10)],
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

            if isProminent {
                Image(systemName: systemName)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(ScalarBrand.moltenVertical)
            } else {
                Image(systemName: systemName)
                    .font(.system(size: size * 0.46, weight: .medium))
                    .foregroundStyle(ScalarBrand.inkSecondary)
            }
        }
        .frame(width: size, height: size)
        .shadow(
            color: ScalarBrand.shade.opacity(isProminent ? (dark ? 0.55 : 0.16) : (dark ? 0.45 : 0.07)),
            radius: max(1, size * 0.07),
            y: max(0.5, size * 0.04)
        )
        .accessibilityHidden(true)
    }
}
