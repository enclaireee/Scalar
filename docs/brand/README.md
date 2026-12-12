# Scalar brand

Scalar is a drop of liquid glass that answers. The ƒ mark is poured in molten glass (amber at the
top of each stroke, orange through the body, ember where it pools) and everything around it stays
neutral: porcelain by day, graphite by night. Orange is the only colour, and it always reads as
glass, light or a stroke, never as a large flat fill.

This is the macOS app's half of the brand shared with the Scalar website. The website's design
system (DESIGN.md, brand/README.md, `src/styles/tokens.css`) is the source of truth; this page
records how the app applies it. The shared implementation lives in
`ScalarApp/App/ScalarBrand.swift`, which holds every colour the app draws.

## Files

| File | What it is |
| --- | --- |
| `scalar-icon-light.png` | App icon, 1024 px, porcelain plate (the default icon) |
| `scalar-icon-dark.png` | App icon, 1024 px, graphite plate (dark appearance) |
| `scalar-glyph-3d.png` | The website's glass ƒ, rendered on its own (190 × 300 px) |
| `app-icon.svg` | Flat vector reference: the ƒ geometry and the molten gradient on the light plate |

The `AppIcon` asset holds both icon PNGs at every macOS size, with the dark set marked for the dark
appearance. `ScalarBrandIcon` holds the same artwork at 256 and 512 px for drawing inside the app.
`ScalarGlyph3D` holds the glass ƒ. All of them are rendered by the website's three.js scene
(`brand/render` in the website repository). Render them again there rather than redrawing them by
hand.

## Mark

The mark is the geometric italic **ƒ** from [`app-icon.svg`](app-icon.svg): one rounded stroke
for the stem and one for the crossbar, stroke width 58 on the 1024pt icon canvas.

| Use | How |
| --- | --- |
| Welcome tour | `ScalarGlassDrop(height:)`: the 3D glass ƒ over the pool of light it throws. It comes into focus once, then floats |
| Settings sidebar, About, Update | `ScalarBrandIcon(size:)`: the app icon artwork for the current appearance. About and Update set it over the molten glow |
| Quick Bar, welcome tour demos | `ScalarMoltenMark(size:)`: the ƒ filled with the molten gradient from the top of the stroke to its foot, along the same diagonal as the website's mark |
| Menu bar | `ScalarBrand.menuBarImage()`: template image, so macOS tints it |

Don't put the ƒ inside other shapes, recolour it, or rebuild it from a font glyph.

## Colour

**One hue.** Molten orange is fixed in `ScalarBrand.accent`. The `AccentColor` asset is molten
too, but the app never reads `Color.accentColor`. macOS swaps that colour for the user's own
accent whenever System Settings › Appearance › Accent colour is set to anything but Multicolor.
That's why the first pass of the rebrand still showed blue. Instead:

- Every window root applies `scalarWindowRoot()`, which maps `.primary`, `.secondary` and
  `.tertiary` onto the brand inks and tints system controls molten (`.tint`).
- Every window is a `ScalarWindow` and the Quick Bar is a `ScalarPanel`. Their text fields get a
  molten caret and an orange selection (`NSTextView.applyScalarTextColors`).
- Primary actions use `ScalarProminentButtonStyle` instead of the system's default button.
- Text fields use `scalarInputField` instead of the system focus ring.

| Token | Light | Dark | Use |
| --- | --- | --- | --- |
| `amber` | `#FFC21A` | `#FFC21A` | Lit end of the glass gradient |
| `molten` / `accent` | `#FF6A10` | `#FF6A10` | Strokes, carets, focus rings, plot markers, tints. Graphics only |
| `ember` | `#E8261A` | `#E8261A` | Pooled end of the glass gradient |
| `accentText` (Kiln) | `#B93C0A` | `#FF8A3D` | The only orange for text, links and small symbols (5.2:1 / 8.3:1) |
| `accentWash` | orange 12% | orange 16% | The light behind a selected row, line, tab or pill; its label is `accentText` |
| `selectionNSColor` | orange 28% | orange 28% | Selected text |
| `glowCore`, `glowEdge` | | | The two stops of the light molten glass throws |
| `castLight` | molten 32% | molten 32% | The coloured shadow of glass objects (icon tiles, held keys, a selected card) |
| `canvas` | `#F4F5F7` | `#0B0C0E` | Window ground (porcelain / graphite) |
| `surface` | `#FFFFFF` | `#17181C` | Opaque raised surfaces, fields, markers |
| `well` | `#ECEEF1` | `#111215` | Recessed areas inside a card |
| `ink` | `#0E0F13` | `#F2F3F5` | Primary text, the primary button, readout pills |
| `onInk` | `#FFFFFF` | `#0E0F13` | Text on an `ink` fill |
| `inkSecondary` | `#50545E` | `#A6AAB3` | Body text, secondary plot curves |
| `inkTertiary` | `#62666F` | `#8A8E98` | Meta lines, axis labels, line numbers |
| `border` / `borderStrong` | ink 8% / 14% | white 8% / 14% | 0.5pt hairlines (`line` / `line-strong`) |
| `glass*`, `shadowNear`, `shadowFar` | | | The website's `glass` utility, value for value |
| `key*` | | | The website's keycaps, value for value |
| `shade` | `#0E0F13` | black | Every neutral shadow |

