import AppKit
import SwiftUI

// MARK: - Scalar Brand

/// Scalar's brand system: "a drop of liquid glass that answers". Every colour the app draws comes
/// from here, and every value matches the website's tokens (`src/styles/tokens.css`) unless a
/// comment says why it can't. See `docs/brand/README.md` for the reasoning behind each choice.
///
/// - **Mark:** the geometric italic ƒ, always drawn as one stroke, poured in molten glass
///   (amber where the light enters, orange through the body, ember where it pools).
/// - **Colour:** one hue, *Molten orange*. It is fixed here rather than read from
///   `Color.accentColor`, because macOS replaces an app's accent with the user's own whenever
///   System Settings › Appearance › Accent colour is anything but Multicolor. Every window root
///   applies it as the tint of system controls (`scalarWindowRoot`), and text fields take a molten
///   caret and an orange selection (`NSTextView.applyScalarTextColors`).
///   Orange reads as glass, light or a stroke, never as a large flat fill. Orange text always uses
///   `accentText` (Kiln), which passes WCAG AA in both appearances.
/// - **Neutrals:** porcelain by day, graphite by night; no tint of any other hue.
/// - **Depth:** liquid glass. Surfaces are translucent glass with a specular rim under one neutral
///   light (`ScalarAmbientLight`). Warm light appears only where molten glass casts it: from the ƒ
///   in the Quick Bar (`ScalarCastLight`), under the 3D ƒ and the icon (`ScalarMoltenGlow`), and
///   as the coloured shadow of icon tiles and selected cards (`castLight`).
/// - **Type:** SF Pro for interface text, the serif math renderer for anything mathematical,
///   SF Mono for literal input.
enum ScalarBrand {
    // MARK: Molten glass (fixed, independent of appearance)

    /// The lit end of the glass: tops of strokes, the start of plot curves. `#FFC21A`
    static let amberNSColor = NSColor.scalarHex(0xFFC21A)
    /// The body of the glass, and the app's accent. Same value as the `AccentColor` asset. `#FF6A10`
    static let moltenNSColor = NSColor.scalarHex(0xFF6A10)
    /// The deep, pooled end of the glass: feet of strokes, the tail of plot curves. `#E8261A`
    static let emberNSColor = NSColor.scalarHex(0xE8261A)

    static let amber = Color(nsColor: amberNSColor)
    static let molten = Color(nsColor: moltenNSColor)
    static let ember = Color(nsColor: emberNSColor)

    /// Amber → orange → ember: the colour of the glass along a stroke (stops as on the website).
    static let moltenGradient = Gradient(stops: [
        .init(color: amber, location: 0),
        .init(color: molten, location: 0.45),
        .init(color: ember, location: 1)
    ])

    /// The molten gradient poured top to bottom, for small glossy marks (progress segments).
    static let moltenVertical = LinearGradient(gradient: moltenGradient, startPoint: .top, endPoint: .bottom)

    /// The molten gradient across the ƒ as the website pours it: from the top of the hook (top
    /// right of the glyph's bounds) down to the foot (bottom left). Fitted to `ScalarMark`'s square
    /// frame, where the glyph spans x 0.19…0.81.
    static let moltenMark = LinearGradient(
        gradient: moltenGradient,
        startPoint: UnitPoint(x: 0.808, y: 0),
        endPoint: UnitPoint(x: 0.192, y: 1)
    )

    /// The molten gradient along x, for the primary plot curve.
    static func moltenShading(across rect: CGRect) -> GraphicsContext.Shading {
        .linearGradient(
            moltenGradient,
            startPoint: CGPoint(x: rect.minX, y: rect.midY),
            endPoint: CGPoint(x: rect.maxX, y: rect.midY)
        )
    }

    // MARK: Accent

    /// Molten orange, fixed (never the System Settings accent): strokes, carets, focus, toggles,
    /// selection rims, tints. Graphics only; it fails text contrast on porcelain.
    static let accentNSColor = moltenNSColor
    static let accent = molten

