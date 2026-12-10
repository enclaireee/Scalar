# Changelog

All notable changes to **Scalar** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-10

### Added
- **Quick Mode (Spotlight-style Floating Bar)**: Global hotkey (`⌥Space`) summons a native macOS Liquid Glass floating panel with instant evaluation, human-friendly math parsing, auto-balanced brackets, context-aware quick action pills, and inline compact plots.
- **Expanded Workbench**: Seamless morph (`⌘↩`) into a multi-sheet engineering scratchpad with live variable & function assignments, inspector transformations, pinned history, and full interactive graph viewport.
- **Native C++17 CAS & EE Engine (`scalar-engine`)**: Sub-millisecond exact symbolic algebra, polynomial factoring, calculus (`diff`, `integrate`, `limit`, `sum`), linear algebra (`det`, `rref`, `inv`, `eigen`), Laplace / inverse Laplace transforms, complex/phasor arithmetic, parallel impedance (`||`), SI prefix handling, and optional `libgiac` backend acceleration.
- **Native 120fps Plotting & Math Typesetting**: Zero-WebKit CoreGraphics / SwiftUI `Canvas` rendering for LaTeX math formulas, 2D Cartesian curves (with roots & extrema), Bode magnitude/phase plots (with cutoff frequency, gain margin, and phase margin), and s-plane Pole-Zero maps.
- **Lightweight Native Auto-Updater**: Zero-dependency `Foundation` + `URLSession` + `CryptoKit` updater supporting GitHub Releases API and custom `appcast.json` feeds, SemVer comparison, SHA-256 verification, and atomic `.app` swap-and-relaunch with rollback protection.
- **Release & CI Automation**: `scripts/build-release.sh` for Release `.app`, `.zip`, `.dmg`, SHA-256 checksums, and `appcast.json` generation, plus GitHub Actions CI and tagged Release workflows.
