# Changelog

All notable changes to **Scalar** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.2.1] - 2026-12-12

### Fixed

- **Unit conversions**: Fixed case-sensitive lookups so `MW`, `MPa`, and `MHz` no longer collide with `mW`, `mPa`, and `mHz` (including `MW to dBm`); added `F ↔ K` temperature conversions; fixed `10 in to cm` splitting on `in` instead of `to`.
- **Parser & notation**: Added `%` modulo operator support; preserved arbitrary-precision 64-bit hex/bin/oct literals (`0xFFFFFFFFFFFFFFFF`) without crashing; preserved parentheses on left-nested powers like `(a^b)^c`; kept embedded calls like `factor(x^2 - 1) + 1` intact; fixed nested braces in `L{e^{-2t}}`, spaced micro units (`10 µF`), `"P"` (Peta) SI prefix, `y(y + 1)` implicit multiplication, and user variables shadowing SI prefixes or function names.
- **CAS, calculus & EE accuracy**:
  - Upgraded simultaneous linear system solving to complex arithmetic (`Eigen::MatrixXcd`) so AC circuit equations keep their imaginary parts.
  - Guarded L'Hôpital's rule to actual `0/0` forms so `limit((sin(x)+1)/x, x, 0)` no longer returns `1`.
  - Handled repeated irreducible quadratic factors (`power == 2`) and improper constant quotients (`dirac(t)`) in inverse Laplace and rational integration instead of silently dropping terms.
  - Rejected interior poles in definite integrals (`int(1/x^2, x, -1, 1)`) and complex regions in numeric GK15 fallback.
  - Stopped silently zeroing femto/atto-scale values (`1f`, `1e-19 + 1e-19`, `1e-13 + 2e-13j`) and fixed `NaN` complex formatting and rounding-boundary significant digits (`999.999` → `1.00 k`).
  - Simplified `sqrt(2)^2` to `2`, handled `parallel(0, 0) = 0` and large-value parallel scaling, scaled trig derivatives in `DEG` mode, shielded bound variable lists in `solve([eqs], [vars])`, classified repeated $j\omega$-axis poles (`1/s^2`) as Unstable, and prevented `NaN` pole samples from poisoning Bode phase unwrapping.
- **Engine safety & supervision**: Added cycle detection on recursive variables, parser/JSON recursion depth guards, signed-overflow protection in `sum`/`prod`, exponent/term caps in matrix and polynomial expansion, `std::sort` strict-weak-ordering fixes, and `CancelledError` propagation in Inspector. Hardened `EngineClient` with stderr draining, `F_SETNOSIGPIPE`, tracked timeout cancellation, `SIGKILL` escalation, and synchronous worker shutdown + scratchpad flush on quit.
- **Data safety & settings**: Corrupt `scratchpads.json` and `history.json` files are now backed up (`*.corrupt-<timestamp>.json`) before recovery instead of being overwritten; fixed `exportLatex()` stripping inline `# notes` and escaping `^`/`~`; guarded `ScalarSettings` against `NaN` recursion and `UInt32` overflow.
- **Auto-updater security & reliability**: Enforced HTTPS on feeds and downloads, moved download and SHA-256 verification off `@MainActor`, drained `ditto` stderr to prevent deadlocks, verified bundle ID and `codesign --verify --deep --strict`, checked App Translocation/writability before swapping, preserved `.bak` rollback until relaunch succeeds, matched host architecture (`arm64`/`x86_64`), and preserved `.readyToInstall` across background checks.
- **Workbench, Quick Mode & plotting**:
  - Smoothed trackpad scroll-wheel zooming, kept a 1:1 geometric aspect ratio and `imagUnit` labels on the s-plane Pole-Zero plot, split Bode fill across non-finite gaps, and enabled SI prefixes (`10k`, `100M`) in the Plot Range popover.
  - Quick Mode now updates live when Settings change and keeps `⌘1`–`⌘3` active during copy toasts.
  - Fixed plot resize cursor leaks, `copyPlotAsPNG` duplicate pasteboard items, spurious Undo toasts on Redo, hidden Inspector RPCs, global hotkey interference while recording a shortcut, `\mathcal{...}` / `\mathbb{...}` / `\displaystyle` rendering, and VoiceOver labels on formulas and plot controls.

## [1.2.0] - 2026-12-12

### Added

