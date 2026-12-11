import AppKit
import SwiftUI
import ScalarCore

/// Restrained, native macOS Settings window (`⌘,`) with tiled sidebar navigation (the selected
/// tab's tile in the app icon's material, its symbol in molten glass), raised grouped controls on
/// the brand canvas, and a
/// searchable built-in Reference tab.
struct SettingsView: View {
    enum SettingsTab: String, CaseIterable, Identifiable {
        case general, mathAndEE, appearance, engine, reference, updates
        var id: String { rawValue }

        var title: String {
            switch self {
            case .general: return "General"
            case .mathAndEE: return "Math & EE"
            case .appearance: return "Appearance"
            case .engine: return "Engine"
            case .reference: return "Reference"
            case .updates: return "Updates"
            }
        }

        var symbolName: String {
            switch self {
            case .general: return "gearshape"
            case .mathAndEE: return "function"
            case .appearance: return "circle.lefthalf.filled"
            case .engine: return "cpu"
            case .reference: return "book.closed"
            case .updates: return "arrow.down.circle"
            }
        }
    }

    @Bindable var vm: ScalarViewModel
    @Bindable var settings: ScalarSettings
    var updater: UpdateManager = .shared
    var onHotKeyChanged: (UInt32, UInt32) -> Void
    var onDockIconChanged: (Bool) -> Void
    var onThemeChanged: (AppTheme) -> Void
    var onRestartEngine: () -> Void
    var onShowWelcomeTour: (() -> Void)? = nil

    @State private var selectedTab: SettingsTab
    @State private var hoveredTab: SettingsTab? = nil