The values match `tokens.css` with one exception. The daytime `inkTertiary` is `#62666F`, a step
darker than the website's `#686D78`. The website value measures 4.46:1 on wells and 4.28:1 under
the Quick Bar's warm light, which fails WCAG AA. `#62666F` keeps at least 4.75:1.

Green and red stay system colours where they carry meaning:

- **Green:** BIBO stable, the left half-plane wash.
- **Red:** errors, unstable systems, negative margins, recording, destructive actions.

Confirmations (copied, saved, shortcut set) use `accentText`, and so do warnings (Marginal, low
phase margin).

On/off toggles that aren't a selection (the Workbench's History, Plotter and Inspector buttons, a
custom plot range) show "on" with a neutral fill (`primary` at 10%), so a toolbar never has more
than one orange thing in it: the active sheet.

**Don't:**

- set text in `molten`;
- put orange on large flat areas;
- tint glass or shadows with any other hue;
- introduce a second accent.

## Depth

Depth is physical, as on the website: one neutral light from above, translucent glass with a
specular rim, neutral shadows. Warm light exists only where molten glass casts it ("The Light Has
a Source"): from the ƒ in the Quick Bar, under the 3D ƒ and the icon, and as the coloured shadow
of icon tiles and held keys. There is no free-floating orange haze behind content.

| Piece | Where | How |
| --- | --- | --- |
| `ScalarAmbientLight` | Behind the welcome tour, Workbench, About, Update | One neutral light from above: a faint white sheen and a slightly deeper floor. Never coloured |
| `ScalarCastLight` | Inside the Quick Bar glass | The warm light the molten ƒ throws into the glass from where it sits: an orange core and a wide amber edge, capped so tertiary text keeps 4.5:1 |
| `ScalarMoltenGlow` | Under the 3D ƒ and the icon in About and Update | The website's `molten-glow`: a strong core and a wide faint edge |
| `scalarRaised` | Inspector and About sections (`.flush`: rim and contact shadow, no drop), cards and the menu bar mock | The website's `glass`: translucent glass (78% at the top, 58% below), a 135° specular rim, a 0.5pt edge and a shade along the foot. It sits on a neutral contact shadow and a long soft drop, cut out under the glass so they never show through. Selected: a molten rim, and the glass throws orange light |
| `scalarGlassChip` | Example chips in the welcome tour | The website's `glass-chip`: surface at 55%, a strong hairline, a top rim |
| `scalarWell` | Math previews, the shortcut keys in About, the Reference search field | The well colour with a neutral inner shadow along the top edge |
| `scalarInputField` | Plot range fields, the update feed URL | A surface field with a strong hairline. Focused: a molten ring and a soft halo |
| `ScalarAccentWash` | Selected plot-mode pills, the active example chip, the active Workbench sheet tab, the chosen command-palette row | Orange light behind the label, a fine molten rim, a white top rim. Label in `accentText` |
| `ScalarAccentGloss` | Tour progress | The molten gradient lit from the top, a fine rim, a little cast light. No text on it |
| `ScalarProminentButtonStyle` | The one primary action on a screen; the default buttons in Update | The website's `action-button`: ink capsule (graphite by day, white by night) and a specular top edge. On hover, a pool of molten light rises from below. Scales to 0.97 on press |
| `ScalarIconTile` | Feature icons in the welcome tour | A small keycap plate with the symbol in molten glass and its orange light behind it. Not selected: a glass chip with the symbol in secondary ink |
| Keycaps | Welcome tour shortcut step | The website's keycaps: key-top to key-bottom face, key-side base, specular rim. Held keys take an orange wash, a molten edge and cast light |
| Quick Bar glass | `FloatingPanelController.adaptiveGlassTint` | System Liquid Glass with a neutral tint at the user's Glass opacity: white by day, `#1C1E24` by night. Lit from the ƒ by `ScalarCastLight` |

## Layout

Settings, the Workbench, About and Update share one set of tokens and components, all in
`ScalarBrand.swift`. The aim is the calm of System Settings: related things sit tight, groups
breathe, and every control is a standard one the user already knows.

| Token | Values | Use |
| --- | --- | --- |
| `ScalarSpace` | 2, 4, 8, 12, 16, 20, 24, 32 | Every padding and gap. 2 between a label and its caption, 8 between a section title and its card, 16 between a row's label and its control, 24 between sections and around window content |
| `ScalarRadius` | 6, 8, 12, 18 | Fields and keycaps, rows and highlights, cards, the floating sidebar. Nested shapes step down so corners stay concentric |
| `ScalarMetrics` | 52 / 44 / 30 | Toolbar band, side pane header, status bar. Rows are at least 44 tall with a 14 inset; compact controls are 24, fields 28 |
| `ScalarFont` | 15 / 13 / 12 / 11.5 / 11 | Window title, section title and body, pane title and controls, captions, meta. SF Pro only, at a 1.1–1.2 ratio |

| Component | Where | How |
| --- | --- | --- |
| `ScalarSection` | Inspector, About | A title in ink above one flush glass card, with an optional footnote below |
| `ScalarRow`, `ScalarToggleRow`, `ScalarRowDivider` | About | A label with an optional caption, and its control on the trailing edge. Dividers are inset from the leading edge |
| `ScalarSegmentedControl` | Angle unit, imaginary unit, plot type | The selected segment holds the accent wash and its label is set in `accentText`; the light slides between segments. `.inset` on cards, `.glass` on the canvas |
| `ScalarStepper` | Significant digits | − value + on a recessed track, adjustable with VoiceOver |
| `ScalarButtonStyle` | Every secondary action | A glass chip capsule with an ink label. `.destructive` sets the label in red. The one primary action on a screen stays `ScalarProminentButtonStyle` |
| `ScalarSearchField` | Settings sidebar, Reference, History | A recessed field with a magnifier and a clear button. Escape clears it; focus draws a molten ring |
| `ScalarModeToggle` | Quick Bar, Workbench toolbar | The RAD and j toggles on one Liquid Glass capsule |
| `ScalarEmptyState` | History, Inspector, plots, Reference | A quiet symbol, a short title, and one line that says what to do next |

**Settings.** Settings is set like a component datasheet, not a stack of cards. Each group is a
table on the bare canvas: its title in ink, a 1pt rule in ink at 78%, then one row per parameter,
each closed by a hairline. Every page shares two columns, so labels and controls line up from
top to bottom: the parameter name in a 152pt column, the control 16pt to its right, and, only
where the name doesn't say it all, one line of secondary ink under the control. Notes for a whole
group sit under the value column. There is no glass, ambient light or shadow on the content.

Math & EE opens on **Preview**: four inputs an engineer types every day (`sin(30)`, `sqrt(-4)`,
`4.7k || 10k`, an RC cutoff) answered as decimals with the current settings, in SF Mono. Each
line exercises a different group below it, and an answer rolls to its new value when a setting
changes. It's the one moving part of the window.

The sidebar is a plain contents list (page names, no symbols) on a pane of Liquid Glass floating
8pt inside the window on macOS 26, as in System Settings, and the standard vibrant sidebar before
that. The current page takes the accent wash. Its search field (⌘F) filters the pages and lights
up every matching row. The page title sits in the toolbar band, level with the window controls.
Pop-up menus stay native and are tinted ink, so the menu chevron never turns orange. The
components (`SpecSection`, `SpecRow`, `SpecToggle`, `SpecPreviewRow`) are private to
`SettingsView.swift`.

## Plots

The primary curve is stroked with the molten gradient along x (amber → orange → ember) at 2.5pt
(2.25pt in the Quick Bar). Under it is an orange area fill that fades from 22% to nothing, as on
the website. Secondary curves (overlays, Bode phase) use `inkSecondary`; overlays are told apart by
dash pattern.

| Element | Style |
| --- | --- |
| Hovered point, Bode cutoff | Hollow molten ring on a surface fill |
| Readouts (−3 dB) | Ink pill with `onInk` text |
| Roots, poles | Ink |
| Extrema | Secondary-ink rings |
| Zeros | Molten rings |

Stability keeps green and red.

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

Motion is physical and explains what happened.

- **Ease:** things settle into place on the website's long exponential ease-out
  (`cubic-bezier(0.16, 1, 0.3, 1)`).
- **State changes:** short fades.
- **Keycaps:** real key travel.
- **Plots:** draw in once.
- **The glass ƒ:** on the welcome tour it comes into focus once, then floats slowly: a few points
  up and −1.2°, on a 7 s cycle, like the website's hero. It's the only looping motion in the app.
- **Light:** never animates on its own. No breathing halos, no drifting haze.

Respect Reduce Motion everywhere. With it on, the ƒ simply appears and stays still, and buttons
don't scale.

## Where the app differs from the website

- **3D:** the website renders its glass live in three.js. The app uses pre-rendered images (the
  icon and the glass ƒ) and draws the rest as 2D glass, to stay light on the CPU and GPU.
- **Type:** the app keeps SF Pro (see Type above).
- **System colours:** menus, pop-up button highlights and other menu-style chrome follow the
  system accent. An app can't recolour them.
- **Icon:** the layered Icon Composer version of the icon isn't built yet. The app ships the
  flat light and dark renders.

## Voice

Short, plain, and specific. Say what happens ("Results update as you type"), not how amazing it is.
No exclamation marks. Name keys the way macOS does (⌥ Space, ⌘ ↩).