- **Command palette (⌘K)**: Type to find any Workbench command (sheets, lines, copying, panes, angle and imaginary unit, export) with its shortcut, or a syntax example to insert, such as `partfrac(1/(s*(s + 1)))` or `R = 4.7k  # Ω`. ↑ ↓ choose, Return runs, Esc closes. It's also in the ⋯ toolbar menu and View ▸ Command Palette.
- **Sheet and View menus**: The menu bar now lists the Workbench's commands with their shortcuts:
  - New Sheet ⌘T, Rename, Close and Clear Sheet.
  - Duplicate Line ⌘D, Move Line Up and Down (⌥↑ ⌥↓ while typing), Delete Line.
  - Copy Result, Copy Decimal ⌥⌘C, Copy LaTeX ⇧⌘C.
  - Inspect Line ⌘I, Plot Line ⇧⌘P, Pin to Plot Overlay, Scrub Value.
  - Show or hide History ⌃⌘S, Inspector ⌥⌘I and Plotter ⌥⌘P.
  - In the Workbench, ⌘C copies the selected line's answer when no text is selected, as in the Quick Bar.
- **Syntax hints and Tab completion**: Start a line with a command such as `laplace`, `partfrac`, `solve` or `int` and a hint under it says what the command does, with an example. While you're still typing its name, Tab finishes it (`partf` → `partfrac(`).
- **Notes after #**: End a line with `# note` (`R = 4.7k  # Ω`, `fc = 1/(2*pi*R*C)  # Hz`). The note never reaches the calculation, and a short one shows beside the answer like a unit. A line that starts with `#` is still a heading.
- **Workbench answers setting**: Settings ▸ Math & EE ▸ Workbench answers chooses whether a number shows its decimal or its exact form first.
- **Undo in the Workbench**: Deleting a line, closing a sheet, clearing a sheet, deleting a History entry and *Clear Unpinned* can all be undone with ⌘Z or Edit ▸ Undo, and redone with ⇧⌘Z. So can duplicating, moving and inserting lines. A short message says what was removed and that ⌘Z brings it back.
- **Decimals for every fractional answer**: Solutions, systems of equations, matrices and expressions with variables now show a decimal next to the exact answer whenever it holds a fraction or a constant. `2x^2 - 6x + 3 = 0` shows ≈ 2.366, 0.634 under the exact roots, `2x + y = 4, x - y = 1` shows x ≈ 1.667, y ≈ 0.6667, `[[1,2],[3,4]]^-1` shows the inverse with 1.5 and −0.5, and `x + 1/2` shows ≈ x + 0.5. Solutions use your number format and significant digits, appear in the Workbench beside each line, and are what ⌘⌥C copies and History shows. Whole-number answers such as `[3, 2]` stay as they are.
- **History in the Quick Bar**: Press ↑ in an empty Quick Bar to bring back your last calculation; keep pressing to go further back, and ↓ to come forward again.

### Changed

- **Return in the Quick Bar copies and closes**: Return now copies the answer, saves it to History and closes the Quick Bar, as in Spotlight. If the answer is still being worked out when you press Return, Scalar waits for it, so it never keeps the answer to what you typed a moment earlier.
- **Answers are kept even when you just read them**: Closing the Quick Bar with Esc, by clicking away or with the shortcut saves the answer on screen to History, so you no longer have to press Return first.
- **Shortcuts no longer override text editing**:
  - ⌘C in the Quick Bar copies the text you selected when there is a selection, and the answer otherwise.
  - ⌘⌫ in the Workbench deletes to the start of the line, as everywhere in macOS. On an empty line it deletes the line.
  - ⌘↑ and ⌘↓ in the Workbench go to the start and end of the line again. ↑ and ↓ still move between lines.