    init(
        vm: ScalarViewModel,
        settings: ScalarSettings,
        updater: UpdateManager = .shared,
        initialTab: SettingsTab = .general,
        onHotKeyChanged: @escaping (UInt32, UInt32) -> Void,
        onDockIconChanged: @escaping (Bool) -> Void,
        onThemeChanged: @escaping (AppTheme) -> Void,
        onRestartEngine: @escaping () -> Void,
        onShowWelcomeTour: (() -> Void)? = nil
    ) {
        self.vm = vm
        self.settings = settings
        self.updater = updater
        self._selectedTab = State(initialValue: initialTab)
        self.onHotKeyChanged = onHotKeyChanged
        self.onDockIconChanged = onDockIconChanged
        self.onThemeChanged = onThemeChanged
        self.onRestartEngine = onRestartEngine
        self.onShowWelcomeTour = onShowWelcomeTour
    }
    @State private var confirmingReset: Bool = false
    @State private var installError: String? = nil
    @State private var referenceQuery: String = ""
    @State private var copiedRefID: String? = nil
    @State private var hoveredRefID: String? = nil
    @FocusState private var feedURLFocused: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var sidebarBackground: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.03 : 0.02)
    }

    private var detailBackground: Color {
        ScalarBrand.canvas.opacity(colorScheme == .dark ? 0.88 : 0.92)
    }

    private var hasPendingUpdate: Bool {
        if case .available = updater.state { return true }
        if case .readyToInstall = updater.state { return true }
        return false
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 180)
            HairlineDivider(axis: .vertical)
            detailCanvas.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 620, minHeight: 440)
        .scalarWindowRoot()
        .ignoresSafeArea(.container, edges: .top)
    }

    // MARK: - Sidebar (180pt)

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(height: 52)
                .background(WindowDragArea())

            VStack(spacing: 2) {
                ForEach(SettingsTab.allCases) { tab in
                    sidebarItem(tab)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                ScalarBrandIcon(size: 18)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Scalar")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("Version \(updater.currentVersion)")
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
            .accessibilityElement(children: .combine)
        }
        .background(sidebarBackground)
    }

    private func sidebarItem(_ tab: SettingsTab) -> some View {
        let isSelected = selectedTab == tab
        let isHovered = hoveredTab == tab

        return Button {
            withAnimation(.easeOut(duration: 0.14)) { selectedTab = tab }
        } label: {
            HStack(spacing: 9) {
                ScalarIconTile(systemName: tab.symbolName, size: 20, isProminent: isSelected)

                Text(tab.title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.78))

                Spacer(minLength: 0)

                if tab == .updates && hasPendingUpdate {
                    Circle().fill(ScalarBrand.accent).frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                // Selected: a wash of the molten tile's light across the row.
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(
                    isSelected
                        ? ScalarBrand.accentWash
                        : (isHovered ? Color.primary.opacity(0.04) : .clear)
                )
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredTab = hovering ? tab : (hoveredTab == tab ? nil : hoveredTab)
        }
    }

    // MARK: - Detail Canvas

    private var detailCanvas: some View {
        VStack(spacing: 0) {
            HStack {
                Text(selectedTab.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .frame(height: 52)
            .background(WindowDragArea())

            HairlineDivider()

            ScrollView(.vertical, showsIndicators: true) {
                Group {
                    switch selectedTab {
                    case .general: generalTab
                    case .mathAndEE: mathAndEETab
                    case .appearance: appearanceTab
                    case .engine: engineTab
                    case .reference: referenceTab
                    case .updates: updatesTab
                    }
                }
                .id(selectedTab)
                .transition(.opacity)
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 24)
            }
            .animation(.easeOut(duration: 0.14), value: selectedTab)
        }
        .background {
            ZStack {
                detailBackground
                ScalarAmbientLight(intensity: 0.8)
            }
        }
    }

    // MARK: - General

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(title: "Shortcut") {
                SettingsRow(title: "Toggle Quick Bar") {
                    HotKeyRecorderView(
                        keyCode: $settings.globalHotkeyKeyCode,
                        modifiers: $settings.globalHotkeyModifiers
                    ) { keyCode, mods in onHotKeyChanged(keyCode, mods) }
                }
            }

            SettingsGroup(title: "Behavior") {
                SettingsToggleRow(
                    title: "Launch at Login",
                    isOn: Binding(
                        get: { settings.launchAtLogin },
                        set: { settings.launchAtLogin = $0; updateLoginItem(enabled: $0) }
                    )
                )

                HairlineDivider(inset: 14)

                SettingsToggleRow(
                    title: "Always Show in Dock",
                    caption: "Shown automatically while Workbench is open",
                    isOn: Binding(
                        get: { settings.showDockIcon },
                        set: { settings.showDockIcon = $0; onDockIconChanged($0) }
                    )
                )

                HairlineDivider(inset: 14)

                SettingsToggleRow(
                    title: "Hide Quick Bar on Focus Loss",
                    isOn: $settings.hideOnBlur
                )
            }

            HStack(spacing: 8) {
                if let onShowWelcomeTour {
                    Button("Welcome Tour…") { onShowWelcomeTour() }.controlSize(.small)
                }
                Spacer(minLength: 0)
                if confirmingReset {
                    Button("Cancel") { confirmingReset = false }.controlSize(.small)
                    Button("Reset", role: .destructive) {
                        settings.resetToDefaults()
                        onHotKeyChanged(settings.globalHotkeyKeyCode, settings.globalHotkeyModifiers)
                        onDockIconChanged(settings.showDockIcon)
                        onThemeChanged(settings.theme)
                        confirmingReset = false
                    }
                    .controlSize(.small)
                } else {
                    Button("Reset Defaults…") { confirmingReset = true }.controlSize(.small)
                }
            }
        }
    }

    // MARK: - Math & EE

    private var mathAndEETab: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(title: "Units & Complex") {
                SettingsRow(title: "Angle Mode") {
                    Picker("", selection: $settings.angleMode) {
                        Text("RAD").tag(AngleMode.rad)
                        Text("DEG").tag(AngleMode.deg)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 140)
                }

                HairlineDivider(inset: 14)

                SettingsRow(title: "Imaginary Unit") {
                    Picker("", selection: $settings.imagUnit) {
                        Text("j (EE)").tag(ImagUnit.j)
                        Text("i (Math)").tag(ImagUnit.i)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 140)
                }
            }

            SettingsGroup(title: "Formatting") {
                SettingsRow(title: "Number Format") {
                    Picker("", selection: $settings.numberFormat) {
                        ForEach(NumberFormatStyle.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 160)
                }

                HairlineDivider(inset: 14)

                SettingsRow(
                    title: "Significant Digits",
                    caption: "Example: \(ScalarNumberFormatter.format(4700, style: settings.numberFormat, precision: settings.decimalPrecision))"
                ) {
                    HStack(spacing: 8) {
                        Text("\(settings.decimalPrecision)")
                            .font(.system(size: 12.5, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Stepper("", value: $settings.decimalPrecision, in: 2...15)
                            .labelsHidden()
                    }
                }
            }

            SettingsGroup(title: "Parsing") {
                SettingsToggleRow(title: "SI Prefixes (4.7k, 100n, 22p, 2.4G)", isOn: $settings.enableSIPrefixes)
                HairlineDivider(inset: 14)
                SettingsToggleRow(title: "Parallel Operator (||)", isOn: $settings.enableParallelOp)
                HairlineDivider(inset: 14)
                SettingsToggleRow(
                    title: "Double-Slash Parallel (//)",
                    isOn: $settings.allowDoubleSlashParallel,
                    disabled: !settings.enableParallelOp
                )
                HairlineDivider(inset: 14)
                SettingsToggleRow(title: "Auto-Numeric Fallback", isOn: $settings.autoNumericFallback)
            }
        }
    }

    // MARK: - Appearance

    private var appearanceTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(title: "Interface") {
                SettingsRow(title: "Theme") {
                    Picker("", selection: Binding(
                        get: { settings.theme },
                        set: { settings.theme = $0; onThemeChanged($0) }
                    )) {
                        ForEach(AppTheme.allCases) { theme in
                            Text(theme.displayName).tag(theme)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                }

                HairlineDivider(inset: 14)

                SettingsRow(title: "Glass Translucency") {
                    HStack(spacing: 10) {
                        Slider(value: $settings.glassIntensity, in: 0.3...1.0).frame(width: 140)
                        Text(glassLabel(for: settings.glassIntensity))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .trailing)
                    }
                }

                HairlineDivider(inset: 14)

                SettingsRow(title: "Math Font Size") {
                    HStack(spacing: 10) {
                        Slider(value: $settings.mathFontSize, in: 13...26, step: 1).frame(width: 140)
                        Text("\(Int(settings.mathFontSize)) pt")
                            .font(.system(size: 12, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .trailing)
                    }
                }

                HairlineDivider(inset: 14)

                HStack {
                    Spacer(minLength: 0)
                    MathFormulaView(
                        latex: "H(s) = \\frac{1}{1 + sRC}, \\quad f_c = \\frac{1}{2\\pi RC}",
                        fontSize: CGFloat(settings.mathFontSize)
                    )
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
            }
        }
    }

    private func glassLabel(for intensity: Double) -> String {
        intensity < 0.52 ? "Frosted" : (intensity < 0.90 ? "Balanced" : "Airy")
    }

    // MARK: - Engine

    private var engineTab: some View {
        let isRunning = vm.engineStatusText.lowercased().contains("running")

        return VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(title: "CAS Worker") {
                SettingsRow(title: "Status") {
                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(isRunning ? ScalarBrand.accent : Color.secondary.opacity(0.5))
                                .frame(width: 7, height: 7)
                            Text(vm.engineStatusText)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                        Button("Restart") { onRestartEngine() }.controlSize(.small)
                    }
                }

                HairlineDivider(inset: 14)

                SettingsRow(title: "Evaluation Timeout") {
                    HStack(spacing: 10) {
                        Slider(value: $settings.evalTimeoutSeconds, in: 1.0...15.0, step: 0.5).frame(width: 140)
                        Text(String(format: "%.1f s", settings.evalTimeoutSeconds))
                            .font(.system(size: 12, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }

                HairlineDivider(inset: 14)

                SettingsRow(title: "Idle Sleep") {
                    Picker("", selection: $settings.idleSleepMinutes) {
                        Text("1 minute").tag(1)
                        Text("3 minutes").tag(3)
                        Text("5 minutes").tag(5)
                        Text("15 minutes").tag(15)
                        Text("30 minutes").tag(30)
                    }
                    .labelsHidden()
                    .frame(width: 126)
                }
            }
        }
    }

    // MARK: - Reference (Searchable Syntax & Shortcuts)

    private var filteredReferenceSections: [ReferenceSection] {
        let query = referenceQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return Self.referenceSections }
        return Self.referenceSections.compactMap { section in
            if section.title.lowercased().contains(query) { return section }
            let matched = section.items.filter {
                $0.syntax.lowercased().contains(query) || $0.description.lowercased().contains(query)
            }
            return matched.isEmpty ? nil : ReferenceSection(title: section.title, items: matched)
        }
    }

    private var referenceTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField("Filter syntax, functions, or shortcuts…", text: $referenceQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !referenceQuery.isEmpty {
                    Button { referenceQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .scalarWell(cornerRadius: 8)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08), lineWidth: 0.5)
            )

            let sections = filteredReferenceSections
            if sections.isEmpty {
                Text("No matching entries for “\(referenceQuery)”")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
            } else {
                ForEach(sections) { section in
                    SettingsGroup(title: section.title) {
                        ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                            if index > 0 { HairlineDivider(inset: 14) }
                            referenceRow(item)
                        }
                    }
                }
            }
        }
    }

    private func referenceRow(_ item: ReferenceItem) -> some View {
        let isCopied = copiedRefID == item.id
        let isHovered = hoveredRefID == item.id

        return Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.copyText, forType: .string)
            copiedRefID = item.id
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1100))
                if copiedRefID == item.id { copiedRefID = nil }
            }
        } label: {
            HStack(spacing: 12) {
                Text(item.syntax)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(item.description)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10.5, weight: isCopied ? .semibold : .regular))
                    .foregroundStyle(isCopied ? ScalarBrand.accentText : Color.secondary.opacity(0.65))
                    .frame(width: 14)
                    .opacity(isCopied || isHovered ? 1.0 : 0.0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isHovered ? Color.primary.opacity(0.035) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Click to copy")
        .onHover { hovering in
            hoveredRefID = hovering ? item.id : (hoveredRefID == item.id ? nil : hoveredRefID)
        }
    }

    // MARK: - Updates

    private var updatesTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(title: "Software Updates") {
                SettingsRow(title: "Version") {
                    Text("v\(updater.currentVersion)")
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                HairlineDivider(inset: 14)

                SettingsRow(title: "Last Checked") {
                    Text(updater.lastCheckedAt?.formatted(date: .abbreviated, time: .shortened) ?? "Never")
                        .font(.system(size: 12.5))
                        .foregroundStyle(updater.lastCheckedAt == nil ? .tertiary : .secondary)
                }

                HairlineDivider(inset: 14)

                SettingsToggleRow(title: "Check Automatically", isOn: $settings.automaticallyCheckForUpdates)

                HairlineDivider(inset: 14)

                updateStatusRow
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                if let installError {
                    HairlineDivider(inset: 14)
                    Text(installError)
                        .font(.system(size: 11.5))
                        .foregroundStyle(ScalarBrand.accentText)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
            }

            SettingsGroup(title: "Feed") {
                HStack(spacing: 8) {
                    TextField("GitHub Releases or appcast.json URL", text: $settings.updateFeedURL)
                        .font(.system(size: 11.5, design: .monospaced))
                        .focused($feedURLFocused)
                        .scalarInputField(isFocused: feedURLFocused)
                    Button("Reset") { settings.updateFeedURL = ScalarSettings.defaultUpdateFeedURL }
                        .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }

    @ViewBuilder
    private var updateStatusRow: some View {
        switch updater.state {
        case .idle:
            HStack {
                Text("Ready to check").font(.system(size: 12.5)).foregroundStyle(.secondary)
                Spacer()
                Button("Check Now") {
                    installError = nil
                    Task { await updater.checkForUpdates(userInitiated: true) }
                }
                .controlSize(.small)
            }
        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Checking…").font(.system(size: 12.5)).foregroundStyle(.secondary)
                Spacer()
            }
        case .upToDate(let current):
            HStack {
                Text("Scalar \(current) is up to date").font(.system(size: 12.5)).foregroundStyle(.secondary)
                Spacer()
                Button("Check Now") {
                    installError = nil
                    Task { await updater.checkForUpdates(userInitiated: true) }
                }
                .controlSize(.small)
            }
        case .available(let release):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Scalar \(release.version) available").font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Button("Download & Install") {
                        installError = nil
                        Task { await updater.downloadUpdate(release) }
                    }
                    .buttonStyle(ScalarProminentButtonStyle(size: .small))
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
                    Text("Downloading…").font(.system(size: 12.5)).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: progress).progressViewStyle(.linear)
            }
        case .readyToInstall(let release, let localURL):
            HStack {
                Text("Scalar \(release.version) ready to install").font(.system(size: 12.5, weight: .medium))
                Spacer()
                Button("Install & Relaunch") {
                    installError = nil
                    do { try updater.installAndRelaunch(from: localURL) } catch {
                        installError = error.localizedDescription
                    }
                }
                .buttonStyle(ScalarProminentButtonStyle(size: .small))
            }
        case .error(let message):
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Update check failed").font(.system(size: 12.5)).foregroundStyle(ScalarBrand.accentText)
                    Spacer()
                    Button("Retry") {
                        installError = nil
                        Task { await updater.checkForUpdates(userInitiated: true) }
                    }
                    .controlSize(.small)
                }
                Text(message).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }

    private func updateLoginItem(enabled: Bool) {
        LoginItemService.setEnabled(enabled)
    }

    // MARK: - Reference Data

    private static let referenceSections: [ReferenceSection] = [
        ReferenceSection(title: "Logarithms & Math", items: [
            ReferenceItem("ln(x) / ln30", "Natural log (base e)", copy: "ln(x)"),
            ReferenceItem("log(x) / log10(x)", "Common log (base 10)", copy: "log(x)"),
            ReferenceItem("log2(x)", "Binary log (base 2)"),
            ReferenceItem("log_b(x) / log(x, b)", "Arbitrary base log", copy: "log_2(8)"),
            ReferenceItem("exp(x)", "Exponential e^x"),
            ReferenceItem("sqrt(x)", "Square root"),
            ReferenceItem("sin(x), cos(x), tan(x)", "Trig (uses RAD / DEG)", copy: "sin(x)"),
            ReferenceItem("pi, e", "Constants π and e", copy: "pi")
        ]),
        ReferenceSection(title: "Calculus & Algebra", items: [
            ReferenceItem("d/dx x^3", "First derivative"),
            ReferenceItem("d2/dx2 sin(x)", "Second derivative"),
            ReferenceItem("int x^2 dx", "Indefinite integral"),
            ReferenceItem("int_0^pi sin(x) dx", "Definite integral"),
            ReferenceItem("lim x->0 sin(x)/x", "Limit"),
            ReferenceItem("sum_i=1^10 i^2", "Summation"),
            ReferenceItem("solve(x^2-4=0, x)", "Solve equation"),
            ReferenceItem("factor(x^2 - 1)", "Factor polynomial"),
            ReferenceItem("expand((x+1)^3)", "Expand expression"),
            ReferenceItem("partfrac(1/(s*(s+1)))", "Partial fractions")
        ]),
        ReferenceSection(title: "EE & Control Systems", items: [
            ReferenceItem("4.7k, 100n, 22p, 2.4G", "SI prefixes", copy: "4.7k"),
            ReferenceItem("10k || 10k", "Parallel impedance"),
            ReferenceItem("3+4j", "Complex rectangular"),
            ReferenceItem("10@45deg", "Phasor magnitude @ angle"),
            ReferenceItem("3+4j to polar", "Convert to polar"),
            ReferenceItem("100 to dB", "Convert to decibels"),
            ReferenceItem("L{e^(-a*t)}", "Laplace transform"),
            ReferenceItem("L^-1{1/(s+a)}", "Inverse Laplace"),
            ReferenceItem("H(s) = 1/(1+s*R*C)", "Bode, Pole-Zero & Stability")
        ]),
        ReferenceSection(title: "Matrices & Bases", items: [
            ReferenceItem("[[1,2],[3,4]]", "Matrix literal"),
            ReferenceItem("det(A)", "Determinant"),
            ReferenceItem("inv(A)", "Matrix inverse"),
            ReferenceItem("rref(A)", "Reduced row echelon"),
            ReferenceItem("eigen(A)", "Eigenvalues"),
            ReferenceItem("transpose(A)", "Transpose"),
            ReferenceItem("trace(A)", "Trace"),
            ReferenceItem("0xFF", "Hexadecimal literal"),
            ReferenceItem("0b1010", "Binary literal"),
            ReferenceItem("255 to hex", "Base conversion")
        ]),
        ReferenceSection(title: "Workbench & Shortcuts", items: [
            ReferenceItem("R = 4.7k", "Assign variable"),
            ReferenceItem("f(x) = sin(x)/x", "Define function"),
            ReferenceItem("# Heading / // note", "Section heading or comment", copy: "# Heading"),
            ReferenceItem("⌥Space", "Toggle Quick Bar"),
            ReferenceItem("⌘↩", "Open in Workbench"),
            ReferenceItem("⌘N", "New Workbench window"),
            ReferenceItem("⌘T", "New sheet tab"),
            ReferenceItem("⌘E", "Export / Actions menu"),
            ReferenceItem("⌘⌫", "Delete scratchpad line"),
            ReferenceItem("⌥↑ / ⌥↓", "Reorder scratchpad line"),
            ReferenceItem("⌘,", "Open Settings")
        ])
    ]
}

// MARK: - Quiet Settings Primitives

private struct ReferenceSection: Identifiable {
    let title: String
    let items: [ReferenceItem]
    var id: String { title }
}

private struct ReferenceItem: Identifiable {
    let syntax: String
    let description: String
    let copyText: String
    var id: String { "\(syntax):\(description)" }

    init(_ syntax: String, _ description: String, copy: String? = nil) {
        self.syntax = syntax
        self.description = description
        self.copyText = copy ?? syntax
    }
}

private struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 2)

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .scalarRaised(cornerRadius: 10, elevation: .low)
        }
    }
}

private struct SettingsRow<Control: View>: View {
    let title: String
    var caption: String? = nil
    @ViewBuilder var control: () -> Control

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13)).foregroundStyle(.primary)
                if let caption {
                    Text(caption).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(minHeight: 38)
    }
}

private struct SettingsToggleRow: View {
    let title: String
    var caption: String? = nil
    @Binding var isOn: Bool
    var disabled: Bool = false

    var body: some View {
        SettingsRow(title: title, caption: caption) {
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(disabled)
        }
        .opacity(disabled ? 0.5 : 1.0)
    }
}
