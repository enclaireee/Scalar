import SwiftUI
import ServiceManagement
import ScalarCore

/// Standard macOS System Settings window (`⌘,`) with 5 native grouped tabs:
/// General, Math & EE, Engine, Appearance, and Updates.
struct SettingsView: View {
    @Bindable var settings: ScalarSettings
    var updater: UpdateManager = .shared
    var onHotKeyChanged: (UInt32, UInt32) -> Void
    var onDockIconChanged: (Bool) -> Void
    var onThemeChanged: (AppTheme) -> Void
    var onRestartEngine: () -> Void
    var engineStatusText: String

    @State private var installError: String? = nil

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }

            mathAndEETab
                .tabItem { Label("Math & EE", systemImage: "function") }

            engineTab
                .tabItem { Label("Engine", systemImage: "cpu") }

            appearanceTab
                .tabItem { Label("Appearance", systemImage: "paintbrush") }

            updatesTab
                .tabItem { Label("Updates", systemImage: "arrow.down.circle") }
        }
        .frame(width: 540, height: 456)
    }

    // MARK: - General Tab

    private var generalTab: some View {
        Form {
            Section("Global Shortcut") {
                LabeledContent("Toggle Scalar") {
                    HotKeyRecorderView(
                        keyCode: $settings.globalHotkeyKeyCode,
                        modifiers: $settings.globalHotkeyModifiers
                    ) { keyCode, mods in
                        onHotKeyChanged(keyCode, mods)
                    }
                }
            }

            Section("Behavior") {
                Toggle("Launch Scalar at Login", isOn: Binding(
                    get: { settings.launchAtLogin },
                    set: { newVal in
                        settings.launchAtLogin = newVal
                        updateLoginItem(enabled: newVal)
                    }
                ))

                Toggle("Show Icon in Dock", isOn: Binding(
                    get: { settings.showDockIcon },
                    set: { newVal in
                        settings.showDockIcon = newVal
                        onDockIconChanged(newVal)
                    }
                ))

                Toggle("Auto-hide Quick Panel on Focus Loss", isOn: $settings.hideOnBlur)
            }

            Section {
                HStack {
                    Spacer()
                    Button("Reset All Settings to Defaults") {
                        settings.resetToDefaults()
                        onHotKeyChanged(settings.globalHotkeyKeyCode, settings.globalHotkeyModifiers)
                        onDockIconChanged(settings.showDockIcon)
                        onThemeChanged(settings.theme)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Math & EE Tab

    private var mathAndEETab: some View {
        Form {
            Section("Units & Complex Notation") {
                Picker("Angle Mode", selection: $settings.angleMode) {
                    ForEach(AngleMode.allCases) { mode in
                        Text(mode == .rad ? "Radians (RAD)" : "Degrees (DEG)").tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Imaginary Unit", selection: $settings.imagUnit) {
                    Text("j  (EE)").tag(ImagUnit.j)
                    Text("i  (Math)").tag(ImagUnit.i)
                }
                .pickerStyle(.segmented)
            }

            Section("Number Formatting") {
                Picker("Display Format", selection: $settings.numberFormat) {
                    ForEach(NumberFormatStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }

                LabeledContent("Significant Digits") {
                    HStack(spacing: 10) {
                        Text("\(settings.decimalPrecision)")
                            .font(.system(.body))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Stepper("", value: $settings.decimalPrecision, in: 2...15)
                            .labelsHidden()
                    }
                }
            }

            Section("Electrical Engineering & Parsing") {
                Toggle("SI Prefixes (4.7k, 100n, 22p, 2.4G)", isOn: $settings.enableSIPrefixes)
                Toggle("Parallel Resistance Operator (R1 || R2)", isOn: $settings.enableParallelOp)
                Toggle("Allow Double-Slash (//) for Parallel", isOn: $settings.allowDoubleSlashParallel)
                    .disabled(!settings.enableParallelOp)
                Toggle("Auto-Numeric Fallback for Transcendental Equations", isOn: $settings.autoNumericFallback)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Engine Tab

    private var engineTab: some View {
        Form {
            Section("CAS Engine") {
                LabeledContent("Status") {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(engineStatusText.lowercased().contains("running") ? Color.green : Color.secondary.opacity(0.6))
                            .frame(width: 7, height: 7)
                        Text(engineStatusText)
                            .foregroundStyle(.secondary)
                    }
                }

                LabeledContent("Timeout") {
                    HStack(spacing: 10) {
                        Slider(value: $settings.evalTimeoutSeconds, in: 1.0...15.0, step: 0.5)
                            .frame(width: 168)
                        Text(String(format: "%.1f s", settings.evalTimeoutSeconds))
                            .font(.system(.body))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 64, alignment: .trailing)
                    }
                }

                Picker("Idle Sleep", selection: $settings.idleSleepMinutes) {
                    Text("1 minute").tag(1)
                    Text("3 minutes").tag(3)
                    Text("5 minutes").tag(5)
                    Text("15 minutes").tag(15)
                    Text("30 minutes").tag(30)
                }
            }

            Section {
                HStack {
                    Spacer()
                    Button("Restart Engine Worker") {
                        onRestartEngine()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Appearance Tab

    private var appearanceTab: some View {
        Form {
            Section("Theme & Liquid Glass") {
                Picker("Appearance", selection: Binding(
                    get: { settings.theme },
                    set: { newVal in
                        settings.theme = newVal
                        onThemeChanged(newVal)
                    }
                )) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.displayName).tag(theme)
                    }
                }
                .pickerStyle(.segmented)

                LabeledContent("Liquid Glass Translucency") {
                    HStack(spacing: 10) {
                        Slider(value: $settings.glassIntensity, in: 0.3...1.0)
                            .frame(width: 168)
                        Text(glassLabel(for: settings.glassIntensity))
                            .font(.system(.body))
                            .foregroundStyle(.secondary)
                            .frame(width: 64, alignment: .trailing)
                    }
                }

                LabeledContent("Math Font Size") {
                    HStack(spacing: 10) {
                        Slider(value: $settings.mathFontSize, in: 13...26, step: 1)
                            .frame(width: 168)
                        Text("\(Int(settings.mathFontSize)) pt")
                            .font(.system(.body))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 64, alignment: .trailing)
                    }
                }
            }

            Section("Live Math Preview") {
                HStack {
                    Spacer()
                    MathFormulaView(
                        latex: "H(s) = \\frac{1}{1 + sRC}, \\quad f_c = \\frac{1}{2\\pi RC}",
                        fontSize: CGFloat(settings.mathFontSize)
                    )
                    .padding(.vertical, 10)
                    Spacer()
                }
            }
        }
        .formStyle(.grouped)
    }

    private func glassLabel(for intensity: Double) -> String {
        if intensity < 0.52 {
            return "Frosted"
        } else if intensity < 0.90 {
            return "Balanced"
        } else {
            return "Airy"
        }
    }

    // MARK: - Updates Tab

    private var updatesTab: some View {
        Form {
            Section("Software Updates") {
                Toggle("Automatically check for updates", isOn: $settings.automaticallyCheckForUpdates)

                LabeledContent("Current Version") {
                    Text(updater.currentVersion)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                LabeledContent("Last Checked") {
                    if let last = updater.lastCheckedAt {
                        Text(last.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Never")
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            Section("Status") {
                updateStatusRow

                if let installError {
                    Text(installError)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.orange)
                }
            }

            Section("Update Feed") {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("GitHub Releases or appcast.json URL", text: $settings.updateFeedURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))

                    HStack(alignment: .center) {
                        Text("Supports GitHub Releases API or custom appcast.json")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                        Spacer()
                        Button("Reset Default") {
                            settings.updateFeedURL = ScalarSettings.defaultUpdateFeedURL
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var updateStatusRow: some View {
        switch updater.state {
        case .idle:
            HStack {
                Text("Ready to check for updates.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Check Now") {
                    installError = nil
                    Task { await updater.checkForUpdates(userInitiated: true) }
                }
            }

        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Checking for updates…")
                    .foregroundStyle(.secondary)
                Spacer()
            }

        case .upToDate(let current):
            HStack {
                Label("Scalar \(current) is up to date", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Spacer()
                Button("Check Now") {
                    installError = nil
                    Task { await updater.checkForUpdates(userInitiated: true) }
                }
            }

        case .available(let release):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Scalar \(release.version) available", systemImage: "arrow.down.circle.fill")
                        .foregroundStyle(Color.accentColor)
                    Spacer()
                    Button("Download & Install") {
                        installError = nil
                        Task { await updater.downloadUpdate(release) }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                if !release.releaseNotes.isEmpty {
                    Text(release.releaseNotes)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }

        case .downloading(let progress):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Downloading update…")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int((progress * 100).rounded()))%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
            }

        case .readyToInstall(let release, let localURL):
            HStack {
                Label("Scalar \(release.version) ready to install", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                Spacer()
                Button("Install & Relaunch") {
                    installError = nil
                    do {
                        try updater.installAndRelaunch(from: localURL)
                    } catch {
                        installError = error.localizedDescription
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

        case .error(let message):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Update check failed", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Retry") {
                        installError = nil
                        Task { await updater.checkForUpdates(userInitiated: true) }
                    }
                    .controlSize(.small)
                }
                Text(message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }

    private func updateLoginItem(enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                // Login item registration requires signed app bundle in some environments
            }
        }
    }
}