- **⌘1–⌘3 match the pills you see**: The Quick Bar shortcuts now follow the pills from left to right, the Plot pill included, and each pill's tooltip shows its shortcut. Before, the numbers could skip a pill or land two actions on ⌘3.
- **Settings, redesigned as a datasheet**: Settings no longer stacks glass cards. Each group is a ruled table on the plain window background, like the electrical characteristics table in a component datasheet.
  - **Two columns on every page:** The setting's name sits in a fixed left column and its control to the right, so everything lines up from top to bottom. A firm rule opens each group and a hairline closes each row.
  - **Fewer captions:** Only settings whose name doesn't say it all keep a line of explanation, set under the control. For example, Parallel as // still says that Workbench lines starting with // stop being comments.
  - **Live preview:** Math & EE opens on four real inputs (`sin(30)`, `sqrt(-4)`, `4.7k || 10k` and an RC cutoff) answered with your current settings. Change the angle unit, the imaginary unit, the number format, the digits, SI prefixes or the parallel operator, and the answers roll to their new values.
  - **Sidebar:** A plain list of page names, without symbols. On macOS 26 it's a pane of Liquid Glass floating inside the window, with the window controls on it. Earlier macOS versions get the standard vibrant sidebar. Search (⌘F) filters the pages and highlights every matching setting.
  - **Controls:** Angle unit and imaginary unit use a compact segmented control where only the selected segment holds the orange light. Pop-up menus are native and tinted ink. Significant digits uses a − / + stepper. Theme is chosen from three small window previews. The shortcut field no longer glows while recording.
  - **Updates:** The installed version, the update status with the one action that fits, release notes and download progress share one table. The feed URL sits under Advanced.
  - **General:** Restore Defaults asks for confirmation inside its row and says that your history and sheets are kept.
  - **Reference:** Each group is a two-column table of syntax and meaning. Click a line to copy it.
  - The window opens at 780 × 580 and can't be made narrower than 740 points, so the two columns always fit.
- **One layout system across the app**: Settings, Workbench, About and Update now share one spacing scale (4pt base), one set of corner radii, one type scale and one set of components (sections, rows, segmented control, stepper, buttons, search field, empty states). They're documented under Layout in `docs/brand/README.md`.
- **Workbench**:
  - The Inspector shows its results as grouped rows on one card instead of a separate card per result. Variables & Functions has a title above its card and a disclosure chevron.
  - History, Inspector and the plot pane have empty states that say what to do next.
  - The plot type switch (2D, Bode, Pole-Zero) uses the new segmented control.
  - The Range popover has Automatic and Apply buttons.
  - The status bar no longer wraps onto two lines. When the window is narrow, the key hints are hidden first.
- **Quick Bar and Workbench** share one RAD | j toggle.
- **Workbench answers are never cut off**: An answer sits beside its line while both fit. When they don't, it moves to its own line under the input, still right-aligned, instead of being truncated. A result wider than the whole sheet scrolls sideways.
- **Decimal first**: A number now leads with its decimal (`338.6`), with the exact form beside it, smaller (`= 50000/(47π)`). Symbolic answers, equations and matrices still lead with the exact form, followed by ≈ and the decimal.
- **Errors in plain words**: An engine error such as `Unexpected token ')'` now reads "There's an extra “)”", in red, with the character at fault marked and a hint for what to try. Unclosed and mismatched brackets, unknown characters, expressions that end too early, division by zero, wrong argument counts, singular matrices and unsolvable systems all get their own sentence. On the line you're typing, the message waits until you pause.
- **One ⋯ menu per line**: The copy, inspect and scrubber buttons that appeared only on hover, and still took room when hidden, are replaced by one ⋯ menu on the selected or hovered line. It holds Copy Result, Copy Decimal, Copy LaTeX, Inspect, Plot, Pin to Plot Overlay, Scrub Value, Duplicate, Move and Delete, the same as the right-click menu.
- **Calmer toolbar**: The sheet tabs and + now share one glass capsule, like a segmented control, and only the active sheet wears the molten wash. The History, Plotter and Inspector toggles, the plot range button, pinned chips and the Inspector's var and fn badges use a neutral fill, so orange marks just the active sheet and the selected line. A tab switches on the first click; double-click it to rename.
- **History fits narrow windows**: When the window is too narrow to keep the sheet comfortable beside History, History floats over the sheet instead of squeezing it. Click the sheet to put it away.
- **Plot controls appear on hover**: The zoom, reset and copy buttons show while the pointer is over the plot, or while it's zoomed or panned.
- **About and Software Update** use the shared sections, buttons and wells. About lists the shortcuts as rows with keycaps.

### Performance

- **Faster engine**:
  - Numeric evaluation for plots, Bode, numeric integrals and numeric solving compiles each expression once instead of walking the tree for every sample. A 5000-sample plot takes 5.4 ms (was 10.5 ms). Results are bit-identical.
  - `sum` and `prod` simplify once at the end instead of after every term. `sum(1/k^2, k, 1, 5000)` takes 10 ms (was 307 ms).
  - `expand` of powers like `(a+b)^16` reuses the expanded base and is about twice as fast.
