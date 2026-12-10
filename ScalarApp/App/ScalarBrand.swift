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