    /// Kiln: the one orange that may set text, links and small symbols.
    /// `#B93C0A` (5.2:1 on porcelain) by day, `#FF8A3D` (8.3:1 on graphite) by night.
    static let accentText = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xB93C0A),
        dark: .scalarHex(0xFF8A3D)
    ))

    /// A wash of orange light behind a selected row, tab or pill; set its label in `accentText`.
    static let accentWash = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xFF6A10, alpha: 0.12),
        dark: .scalarHex(0xFF6A10, alpha: 0.16)
    ))

    /// Selected text in every text field: orange at 28%, as on the website.
    static let selectionNSColor = NSColor.scalarHex(0xFF6A10, alpha: 0.28)

    // MARK: Light

    /// The warm core of the light the molten glass throws onto the ground.
    static let glowCore = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xFF8020, alpha: 0.34),
        dark: .scalarHex(0xFF6010, alpha: 0.30)
    ))

    /// The wide, faint edge of that light.
    static let glowEdge = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xFFBA48, alpha: 0.16),
        dark: .scalarHex(0xFF9628, alpha: 0.10)
    ))

    /// The orange light a glass object throws as its shadow.
    static let castLight = molten.opacity(0.32)

    // MARK: Neutrals (adapt to light / dark)

    /// Window ground behind every Scalar surface: porcelain `#F4F5F7` / graphite `#0B0C0E`.
    static let canvasNSColor = NSColor.scalarDynamic(
        light: .scalarHex(0xF4F5F7),
        dark: .scalarHex(0x0B0C0E)
    )
    static let canvas = Color(nsColor: canvasNSColor)

    /// Opaque raised surfaces: `#FFFFFF` / `#17181C`.
    static let surface = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xFFFFFF),
        dark: .scalarHex(0x17181C)
    ))

    /// Recessed wells inside a surface (e.g. a math preview): sunken `#ECEEF1` / `#111215`.
    static let well = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xECEEF1),
        dark: .scalarHex(0x111215)
    ))

    /// Hairlines: `line` on the website.
    static let border = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0x0E0F13, alpha: 0.08),
        dark: .scalarHex(0xFFFFFF, alpha: 0.08)
    ))

    /// Stronger hairlines around chips and keys: `line-strong` on the website.
    static let borderStrong = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0x0E0F13, alpha: 0.14),
        dark: .scalarHex(0xFFFFFF, alpha: 0.14)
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

    /// Meta lines, axis labels, line numbers: `#62666F` / `#8A8E98`.
    /// By day this is a step darker than the website's `#686D78`, which drops below 4.5:1 on
    /// sunken wells (4.46:1) and under the warm light (4.28:1); `#62666F` keeps at least 4.75:1.
    static let inkTertiary = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0x62666F),
        dark: .scalarHex(0x8A8E98)
    ))

    /// Text and symbols on an `ink` fill (the primary button, the plot readout).
    static let onInk = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xFFFFFF),
        dark: .scalarHex(0x0E0F13)
    ))

    /// The specular top edge of an `ink` fill: `action-rim` on the website.
    static let inkRim = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xFFFFFF, alpha: 0.22),
        dark: .scalarHex(0xFFFFFF, alpha: 0.90)
    ))

    /// The neutral colour every shadow takes. Nothing casts a coloured shadow except glass,
    /// which throws molten light (`castLight`).
    static let shade = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0x0E0F13),
        dark: .scalarHex(0x000000)
    ))

    // MARK: Glass (the website's `glass` utility)

    /// Top of a glass panel's body.
    static let glassStrong = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xFFFFFF, alpha: 0.78),
        dark: .scalarHex(0x1E2026, alpha: 0.72)
    ))

    /// The rest of a glass panel's body (from 46% down).
    static let glassBody = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xFFFFFF, alpha: 0.58),
        dark: .scalarHex(0x1C1E24, alpha: 0.50)
    ))

    /// The bright specular rim where light enters the glass.
    static let glassRim = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xFFFFFF, alpha: 0.96),
        dark: .scalarHex(0xFFFFFF, alpha: 0.20)
    ))

    /// The faint rim on the far side of the glass.
    static let glassRimLow = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0xFFFFFF, alpha: 0.35),
        dark: .scalarHex(0xFFFFFF, alpha: 0.06)
    ))

    /// The 0.5pt edge that keeps glass legible on a ground of the same lightness.
    static let glassEdge = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0x0E0F13, alpha: 0.07),
        dark: .scalarHex(0xFFFFFF, alpha: 0.07)
    ))

    /// The shade along the inside of a glass panel's foot.
    static let glassShade = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0x0E0F13, alpha: 0.045),
        dark: .scalarHex(0x000000, alpha: 0.25)
    ))

    /// Tight contact shadow under glass and buttons.
    static let shadowNear = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0x141620, alpha: 0.10),
        dark: .scalarHex(0x000000, alpha: 0.40)
    ))

    /// Long, soft drop under glass and buttons.
    static let shadowFar = Color(nsColor: .scalarDynamic(
        light: .scalarHex(0x141620, alpha: 0.13),
        dark: .scalarHex(0x000000, alpha: 0.50)
    ))

    /// The Quick Bar's Liquid Glass tint: clear porcelain glass by day, graphite glass by night,
    /// at the opacity the user's Glass setting asks for.
    static func quickGlassTint(alpha: CGFloat) -> NSColor {
        .scalarDynamic(
            light: .scalarHex(0xFFFFFF, alpha: alpha),
            dark: .scalarHex(0x1C1E24, alpha: min(alpha + 0.06, 0.80))
        )
    }

    // MARK: Keys (the website's keycaps)

    static let keyTop = Color(nsColor: .scalarDynamic(light: .scalarHex(0xFFFFFF), dark: .scalarHex(0x2C2E34)))
    static let keyBottom = Color(nsColor: .scalarDynamic(light: .scalarHex(0xEEF0F3), dark: .scalarHex(0x222328)))
    static let keySide = Color(nsColor: .scalarDynamic(light: .scalarHex(0xCFD3DA), dark: .scalarHex(0x08090B)))
    static let keyLegend = Color(nsColor: .scalarDynamic(light: .scalarHex(0x2A2C33), dark: .scalarHex(0xE6E8EC)))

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

    /// An sRGB colour from a 24-bit hex value, e.g. `0xFF6A10`.
    static func scalarHex(_ value: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: alpha
        )
    }
}