- **Caching**: The engine remembers recent answers, parsed variable contexts and simplified bindings. A sheet keystroke that changes one line re-evaluates in about 10 ms (was about 60 ms). The Workbench also skips the engine for sheet lines whose inputs did not change. Parsed queries and rendered LaTeX are memoized.
- **Cancelling no longer restarts the engine**: A superseded evaluation, plot or inspector request is stopped inside the engine within about a millisecond, so its warm caches survive.
- **Separate analysis worker**: The Inspector, plots, Bode and pole-zero run in their own engine process, so a slow analysis never delays the next keystroke.
- **Sharper plots**: The 2D plot adds samples where the curve bends and near domain edges, such as √x close to 0. Plot data now travels as flat `xs` and `ys` arrays.

### Fixed

- **Bode phase axis**: The phase axis now spans the 45° gridlines around the curve. An RC filter shows 0° to −90° instead of −180° to 45°, with the curve squeezed into the top half.
- **The plot no longer goes blank** when you select a line with nothing to plot, such as `R = 4.7k`. The last plotted curve stays, redrawn with the new value.
- **Opening the plotter keeps the selected line in view** instead of hiding it under the plot.
- **Moving to a line no longer selects all of its text**, so the next key typed doesn't replace the line. The caret goes to the end of the line. Clicking a line no longer scrolls the sheet to centre it.
- **The Inspector shows "None"** in plain text for a transfer function without poles or zeros, instead of the word set as italic math.

### Removed

- The build no longer links MPFR, which the engine never used. `brew install gmp eigen xcodegen` is enough.

## [1.1.2] - 2026-12-11

### Changed

- **Rebrand: the molten drop**: The app now matches the new Scalar website, "a drop of liquid glass that answers".
  - **Icon and mark:** The app icon is the ƒ poured in molten glass (amber at the top, orange through the body, ember where it pools) on a porcelain plate, with a graphite plate in dark mode. The welcome tour opens on the website's 3D glass ƒ, which comes into focus and floats over the warm light it throws. Settings, About and Update show the new icon. The ƒ in the Quick Bar is filled with the molten gradient. The menu bar icon stays a template image.
  - **Orange everywhere it belongs:** Molten orange (`#FF6A10`) replaces Scalar Blue. Orange text uses the darker Kiln tone (`#B93C0A` light, `#FF8A3D` dark) so it passes WCAG AA. The orange is now fixed in the app, so a blue (or any other) accent chosen in System Settings no longer replaces it. That covers selections, the text caret and text selection, toggles, focus rings, default buttons, selected rows and tabs, and the plots.
  - **Liquid glass:** Cards and setting groups are translucent glass panels with a specular rim and soft neutral shadows, as on the website. The Quick Bar keeps its Liquid Glass, now lit warm by the molten ƒ. Primary buttons are ink capsules that glow orange from below on hover. Feature icons sit on small keycap plates in molten glass. The welcome tour's keycaps match the website's.
  - **Neutrals:** Grounds are porcelain and graphite, raised surfaces white and `#17181C`, and text uses the brand inks. Glass and shadows are neutral, with no blue tint.
  - **Plots:** The primary curve is drawn in the molten gradient over a fading orange fill. Hovered points and the Bode cutoff are marked with hollow orange rings, and the −3 dB readout is an ink pill. Secondary curves use the secondary ink, told apart by dash patterns.
  - **Status colours:** Confirmations and warnings use the brand orange. Green and red remain only where they mean stable or unstable, an error, recording, or a destructive action.

## [1.1.1] - 2026-12-10

### Changed
- **Depth**: Scalar now has a subtle 3D look taken from the app icon's lighting. A faint wash of Scalar Blue falls from the top of the welcome tour, Workbench, Settings and About. Cards and setting groups sit raised with a top highlight and blue-tinted shadows. Previews and search fields are recessed. Primary buttons, selected chips, plot tabs and the tour's progress use a glossy Scalar Blue. Feature icons and the Settings sidebar use small sapphire tiles. The Quick Bar glass leans slightly blue.
- **Welcome tour**: Redesigned to match the rest of the app. It now follows the system or app appearance instead of being forced dark. The animated aurora, floating glyphs, glows, gradient text and blur transitions are gone, replaced by a calm canvas, native segmented controls, a quiet progress bar, and rewritten copy. The live Quick Bar demo now uses the real Quick Bar width and the Scalar mark.
- **Brand system**: Scalar now has one shared visual language, documented in `docs/brand/README.md`: the ƒ mark from the app icon, a single accent (*Scalar Blue*), quiet neutrals that follow light and dark mode, typeset math, and a faint engineering-paper grid.
- **Main app branding**: Scalar Blue ships as the app's `AccentColor`, so selections, plots and prominent buttons use it (unless you chose your own accent in System Settings). The Quick Bar and the menu bar icon now use the Scalar ƒ mark instead of the generic `f(x)` symbol. The Settings sidebar shows the app icon and version, and the Workbench and Settings share the brand canvas colour.

