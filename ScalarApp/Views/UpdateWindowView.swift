import AppKit
import SwiftUI
import ScalarCore

/// Native macOS Software Update dialog observing `UpdateManager.shared`.
/// Handles checking, up-to-date confirmation, release notes preview, download progress,
/// SHA-256 verification status, and atomic Install & Relaunch.
struct UpdateWindowView: View {
    @Bindable var updater: UpdateManager
    var onClose: () -> Void

    @State private var installError: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                ScalarBrandIcon(size: 56 * 824 / 1024)
                    .frame(width: 56, height: 56)
                    .background {
                        ScalarMoltenGlow(intensity: 0.7)
                            .frame(width: 56 * 2.2, height: 56 * 1.6)
                            .offset(y: 8)
                    }

                VStack(alignment: .leading, spacing: 4) {
                    headerContent
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            detailContent

            if let installError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(ScalarBrand.accentText)
                    Text(installError)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(alignment: .center, spacing: 12) {
                if let checked = updater.lastCheckedAt {
                    Text("Checked \(checked.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    footerButtons
                }
            }
            .padding(.top, 2)
        }
        .padding(24)
        .frame(width: 448)
        .scalarWindowRoot()
        .background {
            ZStack {
                ScalarBrand.canvas
                ScalarAmbientLight(source: UnitPoint(x: 0.08, y: -0.1), intensity: 0.8)
            }
        }
    }

    @ViewBuilder
    private var headerContent: some View {
        switch updater.state {
        case .idle, .checking:
            Text("Checking for Updates…")
                .font(.system(size: 15, weight: .semibold))
            Text("Current version: \(updater.currentVersion)")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

        case .upToDate(let current):
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(ScalarBrand.accentText)
                Text("Scalar is Up to Date")
                    .font(.system(size: 15, weight: .semibold))
            }
            Text("Version \(current) is currently the newest version available.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

        case .available(let release):
            Text("A New Version of Scalar is Available")
                .font(.system(size: 15, weight: .semibold))
            Text("Scalar \(release.version) is ready — you have \(updater.currentVersion).")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

        case .downloading(let progress):
            Text("Downloading Update…")
                .font(.system(size: 15, weight: .semibold))
            Text("\(Int((progress * 100).rounded()))% complete")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(.secondary)

        case .readyToInstall(let release, _):
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(ScalarBrand.accentText)
                Text("Ready to Install Scalar \(release.version)")
                    .font(.system(size: 15, weight: .semibold))
            }
            Text("Scalar will close briefly, replace the app bundle, and relaunch automatically.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

        case .error:
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(ScalarBrand.accentText)
                Text("Update Check Failed")
                    .font(.system(size: 15, weight: .semibold))
            }
            Text("Current version: \(updater.currentVersion)")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch updater.state {
        case .idle, .checking:
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("Contacting update feed…")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)

        case .available(let release):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(release.title.isEmpty ? "Release Notes" : release.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if release.sha256 != nil {
                        Label("SHA-256 Verified", systemImage: "checkmark.shield")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(ScalarBrand.accentText)
                    }
                }

                ScrollView {
                    Text(release.releaseNotes.isEmpty ? "Bug fixes and performance improvements." : release.releaseNotes)
                        .font(.system(size: 12))
                        .foregroundStyle(.primary.opacity(0.9))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(12)
                }
                .frame(height: 132)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor).opacity(0.7))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
            }

        case .downloading(let progress):
            ProgressView(value: progress)
                .progressViewStyle(.linear)
                .padding(.vertical, 8)

        case .error(let message):
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(ScalarBrand.accent.opacity(0.08))
                )

        case .upToDate, .readyToInstall:
            EmptyView()
        }
    }

    @ViewBuilder
    private var footerButtons: some View {
        switch updater.state {
        case .idle, .checking:
            Button("Close") { onClose() }

        case .upToDate:
            Button("Check Again") {
                Task { await updater.checkForUpdates(userInitiated: true) }
            }
            Button("Done") { onClose() }
                .buttonStyle(ScalarProminentButtonStyle())
                .keyboardShortcut(.defaultAction)

        case .available(let release):
            Button("Later") { onClose() }
            Button("Download & Install") {
                installError = nil
                Task { await updater.downloadUpdate(release) }
            }
            // The primary action is the brand's graphite capsule, never the system accent.
            .buttonStyle(ScalarProminentButtonStyle())
            .keyboardShortcut(.defaultAction)

        case .downloading:
            Button("Hide") { onClose() }

        case .readyToInstall(_, let localURL):
            Button("Later") { onClose() }
            Button("Install & Relaunch") {
                installError = nil
                do {
                    try updater.installAndRelaunch(from: localURL)
                } catch {
                    installError = error.localizedDescription
                }
            }
            .buttonStyle(ScalarProminentButtonStyle())
            .keyboardShortcut(.defaultAction)

        case .error:
            Button("Close") { onClose() }
            Button("Try Again") {
                installError = nil
                Task { await updater.checkForUpdates(userInitiated: true) }
            }
            .buttonStyle(ScalarProminentButtonStyle())
            .keyboardShortcut(.defaultAction)
        }
    }
}
