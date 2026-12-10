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

    private var appIconImage: NSImage {
        NSApp.applicationIconImage ?? NSImage(systemSymbolName: "function", accessibilityDescription: "Scalar") ?? NSImage()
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
                Image(nsImage: appIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 84, height: 84)
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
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
                            .fill(engineStatusText.lowercased().contains("running") ? Color.green : Color.secondary.opacity(0.6))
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
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.primary.opacity(0.065))
                            )
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )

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
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