extension NSTextView {
    /// The brand's text input: a molten caret and an orange selection, whatever accent the user
    /// picked in System Settings. `ScalarWindow` and `ScalarPanel` apply it to their field editors.
    func applyScalarTextColors() {
        insertionPointColor = ScalarBrand.accentNSColor
        selectedTextAttributes = [.backgroundColor: ScalarBrand.selectionNSColor]
    }
}

extension View {
    /// Maps the hierarchical text styles (`.primary`, `.secondary`, `.tertiary`) onto the brand
    /// inks. For opaque windows; glass surfaces keep the system's vibrant styles.
    func scalarInk() -> some View {
        foregroundStyle(ScalarBrand.ink, ScalarBrand.inkSecondary, ScalarBrand.inkTertiary)
    }

    /// Apply once at the root of every opaque window: the brand inks, and Molten orange as the
    /// tint of every system control (switches, sliders, progress bars), whatever accent the user
    /// picked in System Settings.
    func scalarWindowRoot() -> some View {
        scalarInk().tint(ScalarBrand.accent)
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

/// The ƒ mark poured in molten glass, as it sits in the Quick Bar and on the website.
struct ScalarMoltenMark: View {
    var size: CGFloat = 18
    var weight: CGFloat = 1

    var body: some View {
        ScalarMark(size: size, weight: weight)
            .foregroundStyle(ScalarBrand.moltenMark)
    }
}

/// Scalar's app icon as the website shows it: the rendered glass ƒ on porcelain by day and on
/// graphite by night (`ScalarBrandIcon` image set, which follows the appearance).
/// `size` is the visible squircle; the image's transparent margin overhangs it, as in Finder.
struct ScalarBrandIcon: View {
    var size: CGFloat = 64

    var body: some View {
        // The squircle covers 824 of the icon's 1024 units.
        let imageSize = size * 1024 / 824
        Image("ScalarBrandIcon")
            .resizable()
            .interpolation(.high)
            .frame(width: imageSize, height: imageSize)
            .frame(width: size, height: size)
            .accessibilityElement()
            .accessibilityLabel("Scalar")
    }
}

/// The ƒ in molten glass, rendered in 3D with the website's glass shader (`ScalarGlyph3D`), floating
/// on the light it throws. It comes into focus once, then drifts slowly, as the website's finale
/// does; with Reduce Motion it simply appears.
struct ScalarGlassDrop: View {
    /// Height of the glyph.
    var height: CGFloat = 96

    @State private var shown = false
    @State private var floating = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image("ScalarGlyph3D")
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(height: height)
            .offset(y: floating ? -height * 0.06 : 0)
            .rotationEffect(.degrees(floating ? -1.2 : 0))
            .background {
                ScalarMoltenGlow()
                    .frame(width: height * 2.6, height: height * 1.7)
                    .offset(y: height * 0.18)
            }
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown ? 1 : 0.94)
            .blur(radius: shown ? 0 : 8)
            .onAppear(perform: play)
            .accessibilityElement()
            .accessibilityLabel("Scalar")
    }

