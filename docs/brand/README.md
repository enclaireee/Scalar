# Scalar brand

Scalar is a fast, local math and engineering tool. The brand should feel like a well-made
instrument: precise, calm, and quiet until you need it. When in doubt, take something away.

The shared implementation lives in `ScalarApp/App/ScalarBrand.swift`.

## Mark

The mark is the geometric italic **ƒ** from [`app-icon.svg`](app-icon.svg): one rounded stroke
for the stem and one for the crossbar, stroke width 58 on the 1024pt icon canvas.

| Use | How |
| --- | --- |
| App icon, About, Settings sidebar, welcome tour | `ScalarAppIcon(size:)`: white ƒ on the sapphire squircle |
| Quick Bar input, small UI | `ScalarMark(size:)`: the ƒ alone, tinted by the foreground style |
| Menu bar | `ScalarBrand.menuBarImage()`: template image, so macOS tints it |

Don't put the ƒ inside other shapes, add glows to it, or rebuild it from a font glyph.
In the welcome tour it may write itself once (stem, then crossbar). Nowhere else is it animated.

## Colour

**One accent.** *Scalar Blue* is the `AccentColor` asset, so `Color.accentColor` resolves to it
everywhere, unless the user picked their own accent in System Settings (that choice wins).

| Token | Light | Dark | Notes |
| --- | --- | --- | --- |
| Scalar Blue (accent) | `#3F5FE0` | `#6C83FF` | 5.3:1 on white, 5.0:1 on the dark canvas |
| Canvas | `#F9FAFC` | `#1C1E23` | Window background |
| Surface | `#FFFFFF` | `#272930` | Cards, keys, menus |
| Well | `#F3F4F7` | `#1E2025` | Recessed areas inside a card |
| Border | black 9% | white 9% | 0.5pt hairlines |

The icon tile colours (`#3E56BA → #273680 → #171D52`, highlight `#7B96FF`) belong to the app icon
only. Don't use them as UI backgrounds.

Use system colours for meaning: green for success, orange for warnings and plot markers, red for
errors.

**Don't:** use gradients on text or buttons, add coloured glows or shadows, or introduce a second
accent.

## Type

- **Interface:** SF Pro (`.system`). Titles are semibold with slightly tight tracking; body text
  uses the secondary label colour.
- **Math:** always typeset with `MathFormulaView`, never as plain text.
- **Literal input and keys:** SF Mono (`.monospaced`).

## Motif

Engineering paper: 20pt minor lines with a heavier line every fifth, very faint, fading out
toward the bottom (`OnboardingPaper`). It's static and used behind the welcome tour only.

## Motion

Motion explains what happened; it isn't decoration. Prefer short ease-out fades (≤ 0.4s), real
key travel on keycaps, and plots that draw in once. Respect Reduce Motion everywhere. No looping
ambient animation, no blur transitions, no breathing halos.

## Voice

Short, plain, and specific. Say what happens ("Results update as you type"), not how amazing it is.
No exclamation marks. Name keys the way macOS does (⌥ Space, ⌘ ↩).
