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
        ("⌥ Space", "Toggle Quick Mode globally"),
        ("⌘ ↩", "Expand / Collapse Workbench"),
        ("⌘ C / ⇧⌘C", "Copy Plain Result / LaTeX"),
        ("⌘ T", "New Scratchpad Sheet"),
        ("⌘ ,", "Open Settings")
    ]

    var body: some View {
        VStack(spacing: 18) {
            // Hero Icon + Title
            VStack(spacing: 0) {
                // The website's rendered icon (porcelain by day, graphite by night) on its own light.
                // 84pt including the icon's transparent margin, as the app icon was drawn before.
                ScalarBrandIcon(size: 84 * 824 / 1024)
                    .frame(width: 84, height: 84)
                    .background {
                        ScalarMoltenGlow(intensity: 0.8)
                            .frame(width: 84 * 2.4, height: 84 * 1.6)
                            .offset(y: 12)
                    }
                    .padding(.bottom, 12)

                Text("Scalar")
                    .font(.system(size: 22, weight: .bold))
                    .padding(.bottom, 3)

                Text("Symbolic math and engineering, one keystroke away.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 8)

                HStack(spacing: 8) {
                    Text("Version \(appVersion) (\(buildNumber))")
                        .font(.system(size: 11.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

                    Text("·")
                        .foregroundStyle(.tertiary)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(engineStatusText.lowercased().contains("running") ? ScalarBrand.accent : Color.secondary.opacity(0.6))
                            .frame(width: 6.5, height: 6.5)
                        Text("CAS: \(engineStatusText)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // Compact Keyboard Shortcuts Card
            VStack(alignment: .leading, spacing: 8) {
                Text("KEYBOARD SHORTCUTS")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.tertiary)
                    .padding(.bottom, 2)

                ForEach(shortcuts, id: \.keys) { item in
                    HStack(alignment: .center, spacing: 12) {
                        Text(item.label)
                            .font(.system(size: 12))
                            .foregroundStyle(.primary.opacity(0.88))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(item.keys)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .scalarWell(cornerRadius: 5)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .scalarRaised(cornerRadius: 12, elevation: .low)

            // Actions + MIT License Footer
            VStack(spacing: 12) {
                Button("Check for Updates…") {
                    onCheckForUpdates()
                }
                .controlSize(.regular)

                Text("Copyright © 2026 Scalar · Licensed under the MIT License")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(24)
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