    private func play() {
        guard !reduceMotion else {
            shown = true
            return
        }
        withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.9)) {
            shown = true
        }
        withAnimation(.easeInOut(duration: 3.5).repeatForever(autoreverses: true).delay(0.9)) {
            floating = true
        }
    }
}

// MARK: - Light

/// The brand's ground light: one neutral light from above, a faint sheen from the top of a canvas
/// with a slightly deeper floor, so flat windows read as lit. Never coloured: on the website, warm
/// light only exists where a glass object casts it ("The Light Has a Source"), which is
/// `ScalarCastLight` and `ScalarMoltenGlow`. Static; light never animates on its own.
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

/// The warm light a piece of molten glass throws across the surface it sits on, from `source`
/// (where the glass is): an orange core and a wide amber edge, over a slightly deeper floor. Used
/// where the ƒ itself is on screen, such as the Quick Bar, in place of the neutral ground light.
///
/// Its strength is capped (10% by day, 15% by night at the source) so tertiary text still passes
/// 4.5:1 where it falls on the lit ground.
struct ScalarCastLight: View {
    /// Where the glass sits, in unit coordinates of the view.
    var source: UnitPoint
    var intensity: Double = 1

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark

        ZStack {
            ZStack {
                EllipticalGradient(
                    colors: [ScalarBrand.glowEdge, ScalarBrand.glowEdge.opacity(0)],
                    center: source,
                    startRadiusFraction: 0,
                    endRadiusFraction: 1.0
                )
                EllipticalGradient(
                    colors: [ScalarBrand.glowCore, ScalarBrand.glowCore.opacity(0)],
                    center: source,
                    startRadiusFraction: 0,
                    endRadiusFraction: 0.62
                )
            }
            .opacity((dark ? 0.5 : 0.3) * intensity)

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

/// The pool of warm light under a glass object (the website's `molten-glow`): a strong core and a
/// wide faint edge, filling the frame it's given.
struct ScalarMoltenGlow: View {
    var intensity: Double = 1

    var body: some View {
        ZStack {
            EllipticalGradient(
                colors: [ScalarBrand.glowEdge, ScalarBrand.glowEdge.opacity(0)],
                center: .center,
                startRadiusFraction: 0,
                endRadiusFraction: 0.5
            )
            EllipticalGradient(
                stops: [
                    .init(color: ScalarBrand.glowCore, location: 0),
                    .init(color: ScalarBrand.glowCore.opacity(0), location: 0.7)
                ],
                center: .center,
                startRadiusFraction: 0,
                endRadiusFraction: 0.31
            )
        }
        .opacity(intensity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Glass

/// How far a glass surface sits above its canvas.
enum ScalarElevation {
    /// Groups and inline cards: a short, tight shadow.
    case low
    /// Hero cards and demos: the website's long, soft shadow.
    case medium
}

/// The shadow under a translucent surface, drawn only outside its shape (like CSS `box-shadow`),
/// so it never darkens the glass from below.
private struct ScalarOuterShadow: View {
    let cornerRadius: CGFloat
    let near: Color
    let far: Color
    let farRadius: CGFloat
    let farY: CGFloat

    var body: some View {
        let pad = farRadius * 2 + abs(farY) + 2
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: pad, dy: pad)
            guard rect.width > 0, rect.height > 0 else { return }
            let path = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: rect)

            var farLayer = context
            farLayer.addFilter(.shadow(color: far, radius: farRadius, x: 0, y: farY))
            farLayer.fill(path, with: .color(.black))

            var nearLayer = context
            nearLayer.addFilter(.shadow(color: near, radius: 1, x: 0, y: 1))
            nearLayer.fill(path, with: .color(.black))

            // Punch the surface itself out, leaving only the light it blocks around it.
            context.blendMode = .destinationOut
            context.fill(path, with: .color(.black))
        }
        .padding(-pad)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct ScalarGlassPanelModifier: ViewModifier {
    let cornerRadius: CGFloat
    let isSelected: Bool
    let elevation: ScalarElevation
    let clips: Bool

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let dark = colorScheme == .dark
        let low = elevation == .low

        content
            // Clip the content only; the glass and its shadow are drawn behind it, unclipped.
            .modifier(ScalarOptionalClip(shape: shape, isActive: clips))
            .background {
                ZStack {
                    ScalarOuterShadow(
                        cornerRadius: cornerRadius,
                        near: ScalarBrand.shadowNear,
                        far: isSelected ? ScalarBrand.castLight : ScalarBrand.shadowFar,
                        farRadius: low ? 7 : 22,
                        farY: low ? 4 : 14
                    )
                    // The body of the glass: denser where the light enters at the top.
                    shape.fill(
                        LinearGradient(
                            stops: [
                                .init(color: ScalarBrand.glassStrong, location: 0),
                                .init(color: ScalarBrand.glassBody, location: 0.46)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
            .overlay {
                ZStack {
                    // Edge, then the shade along the inside of the foot.
                    shape.strokeBorder(ScalarBrand.glassEdge, lineWidth: 0.5)
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [ScalarBrand.glassShade.opacity(0), ScalarBrand.glassShade],
                            startPoint: UnitPoint(x: 0.5, y: 0.7),
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                    // Specular rim: bright where the light enters (top left), faint on the far side.
                    shape.strokeBorder(
                        LinearGradient(
                            stops: [
                                .init(color: ScalarBrand.glassRim, location: 0),
                                .init(color: ScalarBrand.glassRim.opacity(0), location: 0.32),
                                .init(color: ScalarBrand.glassRimLow.opacity(0), location: 0.68),
                                .init(color: ScalarBrand.glassRimLow, location: 1)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                    if isSelected {
                        // Molten glass rim: deeper by day so it reads on light glass.
                        shape.strokeBorder(
                            LinearGradient(
                                colors: dark ? [ScalarBrand.amber, ScalarBrand.molten] : [ScalarBrand.molten, ScalarBrand.ember],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.25
                        )
                    }
                }
                .allowsHitTesting(false)
            }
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
    /// A pane of liquid glass raised off the canvas (the website's `glass` utility): a translucent
    /// body that lets the warm light through, a specular rim bright at the top left, and a soft
    /// shadow around it. Selection rims it in molten glass and turns its shadow into orange light.
    /// - Parameter clips: clip the content to the surface's rounded shape.
    func scalarRaised(
        cornerRadius: CGFloat = 12,
        isSelected: Bool = false,
        elevation: ScalarElevation = .medium,
        clips: Bool = false
    ) -> some View {
        modifier(ScalarGlassPanelModifier(
            cornerRadius: cornerRadius,
            isSelected: isSelected,
            elevation: elevation,
            clips: clips
        ))
    }
}

private struct ScalarGlassChipModifier<S: InsettableShape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        content
            .background(shape.fill(ScalarBrand.surface.opacity(0.55)))
            .overlay(
                ZStack {
                    shape.strokeBorder(ScalarBrand.borderStrong, lineWidth: 0.5)
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [ScalarBrand.glassRim, ScalarBrand.glassRim.opacity(0)],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.35)
                        ),
                        lineWidth: 1
                    )
                }
                .allowsHitTesting(false)
            )
    }
}

extension View {
    /// A small piece of glass inside glass (the website's `glass-chip`): for pills, chips and
    /// labels that sit on a glass panel.
    func scalarGlassChip<S: InsettableShape>(in shape: S) -> some View {
        modifier(ScalarGlassChipModifier(shape: shape))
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

private struct ScalarInputFieldModifier: ViewModifier {
    let isFocused: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)

        content
            .textFieldStyle(.plain)
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background {
                ZStack {
                    // A soft halo of orange light outside the field while it has focus.
                    shape
                        .stroke(ScalarBrand.accent.opacity(isFocused ? 0.25 : 0), lineWidth: 5)
                    shape.fill(ScalarBrand.surface)
                }
            }
            .overlay(
                shape
                    .strokeBorder(
                        isFocused ? ScalarBrand.accent : ScalarBrand.borderStrong,
                        lineWidth: isFocused ? 1.25 : 0.5
                    )
                    .allowsHitTesting(false)
            )
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

extension View {
    /// A boxed text field (in place of `.roundedBorder`): a surface with a hairline edge that turns
    /// into a molten ring and halo on focus, instead of the System Settings accent's focus ring.
    func scalarInputField(isFocused: Bool) -> some View {
        modifier(ScalarInputFieldModifier(isFocused: isFocused))
    }
}

// MARK: - Accent Marks

/// A small mark of molten glass: the molten gradient lit from the top, a fine specular rim and
/// the orange light it throws. For marks that carry no text (progress segments, dots).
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

/// The selected state of a row, tab or pill: a wash of orange light inside a molten rim, with a
/// specular top edge (the website marks its active line the same way). Set the label in
/// `ScalarBrand.accentText`, which keeps 4.5:1 on the wash.
struct ScalarAccentWash<S: InsettableShape>: View {
    let shape: S

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark

        shape
            .fill(ScalarBrand.accentWash)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            ScalarBrand.molten.opacity(dark ? 0.55 : 0.42),
                            ScalarBrand.molten.opacity(dark ? 0.22 : 0.18)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
            )
            .overlay(
                shape
                    .inset(by: 0.75)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(dark ? 0.10 : 0.55), Color.white.opacity(0)],
                            startPoint: .top,
                            endPoint: .center
                        ),
                        lineWidth: 0.75
                    )
            )
            .allowsHitTesting(false)
    }
}

// MARK: - Buttons

/// Scalar's primary action button, as on the website: a graphite capsule with white text by day
/// (a white capsule with ink text by night) and a specular top edge. On hover a pool of molten
/// light rises inside it from below; pressing settles it to 97%.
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        let lit = hovered && isEnabled

        configuration.label
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(ScalarBrand.onInk)
            .padding(.horizontal, horizontalPadding)
            .frame(height: height)
            .background {
                ZStack {
                    shape.fill(ScalarBrand.ink)
                    // Molten light rising from below the capsule (120% × 140% at 50% 140%).
                    shape
                        .fill(
                            EllipticalGradient(
                                stops: [
                                    .init(color: ScalarBrand.molten.opacity(0.7), location: 0),
                                    .init(color: ScalarBrand.molten.opacity(0), location: 0.6)
                                ],
                                center: UnitPoint(x: 0.5, y: 1.4),
                                startRadiusFraction: 0,
                                endRadiusFraction: 1.3
                            )
                        )
                        .opacity(lit ? 1 : 0)
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [ScalarBrand.inkRim, ScalarBrand.inkRim.opacity(0)],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.35)
                        ),
                        lineWidth: 1
                    )
                }
                .compositingGroup()
                .shadow(color: ScalarBrand.shadowNear, radius: 1, y: 1)
                .shadow(color: ScalarBrand.shadowFar, radius: pressed ? 3 : 8, y: pressed ? 2 : 6)
            }
            .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(shape)
            .animation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.26), value: hovered)
            .animation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.16), value: pressed)
            .onHover { hovered = $0 }
    }
}

