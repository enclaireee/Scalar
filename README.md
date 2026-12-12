<div align="center">

<img src="docs/images/app-icon.png" alt="Scalar App Icon" width="112" height="112" />

<h1>Scalar</h1>

<p><strong>Instant, local symbolic math &amp; engineering workbench for macOS.</strong></p>

<p>
  <img src="https://img.shields.io/badge/macOS-14%2B%20%C2%B7%20Liquid%20Glass%20on%2026%2B-1E3A8A?style=flat-square" alt="macOS 14+ · Liquid Glass on 26+" />
  <img src="https://img.shields.io/badge/Apple%20Silicon-Native-0F172A?style=flat-square&logo=apple&logoColor=white" alt="Apple Silicon Native" />
  <img src="https://img.shields.io/badge/100%25%20Offline-Zero%20Cloud-1D4ED8?style=flat-square" alt="100% Offline" />
  <img src="https://img.shields.io/badge/Footprint-%3C15%20MB-0369A1?style=flat-square" alt="<15 MB Footprint" />
  <img src="https://img.shields.io/badge/License-MIT-334155?style=flat-square" alt="MIT License" />
</p>

<p>
  <a href="#installation--updates"><strong>Download</strong></a> &nbsp;&middot;&nbsp;
  <a href="#features">Features</a> &nbsp;&middot;&nbsp;
  <a href="#what-you-can-type">What You Can Type</a> &nbsp;&middot;&nbsp;
  <a href="#keyboard-shortcuts">Shortcuts</a> &nbsp;&middot;&nbsp;
  <a href="#for-developers">Build from Source</a>
</p>

<br />

<img src="docs/images/hero-quick-mode.png" alt="Scalar Quick Mode solving a symbolic quadratic equation with exact LaTeX typesetting" width="100%" />

</div>

<br />

## Why Scalar?

Stop opening browser tabs for Wolfram Alpha, Symbolab, or clunky web calculators every time you need to solve an equation, check an integral, or size an RC filter.

Press **`⌥ Space`** from anywhere on your Mac and Scalar appears in an instant—evaluating symbolic algebra, calculus, matrices, complex phasors, and Laplace transforms **in under 1 ms, 100% offline**.

- **Instant & Offline** — No browser tabs, no cloud latency, no account walls, and no internet connection required.
- **Built for macOS** — Pure native AppKit, SwiftUI, and C++17 with adaptive **Liquid Glass** translucency and 120fps hardware-accelerated plots.
- **Featherlight Footprint** — Zero Electron, zero WebKit, under 15 MB on disk, and automatic idle sleep so Scalar stays practically invisible in RAM.
- **Write Math Like a Human** — Type `2x^2 + 3x = 5`, `10k || 10k`, or `d/dx ln(x^2 + 1)` without fighting parentheses or boilerplate syntax.

---

<a id="features"></a>
## Features

### Quick Mode (`⌥ Space`)

A floating Spotlight-style math bar that stays out of your way until you need it.

- **Live "Interpreted As" Preview** — See your expression typeset cleanly in real time as you type, with automatic bracket balancing.
- **Exact + Multi-Format Readouts** — View exact symbolic answers right beside decimal approximations, polar phasors (`∠`), decibels (`dB`), and `hex`/`bin`/`oct` bases.
- **Context-Aware Action Pills (`⌘1`–`⌘3`)** — Jump straight to *Plot 2D*, *Bode*, *Factor*, *Simplify*, *Derivative*, or *Roots* without retyping.
- **Inline Auto-Plots** — Expand crisp **2D Cartesian** and **Bode** magnitude/phase plots directly inside Quick Mode, complete with automatic `-3 dB` cutoff markers.

<p align="center">
  <img src="docs/images/bode-quick-plot.png" alt="Scalar Quick Mode showing an RC filter transfer function with an inline Bode magnitude and phase plot" width="92%" />
</p>

<br />

### Comprehensive Workbench (`⌘ ↩`)

Press **`⌘ ↩`** at any time to smoothly expand Quick Mode into a full engineering scratchpad.