### Fixed
- The welcome tour no longer opens hidden behind other windows on first launch, for example when Scalar was started from System Settings with **Open Anyway**. Clicking Scalar in the Dock while the tour is open now brings the tour forward instead of opening a Workbench window.

## [1.1.0] - 2026-12-10

### Added
- **First-Run Welcome Tour**: A dedicated, always-dark onboarding window on first launch with an animated aurora backdrop, a stroke-drawn ƒ mark, and depth-of-field transitions between six steps:
  - **Welcome** — brand hero with floating math glyphs.
  - **Shortcut** — tactile 3D keycaps that react to held modifiers and celebrate the real global hotkey; record a different shortcut inline, with a warning when another app already owns the combination.
  - **Quick Bar** — a live demo powered by the real CAS engine, with a typewriter tour of solve, parallel, derivative, integral, phasor and matrix examples plus engine timing.
  - **Preferences** — Electrical Engineering / Mathematics / Science presets (imaginary unit and number format), angle mode, and appearance.
  - **Workbench** — feature overview with a self-drawing Bode plot of an RC filter.
  - **All Set** — menu-bar locator, Launch at Login and Dock toggles, and a shortcut cheat sheet; finishing opens the Quick Bar.
- Replay the tour anytime via **Welcome Tour…** in the menu bar menu, the app menu, or **Settings → General**. Developers can force it with the `-ScalarShowOnboarding YES` launch argument.

### Changed
- **Workbench windows**: Workbench now runs in real native windows with a unified titlebar, cascading multi-window support (`⌘N`), native File/Edit/Window menus, and a Quick Mode bar that stays independent.
- **Scratchpad**: Per-window state, debounced saving, SI-aware variable chaining, inline parameter scrubbing, actionable Inspector cards, history pinning, and Markdown/LaTeX/PNG export.
- **Engine & parser**: User-defined functions work in evaluation, inspection and plots; better `ln`/`log` simplification and symbolic log/exp solving; compact input such as `ln30`; Bode, pole-zero and Inspector support for any single-variable transfer function.
- **Plotter**: Multi-curve overlays with a legend, live resampling while panning and zooming, gain/phase-margin and stability pills, and Retina PNG export.
- **Settings**: Redesigned sidebar with compact native rows and a searchable Reference tab for syntax and shortcuts.

## [1.0.0] - 2026-12-10

### Added
- **Quick Mode (Spotlight-style Floating Bar)**: Global hotkey (`⌥Space`) summons a native macOS Liquid Glass floating panel with instant evaluation, human-friendly math parsing, auto-balanced brackets, context-aware quick action pills, and inline compact plots.
- **Expanded Workbench**: Seamless morph (`⌘↩`) into a multi-sheet engineering scratchpad with live variable & function assignments, inspector transformations, pinned history, and full interactive graph viewport.
- **Native C++17 CAS & EE Engine (`scalar-engine`)**: Sub-millisecond exact symbolic algebra, polynomial factoring, calculus (`diff`, `integrate`, `limit`, `sum`), linear algebra (`det`, `rref`, `inv`, `eigen`), Laplace / inverse Laplace transforms, complex/phasor arithmetic, parallel impedance (`||`), SI prefix handling, and optional `libgiac` backend acceleration.
- **Native 120fps Plotting & Math Typesetting**: Zero-WebKit CoreGraphics / SwiftUI `Canvas` rendering for LaTeX math formulas, 2D Cartesian curves (with roots & extrema), Bode magnitude/phase plots (with cutoff frequency, gain margin, and phase margin), and s-plane Pole-Zero maps.
- **Lightweight Native Auto-Updater**: Zero-dependency `Foundation` + `URLSession` + `CryptoKit` updater supporting GitHub Releases API and custom `appcast.json` feeds, SemVer comparison, SHA-256 verification, and atomic `.app` swap-and-relaunch with rollback protection.
- **Release & CI Automation**: `scripts/build-release.sh` for Release `.app`, `.zip`, `.dmg`, SHA-256 checksums, and `appcast.json` generation, plus GitHub Actions CI and tagged Release workflows.
