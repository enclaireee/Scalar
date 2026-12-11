import AppKit
import SwiftUI
import ScalarCore

/// Native macOS About Scalar window displaying the custom App Icon, version/build,
/// keyboard shortcuts overview, live CAS engine status, quick update check, and MIT license.
struct AboutScalarView: View {
    var engineStatusText: String
    var onCheckForUpdates: () -> Void

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    private let shortcuts: [(keys: String, label: String)] = [
        ("⌥ Space", "Show or hide the Quick Bar"),
        ("⌘ ↩", "Open in Workbench"),
        ("⌘ C", "Copy result"),
        ("⇧ ⌘ C", "Copy as LaTeX"),
        ("⌘ T", "New sheet"),
        ("⌘ ,", "Settings")
    ]

    private var engineIsRunning: Bool {
        engineStatusText.lowercased().contains("running")
    }

    var body: some View {
        VStack(spacing: ScalarSpace.xxl) {
            // The website's rendered icon (porcelain by day, graphite by night) on its own light.
            VStack(spacing: 0) {
                ScalarBrandIcon(size: 84 * 824 / 1024)
                    .frame(width: 84, height: 84)
                    .background {
                        ScalarMoltenGlow(intensity: 0.8)
                            .frame(width: 84 * 2.4, height: 84 * 1.6)
                            .offset(y: 12)
                    }
                    .padding(.bottom, ScalarSpace.m)

                Text("Scalar")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(ScalarBrand.ink)
                    .padding(.bottom, ScalarSpace.xs)

                Text("Symbolic math and engineering, one keystroke away.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(ScalarBrand.inkSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, ScalarSpace.m)

                HStack(spacing: ScalarSpace.s) {
                    Text("Version \(appVersion) (\(buildNumber))")
                        .monospacedDigit()

                    Text("·")
                        .foregroundStyle(ScalarBrand.inkTertiary)

                    HStack(spacing: 5) {
                        ScalarStatusDot(color: engineIsRunning ? ScalarBrand.accent : ScalarBrand.inkTertiary, size: 6)
                        Text("Engine: \(engineStatusText)")
                    }
                }
                .font(ScalarFont.caption)
                .foregroundStyle(ScalarBrand.inkSecondary)
                .accessibilityElement(children: .combine)
            }

            ScalarSection("Keyboard Shortcuts") {
                ForEach(Array(shortcuts.enumerated()), id: \.element.keys) { index, item in
                    if index > 0 { ScalarRowDivider() }
                    HStack(alignment: .center, spacing: ScalarSpace.m) {
                        Text(item.label)
                            .font(.system(size: 12.5))
                            .foregroundStyle(ScalarBrand.ink)
                            .lineLimit(1)
                        Spacer(minLength: ScalarSpace.s)
                        Text(item.keys)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(ScalarBrand.inkSecondary)
                            .padding(.horizontal, ScalarSpace.s)
                            .frame(height: 22)
                            .scalarWell(cornerRadius: ScalarRadius.control)
                    }
                    .padding(.horizontal, ScalarMetrics.rowInset)
                    .frame(minHeight: 36)
                    .accessibilityElement(children: .combine)
                }
            }

            VStack(spacing: ScalarSpace.m) {
                Button("Check for Updates…") {
                    onCheckForUpdates()
                }
                .buttonStyle(ScalarButtonStyle(size: .regular))

                Text("Copyright © 2026 Scalar · MIT License")
                    .font(ScalarFont.meta)
                    .foregroundStyle(ScalarBrand.inkTertiary)
            }
        }
        .padding(.horizontal, ScalarSpace.xxl)
        .padding(.top, ScalarSpace.xxl)
        .padding(.bottom, ScalarSpace.xl)
        .frame(width: 400)
        .scalarWindowRoot()
        .background {
            ZStack {
                ScalarBrand.canvas
                ScalarAmbientLight(source: UnitPoint(x: 0.5, y: -0.1))
            }
        }
    }
}