- **Multi-Tab Live Scratchpad (`⌘ T`)** — Organize calculations across sheets with cascading variables (`R = 4.7k`, `C = 100n`), custom functions (`H(s) = ...`), and `# comments`. Change one value at the top and every dependent line updates live.
- **Answers You Can Read Whole** — Numbers lead with their decimal (`338.6`, then `= 50000/(47π)`), or with the exact form if you prefer (Settings ▸ Math & EE). An answer that doesn't fit beside its line moves under it instead of being cut off, and a note after `#` (`R = 4.7k  # Ω`) sits beside it like a unit.
- **Errors in Plain Words** — "There's an extra “)”", with the character at fault marked in red and a hint for what to try.
- **Every Command Within Reach (`⌘ K`)** — The command palette, the Sheet and View menus and each line's ⋯ menu hold every action with its shortcut. Syntax hints appear as you type a command such as `laplace` or `partfrac`, and <kbd>Tab</kbd> finishes its name.
- **Wolfram-Style Result Inspector** — Click any line to explore alternate forms, exact vs. decimal values, derivatives, poles & zeros, partial fractions, and inverse Laplace transforms.
- **120fps Interactive Plotter** — Switch seamlessly between **2D Cartesian** (with root and extrema detection), **Bode** (magnitude, phase, cutoff frequency, and stability margins), and **s-Plane Pole-Zero** maps—with smooth pan, zoom, and crosshair readouts.
- **Searchable History Drawer** — Filter, revisit, or pin past calculations in one click.

<p align="center">
  <img src="docs/images/workbench-showcase.png" alt="Scalar Comprehensive Workbench showing History drawer, RC Filter scratchpad, interactive Bode plot, and Result Inspector" width="100%" />
</p>

<br />

### Tailored to How You Work (`⌘ ,`)

Configure Scalar through native macOS Settings so it matches your exact conventions:

- Toggle **`RAD` / `DEG`** and imaginary unit **`j` (EE) / `i` (Math)** from Settings or right inside the Quick Mode bar.
- Choose **Auto**, **Fixed**, **Scientific**, or **Engineering** number formatting and control significant digits.
- Enable **SI prefixes** (`4.7k`, `100n`, `22p`, `2.4G`), parallel impedance operators (`||` or `//`), and automatic numeric fallback for transcendental equations.
- Configure your global hotkey, appearance & Liquid Glass translucency, Dock icon visibility, built-in **searchable Reference** syntax guide, and **automatic updates**.

<p align="center">
  <img src="docs/images/settings-showcase.png" alt="Scalar redesigned macOS Settings window with sidebar navigation and Math & EE preferences" width="84%" />
</p>

---

<a id="what-you-can-type"></a>
## What You Can Type

Scalar understands natural mathematical and engineering notation out of the box.

### Everyday & Algebra
| Type This | What Scalar Does |
| --- | --- |
| `2x^2 + 3x = 5` | Solves equations automatically (exact roots + decimals) |
| `x + y = 5, x - y = 1` | Solves simultaneous systems of equations |
| `factor x^3 - 1` | Factors polynomials symbolically |
| `sin^2(x) + cos^2(x)` | Simplifies trig and algebraic identities (`1`) |
| `partfrac 1/(s*(s+1))` | Computes partial fraction decompositions |

### Calculus
| Type This | What Scalar Does |
| --- | --- |
| `d/dx ln(x^2 + 1)` | Symbolic differentiation (`d2/dx2` for higher order) |
| `int x^2 sin(x) dx` | Indefinite symbolic integration |
| `int_0^pi sin(x) dx` | Definite integration (`2`) |
| `lim x->0 sin(x)/x` | Symbolic limits (`1`) |
| `cos(x) = x` | Auto-falls back to high-precision numeric roots (`0.739085…`) |

### Linear Algebra
| Type This | What Scalar Does |
| --- | --- |
| `[[1,2],[3,4]]^-1` | Matrix inverse |
| `det [[1,2],[3,4]]` | Determinant |
| `eigen [[2,1],[1,2]]` | Eigenvalues and eigenvectors |
| `rref [[1,2,3],[4,5,6]]` | Reduced row echelon form |

### Electrical Engineering & Controls
| Type This | What Scalar Does |
| --- | --- |
| `10k \|\| 10k` | Parallel resistance / impedance (`5k`) |
| `3+4j` &nbsp;/&nbsp; `3+4j to polar` | Complex arithmetic with magnitude, phase (`5 ∠ 53.13°`), and dB |
| `5@30deg` &nbsp;/&nbsp; `5 ∠ 30°` | Direct phasor input in polar form |
| `1/(2*pi*4.7k*100n)` | SI engineering prefixes (`k`, `M`, `G`, `m`, `u`, `n`, `p`) |
| `laplace e^(-2t)` &nbsp;/&nbsp; `L^-1{1/(s+100)}` | Forward and inverse Laplace transforms |
| `1/(1 + s/1000)` | Transfer function analysis with one-click Bode & Pole-Zero plots |

### Conversions & Programmer Bases
| Type This | What Scalar Does |
| --- | --- |
| `10 to db` &nbsp;/&nbsp; `100 to db10` | Voltage (`20·log10`) and power (`10·log10`) decibel conversions |
| `255 to hex` &nbsp;/&nbsp; `0xFF to bin` | Instant hexadecimal, binary, octal, and decimal conversions |
| `100 rad/s to Hz` &nbsp;/&nbsp; `50 km/h to m/s` | Direct engineering and physical unit conversions |

