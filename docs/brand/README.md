# Scalar brand

Scalar is a drop of liquid glass that answers. The ƒ mark is poured in molten glass (amber at the
top of each stroke, orange through the body, ember where it pools) and everything around it stays
neutral: porcelain by day, graphite by night. Orange is the only colour, and it always reads as
glass, light or a stroke, never as a large flat fill.

This is the macOS app's half of the brand shared with the Scalar website. The website's design
system (DESIGN.md, brand/README.md) is the source of truth; this page records how the app applies
it. The shared implementation lives in `ScalarApp/App/ScalarBrand.swift`, which holds every colour
the app draws.

## Files

| File | What it is |
| --- | --- |
| `scalar-icon-light.png` | App icon, 1024 px, porcelain plate (the default icon) |
| `scalar-icon-dark.png` | App icon, 1024 px, graphite plate (dark appearance) |
| `app-icon.svg` | Flat vector reference: the ƒ geometry and the molten gradient on the light plate |

The `AppIcon` asset holds both PNGs at every macOS size (the dark set marked for the dark
appearance). They are rendered by the website's three.js scene (`brand/render` in the website
repository); render them again there rather than redrawing the icon by hand.

## Mark

The mark is the geometric italic **ƒ** from [`app-icon.svg`](app-icon.svg): one rounded stroke
for the stem and one for the crossbar, stroke width 58 on the 1024pt icon canvas.

| Use | How |
| --- | --- |
| Welcome tour, Settings sidebar | `ScalarAppIcon(size:)`: the molten ƒ on the neutral plate, throwing orange light |
| Quick Bar, welcome tour demos | `ScalarMoltenMark(size:)`: the ƒ filled with the molten gradient, top to bottom |
| Menu bar | `ScalarBrand.menuBarImage()`: template image, so macOS tints it |
| About, Update windows | `NSApp.applicationIconImage`: the `AppIcon` asset |

Don't put the ƒ inside other shapes, recolour it, or rebuild it from a font glyph.
In the welcome tour it may write itself once (stem, then crossbar). Nowhere else is it animated.

## Colour

**One hue.** *Molten orange* is the `AccentColor` asset in both appearances, so
`Color.accentColor` (`ScalarBrand.accent`) resolves to it everywhere, unless the user picked their
own accent in System Settings (that choice wins for fills and system controls).

| Token | Light | Dark | Use |
| --- | --- | --- | --- |
| `amber` | `#FFC21A` | `#FFC21A` | Lit end of the glass gradient |
| `molten` / `accent` | `#FF6A10` | `#FF6A10` | Strokes, carets, focus, selection, tints. Graphics only |
| `ember` | `#E8261A` | `#E8261A` | Pooled end of the glass gradient |
| `accentText` (Kiln) | `#B93C0A` | `#FF8A3D` | The only orange for text, links and small symbols (5.2:1 / 8.3:1) |
| `canvas` | `#F4F5F7` | `#0B0C0E` | Window ground (porcelain / graphite) |
| `surface` | `#FFFFFF` | `#17181C` | Raised cards, keys, menus |
| `well` | `#ECEEF1` | `#101114` | Recessed areas inside a card |
| `ink` | `#0E0F13` | `#F2F3F5` | Primary text, the primary button |
| `inkSecondary` | `#50545E` | `#A6AAB3` | Body text, secondary plot curves |
| `inkTertiary` | `#686D78` | `#8A8E98` | Meta lines, axis labels, line numbers |
| `border` | black 9% | white 9% | 0.5pt hairlines |
| `shade` | `#0E0F13` | black | Every shadow (always neutral) |

Every window applies `.scalarInk()` at its root, which maps `.primary`, `.secondary` and
`.tertiary` onto the three inks.

Green (success) and red (errors, unstable poles) stay system colours for meaning. There is no
other orange: warnings use `accentText`.

**Don't:** set text in `molten`, put orange on large flat areas, tint glass or shadows with any
hue, or introduce a second accent.

## Depth

Depth is physical: neutral light from above, translucent glass, neutral shadows. The only
coloured light is the orange the molten glass throws (`castLight`).

| Piece | Where | How |
| --- | --- | --- |
| `ScalarAmbientLight` | Behind the welcome tour, Workbench, Settings, About; on the Quick Bar glass | A faint neutral sheen from the top, with a slightly deeper floor |
| `scalarRaised` | Cards, setting groups, inspector cards, the menu bar mock | Surface fill, a white specular rim on the top edge, a neutral contact shadow and a long soft drop. Selected: accent border and the light the glass throws |
| `scalarWell` | Math previews, the shortcut keys in About, the Reference search field | The well colour with a neutral inner shadow along the top edge |
| `ScalarAccentGloss` | Tour progress | The molten gradient lit from the top, a fine rim, a little cast light. No text on it |
| `ScalarInkGloss` | Selected pills and plot tabs | The ink capsule with a specular top edge; labels in `onInk` |
| `ScalarProminentButtonStyle` | The one primary action on a screen | Ink capsule (graphite by day, white by night), specular top edge, a sliver of molten light rising on hover, scale 0.97 on press |
| `ScalarIconTile` | Feature icons, Settings sidebar | An SF Symbol in molten glass on a small tile of the icon's neutral plate; plain surface and secondary ink when not selected |
| Quick Bar glass | `FloatingPanelController.adaptiveGlassTint` | System Liquid Glass with a neutral tint: white by day, `#17181C` by night |

## Plots

The primary curve is stroked with the molten gradient along x (amber → orange → ember) over a
faint orange area fill. Secondary curves (overlays, Bode phase) use `inkSecondary`; overlays are
told apart by dash pattern. Roots are ink dots, extrema secondary-ink rings, the −3 dB markers
molten strokes with Kiln labels.

## Type

The app keeps SF Pro. Funnel Display and Funnel Sans are for the website and marketing images only.

- **Interface:** SF Pro (`.system`). Titles are semibold with slightly tight tracking.
- **Math:** always typeset with `MathFormulaView`, never as plain text.
- **Literal input and keys:** SF Mono (`.monospaced`).

## Motif

Engineering paper: 20pt minor lines with a heavier line every fifth, very faint neutral ink,
fading out toward the bottom (`OnboardingPaper`). It's static and used behind the welcome tour
only, on top of the ambient light.

## Motion

Motion explains what happened; it isn't decoration. Prefer short ease-out fades (≤ 0.4s), real
key travel on keycaps, and plots that draw in once. Respect Reduce Motion everywhere. No looping
ambient animation, no blur transitions, no breathing halos.

## Voice

Short, plain, and specific. Say what happens ("Results update as you type"), not how amazing it is.
No exclamation marks. Name keys the way macOS does (⌥ Space, ⌘ ↩).
