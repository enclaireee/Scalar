# Changelog

All notable changes to **Scalar** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- **First-Run Welcome Tour**: A dedicated, always-dark onboarding window on first launch with an animated aurora backdrop, a stroke-drawn ƒ mark, and depth-of-field transitions between six steps:
  - **Welcome** — brand hero with floating math glyphs.
  - **Shortcut** — tactile 3D keycaps that react to held modifiers and celebrate the real global hotkey; record a different shortcut inline, with a warning when another app already owns the combination.
  - **Quick Bar** — a live demo powered by the real CAS engine, with a typewriter tour of solve, parallel, derivative, integral, phasor and matrix examples plus engine timing.
  - **Preferences** — Electrical Engineering / Mathematics / Science presets (imaginary unit and number format), angle mode, and appearance.
  - **Workbench** — feature overview with a self-drawing Bode plot of an RC filter.
  - **All Set** — menu-bar locator, Launch at Login and Dock toggles, and a shortcut cheat sheet; finishing opens the Quick Bar.
- Replay the tour anytime via **Welcome Tour…** in the menu bar menu, the app menu, or **Settings → General**. Developers can force it with the `-ScalarShowOnboarding YES` launch argument.

## [1.0.0] - 2026-12-10

### Added
- **Quick Mode (Spotlight-style Floating Bar)**: Global hotkey (`⌥Space`) summons a native macOS Liquid Glass floating panel with instant evaluation, human-friendly math parsing, auto-balanced brackets, context-aware quick action pills, and inline compact plots.
- **Expanded Workbench**: Seamless morph (`⌘↩`) into a multi-sheet engineering scratchpad with live variable & function assignments, inspector transformations, pinned history, and full interactive graph viewport.
- **Native C++17 CAS & EE Engine (`scalar-engine`)**: Sub-millisecond exact symbolic algebra, polynomial factoring, calculus (`diff`, `integrate`, `limit`, `sum`), linear algebra (`det`, `rref`, `inv`, `eigen`), Laplace / inverse Laplace transforms, complex/phasor arithmetic, parallel impedance (`||`), SI prefix handling, and optional `libgiac` backend acceleration.
- **Native 120fps Plotting & Math Typesetting**: Zero-WebKit CoreGraphics / SwiftUI `Canvas` rendering for LaTeX math formulas, 2D Cartesian curves (with roots & extrema), Bode magnitude/phase plots (with cutoff frequency, gain margin, and phase margin), and s-plane Pole-Zero maps.
- **Lightweight Native Auto-Updater**: Zero-dependency `Foundation` + `URLSession` + `CryptoKit` updater supporting GitHub Releases API and custom `appcast.json` feeds, SemVer comparison, SHA-256 verification, and atomic `.app` swap-and-relaunch with rollback protection.
- **Release & CI Automation**: `scripts/build-release.sh` for Release `.app`, `.zip`, `.dmg`, SHA-256 checksums, and `appcast.json` generation, plus GitHub Actions CI and tagged Release workflows.