> **Tip — Paste straight from PDFs, textbooks, and ChatGPT:**
> Scalar automatically normalizes Unicode math symbols (`×`, `÷`, `²`, `√`, `π`, `∠`, `°`) and raw LaTeX like `\frac{x^2+1}{x-1}`—just copy, paste, and get your answer.

---

<a id="keyboard-shortcuts"></a>
## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| <kbd>⌥</kbd> <kbd>Space</kbd> | Toggle Scalar Quick Mode from anywhere *(customizable in Settings)* |
| <kbd>⌘</kbd> <kbd>↩</kbd> | Switch between Quick Mode and Comprehensive Workbench |
| <kbd>↩</kbd> | Copy the answer, save it to History and close Quick Mode |
| <kbd>↑</kbd> / <kbd>↓</kbd> | Step through History in an empty Quick Mode bar |
| <kbd>Esc</kbd> | Dismiss Quick Mode (the answer is still saved to History) |
| <kbd>⌘</kbd> <kbd>1</kbd> – <kbd>⌘</kbd> <kbd>3</kbd> | Run the contextual Quick Action pills, left to right (*Plot*, *Factor*, *Simplify*, *Bode*, etc.) |
| <kbd>⌘</kbd> <kbd>C</kbd> | Copy plain result (or the selected text, when you've selected some); in the Workbench, the selected line's |
| <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>C</kbd> | Copy LaTeX formula |
| <kbd>⌘</kbd> <kbd>⌥</kbd> <kbd>C</kbd> | Copy decimal approximation |
| <kbd>⌘</kbd> <kbd>K</kbd> | Command palette: every Workbench command and syntax example *(Workbench)* |
| <kbd>⌘</kbd> <kbd>T</kbd> | Open a new Scratchpad sheet *(Workbench)* |
| <kbd>⌘</kbd> <kbd>D</kbd> | Duplicate the selected line *(Workbench)* |
| <kbd>⌥</kbd> <kbd>↑</kbd> / <kbd>⌥</kbd> <kbd>↓</kbd> | Move the line up or down *(Workbench)* |
| <kbd>⌘</kbd> <kbd>I</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>P</kbd> | Inspect / plot the selected line *(Workbench)* |
| <kbd>⌃</kbd> <kbd>⌘</kbd> <kbd>S</kbd> · <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>I</kbd> · <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>P</kbd> | Show or hide History · Inspector · Plotter *(Workbench)* |
| <kbd>Tab</kbd> | Finish a command's name while you type it (`partf` → `partfrac(`) *(Workbench)* |
| <kbd>⌘</kbd> <kbd>⌫</kbd> | Clear to the start of the line; on an empty line, delete it *(Workbench)* |
| <kbd>⌘</kbd> <kbd>Z</kbd> | Undo typing, a deleted, moved or duplicated line, a closed or cleared sheet, or removed History *(Workbench)* |
| <kbd>⌘</kbd> <kbd>,</kbd> | Open Scalar Settings |

---

<a id="installation--updates"></a>
## Installation & Updates

1. **Download** the latest macOS disk image (`Scalar-*-arm64.dmg`) from [**GitHub Releases**](https://github.com/enclaireee/Scalar/releases/latest).
2. **Drag** **Scalar.app** into your **Applications** folder.
3. **Launch** Scalar — a short welcome tour shows you the shortcut, lets you try the Quick Bar live, and sets your conventions. Then press **`⌥ Space`** to start calculating from anywhere.

You can replay the tour anytime from **Welcome Tour…** in Scalar's menu bar menu or **Settings → General**.

<p align="center">
  <img src="docs/images/welcome-tour.png" alt="Scalar first-run welcome tour introducing the app, math specimens, and offline workflow" width="86%" />
</p>

**Stay Up to Date Automatically:**
Choose **Check for Updates…** from Scalar's menu bar icon, the About window, or **Settings → Updates**. Scalar verifies every download with SHA-256 and updates itself safely in one click.

---

<a id="for-developers"></a>
<details>
<summary><strong>Building from Source &amp; Architecture (For Developers)</strong></summary>

<br />

### Architecture

Scalar is structured into three cleanly decoupled layers with **zero WebKit/Electron dependencies**:

```text
EngineeringCalc/
├── ScalarApp/            # Native macOS AppKit + SwiftUI frontend (Quick Mode, Workbench, 120fps Plots, Settings)
├── ScalarCore/           # Swift 6 library (MathParser, Models, EngineClient JSON-RPC, UpdateManager)
├── ScalarCoreTests/      # Swift Testing suite (Parser, Models, EngineClient, UpdateManager)
├── Engine/               # Standalone C++17 CAS & EE worker (`scalar-engine`) over newline-delimited JSON-RPC
│   ├── src/              # AST, parser, simplifier, polynomials, calculus, Eigen matrices, EE/Laplace/Bode
│   ├── Makefile          # Builds `scalar-engine` (auto-detects optional `libgiac`)
│   └── test_engine.sh    # End-to-end JSON-RPC engine test suite
├── scripts/
│   └── build-release.sh  # End-to-end Release build, verification, .zip/.dmg packaging & appcast.json generator
├── project.yml           # XcodeGen project specification for Scalar.app
└── Package.swift         # SwiftPM manifest for ScalarCore
```

- **Isolated Engine Supervision**: `EngineClient` supervises `scalar-engine` over stdin/stdout JSON-RPC with configurable evaluation timeouts and automatic idle sleep. Long-running symbolic queries can be cleanly interrupted without ever freezing the UI.
- **100% Native Rendering**: All LaTeX expressions render natively via `MathFormulaView`, and all plots render natively via `PlotCanvasView` (CoreGraphics / SwiftUI `Canvas`).

### Prerequisites

- **macOS 14.0+** (Apple Silicon `arm64` recommended; macOS 26+ enables native `NSGlassEffectView` Liquid Glass)
- **Xcode 16.0+** (with Command Line Tools)
- **Homebrew** dependencies:

```bash
brew install gmp eigen xcodegen
```

*(Optional)* For extended CAS integration and simplification via Giac:

```bash
brew install giac
```

### Build & Package Release

Use `scripts/build-release.sh` to compile the C++ engine, generate the Xcode project, build a Release `Scalar.app`, verify zero WebKit linkage, and package `.zip`, `.dmg`, `SHA256`, and `appcast.json` in `dist/`:

```bash
# Build Release Scalar.app + dist/Scalar-<version>-arm64.{zip,dmg} + appcast.json
./scripts/build-release.sh

# Build and verify Scalar.app only (skip .zip/.dmg packaging)
./scripts/build-release.sh --no-package

# Force Giac backend on or off (default: auto-detect)
USE_GIAC=1 ./scripts/build-release.sh
USE_GIAC=0 ./scripts/build-release.sh

# Check local toolchain & prerequisites without building
./scripts/build-release.sh --check-only
```

### Previewing the Welcome Tour

The onboarding tour runs automatically until it has been completed once (`scalar.completedOnboardingVersion` in `UserDefaults`). To show it on every launch while developing, add `-ScalarShowOnboarding YES` to the Scheme's *Arguments Passed On Launch*, or run:

```bash
open -a Scalar --args -ScalarShowOnboarding YES
```

### Running Tests

```bash
# Swift core & auto-updater tests (Swift 6)
swift test

# C++17 CAS & EE engine tests
make -C Engine test
```

### Auto-Updater Feed Configuration

Scalar includes a zero-dependency native auto-updater (`ScalarCore/Updater/UpdateManager.swift`) built on `Foundation`, `URLSession`, and `CryptoKit.SHA256`:

- **Default Feed**: Configured via `ScalarSettings.shared.updateFeedURL` (or `ScalarUpdateFeedURL` in `Info.plist`), defaulting to:
  ```text
  https://api.github.com/repos/enclaireee/Scalar/releases/latest
  ```
- **Supported Formats**:
  1. **GitHub Releases API JSON** — Parses `tag_name`, `name`, `body`, and `published_at`, selects the `Scalar-*-arm64.zip` asset, and verifies SHA-256 from release notes or a `.sha256` sidecar asset.
  2. **Custom `appcast.json`** — Host the `dist/appcast.json` generated by `scripts/build-release.sh` on any HTTPS server or GitHub Pages:
     ```json
     {
       "version": "1.1.1",
       "title": "Scalar 1.1.1",
       "releaseNotes": "Release notes...",
       "downloadURL": "https://github.com/enclaireee/Scalar/releases/download/v1.1.1/Scalar-1.1.1-arm64.zip",
       "sha256": "<64-char-hex-sha256>",
       "publishedAt": "2026-12-10T12:00:00Z"
     }
     ```
- **Atomic Bundle Swap**: Downloads are verified via SHA-256, extracted to a staging directory with `ditto`, validated for `Scalar.app/Contents/MacOS/Scalar`, swapped atomically with `.bak` rollback protection, and relaunched cleanly.

</details>

---

<p align="center">
  <sub>Scalar is open-source software released under the <a href="LICENSE">MIT License</a>.</sub>
</p>