// MARK: - Icon Tiles

/// An SF Symbol on a small tile of glass. Prominent tiles are the app icon's material: a porcelain
/// (graphite by night) plate with the symbol in molten glass, throwing a little orange light.
/// `isProminent: false` draws a clear glass chip with a secondary symbol, for unselected states.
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
                shape
                    .fill(
                        LinearGradient(
                            colors: [ScalarBrand.keyTop, ScalarBrand.keyBottom],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(
                        color: ScalarBrand.shadowNear,
                        radius: max(0.5, size * 0.03),
                        y: max(0.5, size * 0.03)
                    )
                shape.strokeBorder(ScalarBrand.borderStrong, lineWidth: 0.5)
                shape
                    .inset(by: 0.5)
                    .strokeBorder(
                        LinearGradient(
                            colors: [ScalarBrand.glassRim, ScalarBrand.glassRim.opacity(0)],
                            startPoint: .top,
                            endPoint: .center
                        ),
                        lineWidth: 0.75
                    )

                // By day the glass deepens toward ember so the symbol holds up on porcelain;
                // by night it runs amber to orange on graphite. Decorative: always labelled.
                Image(systemName: systemName)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: dark ? [ScalarBrand.amber, ScalarBrand.molten] : [ScalarBrand.molten, ScalarBrand.ember],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            } else {
                Color.clear
                    .scalarGlassChip(in: shape)
                Image(systemName: systemName)
                    .font(.system(size: size * 0.46, weight: .medium))
                    .foregroundStyle(ScalarBrand.inkSecondary)
            }
        }
        .frame(width: size, height: size)
        .background {
            if isProminent {
                shape
                    .fill(ScalarBrand.molten)
                    .blur(radius: size * 0.2)
                    .opacity(dark ? 0.32 : 0.24)
                    .offset(y: size * 0.12)
            }
        }
        .accessibilityHidden(true)
    }
}
