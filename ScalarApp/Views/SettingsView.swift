import AppKit
import SwiftUI
import ScalarCore

/// Scalar's Settings window (`⌘,`), laid out like System Settings: a searchable sidebar on a
/// floating pane of Liquid Glass (a vibrant sidebar before macOS 26), and grouped sections of
/// explained settings on the brand canvas. Searching filters the sidebar and lights up every
/// matching row.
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

        /// Words a search should find this page by, beyond the labels on it.
        var searchTerms: [String] {
            switch self {
            case .general:
                return ["shortcut", "hotkey", "keyboard", "quick bar", "hide", "click away", "focus",
                        "login", "startup", "launch", "dock", "menu bar", "welcome", "tour", "reset", "defaults"]
            case .mathAndEE:
                return ["angle", "radians", "degrees", "rad", "deg", "trig", "imaginary", "complex", "phasor",
                        "number format", "engineering", "scientific", "standard", "significant", "digits",
                        "precision", "si prefix", "prefixes", "parallel", "||", "//", "numeric", "decimal", "fallback"]
            case .appearance:
                return ["theme", "dark", "light", "system", "appearance", "glass", "translucency", "frosted",
                        "font", "formula", "size", "math"]
            case .engine:
                return ["engine", "cas", "status", "restart", "timeout", "time limit", "idle", "sleep", "worker"]
            case .reference:
                return ["reference", "syntax", "functions", "shortcuts", "help", "cheat sheet"]
            case .updates:
                return ["update", "version", "download", "install", "automatic", "feed", "appcast", "release"]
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
    @State private var searchQuery: String = ""
    @FocusState private var searchFocused: Bool

    @State private var confirmingReset: Bool = false
    @State private var installError: String? = nil
    @State private var referenceQuery: String = ""
    @State private var copiedRefID: String? = nil
    @State private var hoveredRefID: String? = nil
    @FocusState private var feedURLFocused: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let sidebarWidth: CGFloat = 220
    /// The floating sidebar's inset from the window edge (macOS 26).
    private static let paneInset: CGFloat = 8
    private static let contentMaxWidth: CGFloat = 600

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

    private var hasPendingUpdate: Bool {
        if case .available = updater.state { return true }
        if case .readyToInstall = updater.state { return true }
        return false
    }

    private var tabAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : .timingCurve(0.16, 1, 0.3, 1, duration: 0.24)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            detail
        }
        .frame(minWidth: 700, minHeight: 480)
        .background {
            ZStack {
                ScalarBrand.canvas
                ScalarAmbientLight(intensity: 0.8)
            }
            .ignoresSafeArea()
        }
        .scalarWindowRoot()
        .ignoresSafeArea(.container, edges: .top)
        .background(hiddenShortcuts)
        .onChange(of: searchQuery) { _, _ in
            let matches = matchingTabs
            if let first = matches.first, !matches.contains(selectedTab) {
                withAnimation(tabAnimation) { selectedTab = first }
            }
        }
    }

    // MARK: - Search

    private var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var matchingTabs: [SettingsTab] {
        let query = trimmedQuery
        guard !query.isEmpty else { return SettingsTab.allCases }
        return SettingsTab.allCases.filter { tab in
            if tab.title.lowercased().contains(query) { return true }
            if tab.searchTerms.contains(where: { $0.contains(query) }) { return true }
            if tab == .reference {
                return Self.referenceSections.contains { section in
                    section.items.contains {
                        $0.syntax.lowercased().contains(query) || $0.description.lowercased().contains(query)
                    }
                }
            }
            return false
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Room for the traffic lights, which sit on the pane as they do in System Settings.
            Color.clear
                .frame(height: ScalarMetrics.toolbarHeight - Self.paneInset)
                .background(WindowDragArea())

            ScalarSearchField(text: $searchQuery, prompt: "Search", focus: $searchFocused)
                .padding(.horizontal, ScalarSpace.m)
                .padding(.bottom, ScalarSpace.m)

            let tabs = matchingTabs
            if tabs.isEmpty {
                Text("No Results")
                    .font(ScalarFont.caption)
                    .foregroundStyle(ScalarBrand.inkTertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, ScalarSpace.l)
            } else {
                VStack(spacing: ScalarSpace.xxs) {
                    ForEach(tabs) { tab in
                        sidebarItem(tab)
                    }
                }
                .padding(.horizontal, ScalarSpace.s)
            }

            Spacer(minLength: 0)

            HStack(spacing: ScalarSpace.s) {
                ScalarBrandIcon(size: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Scalar")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ScalarBrand.ink)
                    Text("Version \(updater.currentVersion)")
                        .font(ScalarFont.meta)
                        .monospacedDigit()
                        .foregroundStyle(ScalarBrand.inkTertiary)
                }
            }
            .padding(.horizontal, ScalarSpace.l)
            .padding(.bottom, ScalarSpace.l)
            .accessibilityElement(children: .combine)
        }
        .frame(width: Self.sidebarWidth)
        .frame(maxHeight: .infinity)
        .modifier(SettingsSidebarSurface(inset: Self.paneInset))
    }

    private func sidebarItem(_ tab: SettingsTab) -> some View {
        let isSelected = selectedTab == tab
        let isHovered = hoveredTab == tab
        let shape = RoundedRectangle(cornerRadius: ScalarRadius.row, style: .continuous)

        return Button {
            withAnimation(tabAnimation) { selectedTab = tab }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: tab.symbolName)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(isSelected ? ScalarBrand.accentText : ScalarBrand.inkSecondary)
                    .frame(width: 20)

                Text(tab.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? ScalarBrand.accentText : ScalarBrand.ink)

                Spacer(minLength: 0)

                if tab == .updates && hasPendingUpdate {
                    ScalarStatusDot(color: ScalarBrand.accent, size: 6)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background {
                ZStack {
                    shape.fill(Color.primary.opacity(isHovered && !isSelected ? 0.05 : 0))
                    ScalarAccentWash(shape: shape)
                        .opacity(isSelected ? 1 : 0)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityValue(tab == .updates && hasPendingUpdate ? "Update available" : "")
        .onHover { hovering in
            hoveredTab = hovering ? tab : (hoveredTab == tab ? nil : hoveredTab)
        }
    }

    // MARK: - Detail

    private var detail: some View {
        VStack(spacing: 0) {
            // Toolbar band: the page title, level with the traffic lights.
            HStack {
                Text(selectedTab.title)
                    .font(ScalarFont.windowTitle)
                    .foregroundStyle(ScalarBrand.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: Self.contentMaxWidth)
            .padding(.horizontal, ScalarSpace.xxl + ScalarSpace.xs)
            .frame(maxWidth: .infinity)
            .frame(height: ScalarMetrics.toolbarHeight)
            .background(WindowDragArea())

            ScrollView(.vertical) {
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
                .frame(maxWidth: Self.contentMaxWidth, alignment: .leading)
                .padding(.horizontal, ScalarSpace.xxl)
                .padding(.top, ScalarSpace.xs)
                .padding(.bottom, ScalarSpace.xxxl)
                .frame(maxWidth: .infinity)
            }
            .environment(\.scalarSearchHighlight, searchQuery)
            // Content fades out under the title band instead of meeting a hard edge.
            .mask(
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: ScalarSpace.m)
                    Color.black
                }
            )
            .animation(tabAnimation, value: selectedTab)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - General

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: ScalarSpace.xxl) {
            ScalarSection("Quick Bar") {
                ScalarRow("Keyboard shortcut", caption: "Shows or hides the Quick Bar from any app.") {
                    HotKeyRecorderView(
                        keyCode: $settings.globalHotkeyKeyCode,
                        modifiers: $settings.globalHotkeyModifiers
                    ) { keyCode, mods in onHotKeyChanged(keyCode, mods) }
                }

                ScalarRowDivider()

                ScalarToggleRow(
                    title: "Hide when you click away",
                    caption: "Closes the Quick Bar when another window becomes active.",
                    isOn: $settings.hideOnBlur
                )
            }

            ScalarSection("Startup") {
                ScalarToggleRow(
                    title: "Open at login",
                    caption: "Starts Scalar in the menu bar when you log in.",
                    isOn: Binding(
                        get: { settings.launchAtLogin },
                        set: { settings.launchAtLogin = $0; updateLoginItem(enabled: $0) }
                    )
                )

                ScalarRowDivider()

                ScalarToggleRow(
                    title: "Always show in Dock",
                    caption: "Scalar is in the Dock while a Workbench window is open, either way.",
                    isOn: Binding(
                        get: { settings.showDockIcon },
                        set: { settings.showDockIcon = $0; onDockIconChanged($0) }
                    )
                )
            }

            ScalarSection("Help") {
                if let onShowWelcomeTour {
                    ScalarRow("Welcome tour", caption: "Walks through the Quick Bar, the shortcut and the Workbench.") {
                        Button("Show Tour") { onShowWelcomeTour() }
                            .buttonStyle(ScalarButtonStyle())
                    }

                    ScalarRowDivider()
                }

                ScalarRow(
                    "Restore defaults",
                    caption: confirmingReset
                        ? "Every setting returns to its default. Your history and sheets are kept."
                        : "Returns every setting in this window to its default."
                ) {
                    HStack(spacing: ScalarSpace.s) {
                        if confirmingReset {
                            Button("Cancel") {
                                withAnimation(.easeOut(duration: 0.15)) { confirmingReset = false }
                            }
                            .buttonStyle(ScalarButtonStyle())
                            .keyboardShortcut(.cancelAction)

                            Button("Reset") {
                                settings.resetToDefaults()
                                onHotKeyChanged(settings.globalHotkeyKeyCode, settings.globalHotkeyModifiers)
                                onDockIconChanged(settings.showDockIcon)
                                onThemeChanged(settings.theme)
                                withAnimation(.easeOut(duration: 0.15)) { confirmingReset = false }
                            }
                            .buttonStyle(ScalarButtonStyle(role: .destructive))
                        } else {
                            Button("Reset…") {
                                withAnimation(.easeOut(duration: 0.15)) { confirmingReset = true }
                            }
                            .buttonStyle(ScalarButtonStyle())
                        }
                    }
                }
            }
        }
    }

    // MARK: - Math & EE

    private var formatPreview: String {
        let samples: [Double] = [4700, 0.000022, 1_234_567]
        return samples
            .map { ScalarNumberFormatter.format($0, style: settings.numberFormat, precision: settings.decimalPrecision) }
            .joined(separator: "   ")
    }

    private var mathAndEETab: some View {
        VStack(alignment: .leading, spacing: ScalarSpace.xxl) {
            ScalarSection("Angles and Complex Numbers") {
                ScalarRow("Angle unit", caption: "Used by trigonometry and phasor angles.") {
                    ScalarSegmentedControl(
                        selection: $settings.angleMode,
                        options: [(.rad, "Radians"), (.deg, "Degrees")],
                        segmentWidth: 64
                    )
                }

                ScalarRowDivider()

                ScalarRow("Imaginary unit", caption: "j is the electrical engineering convention, i the mathematical one.") {
                    ScalarSegmentedControl(
                        selection: $settings.imagUnit,
                        options: [(.j, "j"), (.i, "i")],
                        segmentWidth: 36
                    )
                }
            }

            ScalarSection("Results") {
                ScalarRow("Number format") {
                    Picker("Number format", selection: $settings.numberFormat) {
                        ForEach(NumberFormatStyle.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(ScalarBrand.ink)
                    .fixedSize()
                }

                ScalarRowDivider()

                ScalarRow("Significant digits", caption: "How many digits a decimal answer keeps.") {
                    ScalarStepper(value: $settings.decimalPrecision, range: 2...15, label: "Significant digits")
                }

                ScalarRowDivider()

                ScalarRow("Preview") {
                    Text(formatPreview)
                        .font(ScalarFont.mono)
                        .foregroundStyle(ScalarBrand.inkSecondary)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                        .animation(.easeOut(duration: 0.15), value: formatPreview)
                        .accessibilityLabel("Preview: \(formatPreview)")
                }
            }

            ScalarSection("Input") {
                ScalarToggleRow(
                    title: "SI prefixes",
                    caption: "Reads 4.7k, 100n, 22p and 2.4G as numbers.",
                    isOn: $settings.enableSIPrefixes
                )

                ScalarRowDivider()

                ScalarToggleRow(
                    title: "Parallel operator",
                    caption: "a || b gives the parallel combination of two impedances.",
                    isOn: $settings.enableParallelOp
                )

                ScalarRowDivider()

                ScalarToggleRow(
                    title: "Write parallel as //",
                    caption: settings.enableParallelOp
                        ? "Also accepts a // b. Workbench lines starting with // are then no longer comments."
                        : "Needs the parallel operator.",
                    isOn: $settings.allowDoubleSlashParallel,
                    isEnabled: settings.enableParallelOp
                )

                ScalarRowDivider()

                ScalarToggleRow(
                    title: "Decimal fallback",
                    caption: "Shows a decimal answer when there's no exact form.",
                    isOn: $settings.autoNumericFallback
                )
            }
        }
    }

    // MARK: - Appearance

    private var appearanceTab: some View {
        VStack(alignment: .leading, spacing: ScalarSpace.xxl) {
            ScalarSection("Theme") {
                HStack(spacing: ScalarSpace.l) {
                    ForEach([AppTheme.system, .light, .dark]) { theme in
                        ThemeSwatch(theme: theme, isSelected: settings.theme == theme) {
                            withAnimation(.easeOut(duration: 0.15)) { settings.theme = theme }
                            onThemeChanged(theme)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, ScalarMetrics.rowInset)
                .padding(.vertical, ScalarSpace.l)
            }

            ScalarSection("Quick Bar") {
                ScalarRow("Glass", caption: "How much of the desktop shows through the Quick Bar.") {
                    HStack(spacing: ScalarSpace.s) {
                        Text("Frosted")
                            .font(ScalarFont.meta)
                            .foregroundStyle(ScalarBrand.inkTertiary)
                        Slider(value: $settings.glassIntensity, in: 0.3...1.0) {
                            Text("Glass")
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 132)
                        Text("Clear")
                            .font(ScalarFont.meta)
                            .foregroundStyle(ScalarBrand.inkTertiary)
                    }
                }
            }

            ScalarSection("Math") {
                ScalarRow("Formula size", caption: "Size of typeset answers in the Quick Bar and Workbench.") {
                    HStack(spacing: ScalarSpace.s) {
                        Slider(value: $settings.mathFontSize, in: 13...26, step: 1) {
                            Text("Formula size")
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 132)
                        Text("\(Int(settings.mathFontSize)) pt")
                            .font(ScalarFont.mono)
                            .monospacedDigit()
                            .foregroundStyle(ScalarBrand.inkSecondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                }

                MathFormulaView(
                    latex: "H(s) = \\frac{1}{1 + sRC}, \\quad f_c = \\frac{1}{2\\pi RC}",
                    fontSize: CGFloat(settings.mathFontSize)
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, ScalarSpace.l)
                .scalarWell(cornerRadius: ScalarRadius.row)
                .padding(.horizontal, ScalarMetrics.rowInset)
                .padding(.bottom, ScalarMetrics.rowInset)
                .accessibilityLabel("Formula preview")
            }
        }
    }

    // MARK: - Engine

    private var engineIsRunning: Bool {
        vm.engineStatusText.lowercased().contains("running")
    }

    private var engineTab: some View {
        VStack(alignment: .leading, spacing: ScalarSpace.xxl) {
            ScalarSection(
                "Math Engine",
                footer: "Scalar's symbolic engine runs as a separate process on your Mac. Restarting it clears its memory; your sheets aren't affected."
            ) {
                ScalarRow("Status") {
                    HStack(spacing: ScalarSpace.m) {
                        HStack(spacing: 6) {
                            ScalarStatusDot(color: engineIsRunning ? ScalarBrand.accent : ScalarBrand.inkTertiary)
                            Text(vm.engineStatusText)
                                .font(ScalarFont.caption)
                                .foregroundStyle(ScalarBrand.inkSecondary)
                                .lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)

                        Button("Restart") { onRestartEngine() }
                            .buttonStyle(ScalarButtonStyle())
                    }
                }

                ScalarRowDivider()

                ScalarRow("Time limit", caption: "Stops a calculation that takes longer than this.") {
                    HStack(spacing: ScalarSpace.s) {
                        Slider(value: $settings.evalTimeoutSeconds, in: 1.0...15.0, step: 0.5) {
                            Text("Time limit")
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 132)
                        Text(String(format: "%.1f s", settings.evalTimeoutSeconds))
                            .font(ScalarFont.mono)
                            .monospacedDigit()
                            .foregroundStyle(ScalarBrand.inkSecondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                }

                ScalarRowDivider()

                ScalarRow("Sleep when idle", caption: "Stops the engine after this long unused. It starts again with your next calculation.") {
                    Picker("Sleep when idle", selection: $settings.idleSleepMinutes) {
                        Text("1 minute").tag(1)
                        Text("3 minutes").tag(3)
                        Text("5 minutes").tag(5)
                        Text("15 minutes").tag(15)
                        Text("30 minutes").tag(30)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .tint(ScalarBrand.ink)
                    .fixedSize()
                }
            }
        }
    }

    // MARK: - Reference (Searchable Syntax & Shortcuts)

    /// The Reference filter, or the sidebar search when the filter is empty.
    private var effectiveReferenceQuery: String {
        let own = referenceQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return (own.isEmpty ? trimmedQuery : own).lowercased()
    }

    private var filteredReferenceSections: [ReferenceSection] {
        let query = effectiveReferenceQuery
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
        VStack(alignment: .leading, spacing: ScalarSpace.xxl) {
            VStack(alignment: .leading, spacing: ScalarSpace.s) {
                ScalarSearchField(text: $referenceQuery, prompt: "Filter functions, syntax and shortcuts")
                Text("Click an entry to copy it.")
                    .font(ScalarFont.caption)
                    .foregroundStyle(ScalarBrand.inkSecondary)
                    .padding(.leading, ScalarSpace.xs)
            }

            let sections = filteredReferenceSections
            if sections.isEmpty {
                ScalarEmptyState(
                    systemName: "text.magnifyingglass",
                    title: "No Matches",
                    message: "Nothing in the reference matches “\(effectiveReferenceQuery)”."
                )
            } else {
                ForEach(sections) { section in
                    ScalarSection(section.title) {
                        ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                            if index > 0 { ScalarRowDivider() }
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
            withAnimation(.easeOut(duration: 0.12)) { copiedRefID = item.id }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1200))
                if copiedRefID == item.id {
                    withAnimation(.easeOut(duration: 0.16)) { copiedRefID = nil }
                }
            }
        } label: {
            HStack(spacing: ScalarSpace.m) {
                Text(item.syntax)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(ScalarBrand.ink)
                    .lineLimit(1)
                Spacer(minLength: ScalarSpace.s)
                Text(isCopied ? "Copied" : item.description)
                    .font(ScalarFont.caption)
                    .foregroundStyle(isCopied ? ScalarBrand.accentText : ScalarBrand.inkSecondary)
                    .lineLimit(1)
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10.5, weight: isCopied ? .semibold : .regular))
                    .foregroundStyle(isCopied ? ScalarBrand.accentText : ScalarBrand.inkTertiary)
                    .frame(width: 14)
                    .opacity(isCopied || isHovered ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, ScalarMetrics.rowInset)
            .frame(minHeight: 36)
            .background(Color.primary.opacity(isHovered ? 0.04 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Copy \(item.copyText)")
        .accessibilityLabel("\(item.syntax), \(item.description)")
        .accessibilityHint("Copies \(item.copyText)")
        .onHover { hovering in
            hoveredRefID = hovering ? item.id : (hoveredRefID == item.id ? nil : hoveredRefID)
        }
    }

    // MARK: - Updates

    private var updatesTab: some View {
        VStack(alignment: .leading, spacing: ScalarSpace.xxl) {
            ScalarSection {
                updateSummary

                if case .available(let release) = updater.state, !release.releaseNotes.isEmpty {
                    ScalarRowDivider()
                    Text(release.releaseNotes)
                        .font(ScalarFont.caption)
                        .foregroundStyle(ScalarBrand.inkSecondary)
                        .lineLimit(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, ScalarMetrics.rowInset)
                        .padding(.vertical, ScalarSpace.m)
                }

                if case .downloading(let progress) = updater.state {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .controlSize(.small)
                        .padding(.horizontal, ScalarMetrics.rowInset)
                        .padding(.bottom, ScalarMetrics.rowInset)
                }

                if let installError {
                    ScalarRowDivider()
                    HStack(alignment: .firstTextBaseline, spacing: ScalarSpace.s) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(ScalarBrand.accentText)
                        Text(installError)
                            .font(ScalarFont.caption)
                            .foregroundStyle(ScalarBrand.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, ScalarMetrics.rowInset)
                    .padding(.vertical, ScalarSpace.m)
                }
            }

            ScalarSection("Options") {
                ScalarToggleRow(
                    title: "Check automatically",
                    caption: "Looks for a new version once a day and tells you before installing anything.",
                    isOn: $settings.automaticallyCheckForUpdates
                )
            }

            ScalarSection("Advanced", footer: "A GitHub Releases API URL, or the URL of an appcast.json feed.") {
                ScalarRow("Update feed") {
                    if settings.updateFeedURL != ScalarSettings.defaultUpdateFeedURL {
                        Button("Use Default") { settings.updateFeedURL = ScalarSettings.defaultUpdateFeedURL }
                            .buttonStyle(ScalarButtonStyle())
                    }
                }

                TextField("Update feed URL", text: $settings.updateFeedURL)
                    .font(.system(size: 11.5, design: .monospaced))
                    .focused($feedURLFocused)
                    .scalarInputField(isFocused: feedURLFocused)
                    .padding(.horizontal, ScalarMetrics.rowInset)
                    .padding(.bottom, ScalarMetrics.rowInset)
                    .accessibilityLabel("Update feed URL")
            }
        }
    }

    private var updateSummary: some View {
        HStack(alignment: .center, spacing: ScalarSpace.m) {
            ScalarBrandIcon(size: 40)

            VStack(alignment: .leading, spacing: ScalarSpace.xxs) {
                Text(updateHeadline)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(ScalarBrand.ink)
                HStack(spacing: 6) {
                    if case .checking = updater.state {
                        ProgressView().controlSize(.mini)
                    }
                    Text(updateDetail)
                        .font(ScalarFont.caption)
                        .foregroundStyle(updateDetailIsError ? ScalarBrand.accentText : ScalarBrand.inkSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            updateAction
        }
        .padding(ScalarMetrics.rowInset)
    }

    private var updateHeadline: String {
        switch updater.state {
        case .available(let release): return "Scalar \(release.version) is available"
        case .readyToInstall(let release, _): return "Scalar \(release.version) is ready to install"
        case .downloading: return "Downloading Scalar…"
        default: return "Scalar \(updater.currentVersion)"
        }
    }

    private var updateDetailIsError: Bool {
        if case .error = updater.state { return true }
        return false
    }

    private var lastCheckedText: String {
        guard let date = updater.lastCheckedAt else { return "Not checked yet" }
        return "Checked \(date.formatted(.relative(presentation: .named)))"
    }

    private var updateDetail: String {
        switch updater.state {
        case .idle: return lastCheckedText
        case .checking: return "Checking for updates…"
        case .upToDate: return "Up to date · \(lastCheckedText.lowercased())"
        case .available: return "You have \(updater.currentVersion)."
        case .downloading(let progress): return "\(Int((progress * 100).rounded()))% downloaded"
        case .readyToInstall: return "Scalar closes, installs the update and opens again."
        case .error(let message): return message.isEmpty ? "Couldn't check for updates." : message
        }
    }

    @ViewBuilder
    private var updateAction: some View {
        switch updater.state {
        case .idle, .upToDate, .error:
            Button(updateDetailIsError ? "Try Again" : "Check Now") {
                installError = nil
                Task { await updater.checkForUpdates(userInitiated: true) }
            }
            .buttonStyle(ScalarButtonStyle())
        case .checking, .downloading:
            EmptyView()
        case .available(let release):
            Button("Download & Install") {
                installError = nil
                Task { await updater.downloadUpdate(release) }
            }
            .buttonStyle(ScalarProminentButtonStyle(size: .small))
        case .readyToInstall(_, let localURL):
            Button("Install & Relaunch") {
                installError = nil
                do { try updater.installAndRelaunch(from: localURL) } catch {
                    installError = error.localizedDescription
                }
            }
            .buttonStyle(ScalarProminentButtonStyle(size: .small))
        }
    }

    private func updateLoginItem(enabled: Bool) {
        LoginItemService.setEnabled(enabled)
    }

    /// ⌘F focuses the sidebar search.
    private var hiddenShortcuts: some View {
        Button("") { searchFocused = true }
            .keyboardShortcut("f", modifiers: .command)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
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
            ReferenceItem("↩", "Quick Bar: copy the answer, save it to History and close"),
            ReferenceItem("↑ / ↓", "Quick Bar: step through History"),
            ReferenceItem("⌘↩", "Open in Workbench"),
            ReferenceItem("⌘N", "New Workbench window"),
            ReferenceItem("⌘T", "New sheet tab"),
            ReferenceItem("⌘E", "Export / Actions menu"),
            ReferenceItem("⌘⌫", "Clear to line start; on an empty line, delete it"),
            ReferenceItem("⌘Z", "Undo a deleted line, closed sheet or cleared History"),
            ReferenceItem("⌥↑ / ⌥↓", "Reorder scratchpad line"),
            ReferenceItem("⌘,", "Open Settings")
        ])
    ]
}

// MARK: - Sidebar Surface

/// The Settings sidebar's material. On macOS 26 it's a pane of Liquid Glass floating 8pt inside
/// the window, its corners concentric with the window's, as in System Settings. Earlier systems
/// get the standard vibrant sidebar, full height, with a hairline along its edge.
private struct SettingsSidebarSurface: ViewModifier {
    let inset: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: ScalarRadius.pane, style: .continuous))
                .padding([.leading, .vertical], inset)
        } else {
            legacy(content)
        }
        #else
        legacy(content)
        #endif
    }

    private func legacy(_ content: Content) -> some View {
        content
            .background(
                VisualEffectView(material: .sidebar, blendingMode: .behindWindow, isEmphasized: false)
                    .ignoresSafeArea()
            )
            .overlay(alignment: .trailing) {
                HairlineDivider(axis: .vertical)
            }
    }
}

// MARK: - Theme Swatches

/// One choice of theme drawn as a small window in that theme, as System Settings shows them.
private struct ThemeSwatch: View {
    let theme: AppTheme
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: ScalarSpace.s) {
                preview
                    .frame(width: 84, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: ScalarRadius.row, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: ScalarRadius.row, style: .continuous)
                            .strokeBorder(ScalarBrand.borderStrong, lineWidth: 0.5)
                    )
                    .padding(3)
                    .overlay(
                        RoundedRectangle(cornerRadius: ScalarRadius.row + 3, style: .continuous)
                            .strokeBorder(ScalarBrand.accent, lineWidth: 2)
                            .opacity(isSelected ? 1 : 0)
                    )

                Text(theme.displayName)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? ScalarBrand.accentText : ScalarBrand.inkSecondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(theme.displayName) theme")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var preview: some View {
        switch theme {
        case .light:
            ThemeMiniWindow(isDark: false)
        case .dark:
            ThemeMiniWindow(isDark: true)
        case .system:
            HStack(spacing: 0) {
                ThemeMiniWindow(isDark: false)
                    .frame(width: 84)
                    .frame(width: 42, alignment: .leading)
                    .clipped()
                ThemeMiniWindow(isDark: true)
                    .frame(width: 84)
                    .frame(width: 42, alignment: .trailing)
                    .clipped()
            }
        }
    }
}

/// A tiny Scalar window: the ground, three window controls and a card holding a molten stroke.
private struct ThemeMiniWindow: View {
    let isDark: Bool

    var body: some View {
        let ground = Color(nsColor: .scalarHex(isDark ? 0x0B0C0E : 0xF4F5F7))
        let card = Color(nsColor: .scalarHex(isDark ? 0x1E2026 : 0xFFFFFF))
        let mark = isDark ? Color.white.opacity(0.22) : Color.black.opacity(0.14)

        ZStack(alignment: .topLeading) {
            ground
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle().fill(mark).frame(width: 4.5, height: 4.5)
                    }
                }
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(card)
                    .frame(height: 26)
                    .overlay(alignment: .leading) {
                        VStack(alignment: .leading, spacing: 4) {
                            Capsule().fill(ScalarBrand.molten).frame(width: 22, height: 3)
                            Capsule().fill(mark).frame(width: 34, height: 3)
                        }
                        .padding(.leading, 7)
                    }
            }
            .padding(7)
        }
    }
}

// MARK: - Reference Model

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
