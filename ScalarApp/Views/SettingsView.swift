import AppKit
import SwiftUI
import ScalarCore

/// Scalar's Settings window (`⌘,`). Each page reads like a datasheet: a titled table per group,
/// opened by a firm rule, with the parameter on the left and its control on the right, one row
/// per hairline. Math & EE opens on a live preview that answers a few real inputs with the
/// current settings. The sidebar is a plain contents list on Liquid Glass (a vibrant sidebar
/// before macOS 26); its search (⌘F) filters the pages and lights up every matching row.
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

        /// Words a search should find this page by, beyond the labels on it.
        var searchTerms: [String] {
            switch self {
            case .general:
                return ["shortcut", "hotkey", "keyboard", "quick bar", "hide", "click away", "focus",
                        "login", "startup", "launch", "dock", "menu bar", "welcome", "tour", "reset", "defaults"]
            case .mathAndEE:
                return ["angle", "radians", "degrees", "rad", "deg", "trig", "imaginary", "complex", "phasor",
                        "number format", "engineering", "scientific", "standard", "significant", "digits",
                        "precision", "si prefix", "prefixes", "parallel", "||", "//", "numeric", "decimal",
                        "fallback", "preview"]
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let minimumWidth: CGFloat = 740
    static let minimumHeight: CGFloat = 500

    private static let sidebarWidth: CGFloat = 200
    /// The floating sidebar's inset from the window edge (macOS 26).
    private static let paneInset: CGFloat = 8
    private static let contentMaxWidth: CGFloat = 620
    private static let contentInset: CGFloat = 32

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
        .frame(minWidth: Self.minimumWidth, minHeight: Self.minimumHeight)
        .background(ScalarBrand.canvas.ignoresSafeArea())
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
                .padding(.bottom, ScalarSpace.l)

            let tabs = matchingTabs
            if tabs.isEmpty {
                Text("No page matches “\(trimmedQuery)”.")
                    .font(ScalarFont.caption)
                    .foregroundStyle(ScalarBrand.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, ScalarSpace.l)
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
                ScalarBrandIcon(size: 18)
                Text("Scalar \(updater.currentVersion)")
                    .font(ScalarFont.meta)
                    .monospacedDigit()
                    .foregroundStyle(ScalarBrand.inkTertiary)
            }
            .padding(.horizontal, ScalarSpace.l)
            .padding(.bottom, ScalarSpace.l)
            .accessibilityElement(children: .combine)
        }
        .frame(width: Self.sidebarWidth)
        .frame(maxHeight: .infinity)
        .modifier(SettingsSidebarSurface(inset: Self.paneInset))
    }

    /// One page in the contents list: its name, nothing else. The current page holds the molten
    /// wash; Updates carries a dot while a new version waits.
    private func sidebarItem(_ tab: SettingsTab) -> some View {
        let isSelected = selectedTab == tab
        let isHovered = hoveredTab == tab
        let shape = RoundedRectangle(cornerRadius: ScalarRadius.row, style: .continuous)

        return Button {
            withAnimation(tabAnimation) { selectedTab = tab }
        } label: {
            HStack(spacing: ScalarSpace.s) {
                Text(tab.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? ScalarBrand.accentText : ScalarBrand.ink)

                Spacer(minLength: 0)

                if tab == .updates && hasPendingUpdate {
                    ScalarStatusDot(color: ScalarBrand.accent, size: 6)
                }
            }
            .padding(.horizontal, ScalarSpace.s + 2)
            .frame(height: 28)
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
            .padding(.horizontal, Self.contentInset)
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
                .padding(.horizontal, Self.contentInset)
                .padding(.top, ScalarSpace.s)
                .padding(.bottom, ScalarSpace.xxxl + ScalarSpace.l)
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

    private func page<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: SpecLayout.sectionGap) {
            content()
        }
    }

    // MARK: - General

    private var generalTab: some View {
        page {
            SpecSection("Quick Bar") {
                SpecRow("Shortcut") {
                    HotKeyRecorderView(
                        keyCode: $settings.globalHotkeyKeyCode,
                        modifiers: $settings.globalHotkeyModifiers
                    ) { keyCode, mods in onHotKeyChanged(keyCode, mods) }
                }

                SpecToggle(
                    "Hide on click away",
                    detail: "Closes the Quick Bar when another window becomes active.",
                    isOn: $settings.hideOnBlur
                )
            }

            SpecSection("Startup") {
                SpecToggle(
                    "Open at login",
                    isOn: Binding(
                        get: { settings.launchAtLogin },
                        set: { settings.launchAtLogin = $0; updateLoginItem(enabled: $0) }
                    )
                )

                SpecToggle(
                    "Always in Dock",
                    detail: "Scalar is in the Dock while a Workbench window is open either way.",
                    isOn: Binding(
                        get: { settings.showDockIcon },
                        set: { settings.showDockIcon = $0; onDockIconChanged($0) }
                    )
                )
            }

            SpecSection("Help") {
                if let onShowWelcomeTour {
                    SpecRow("Welcome tour") {
                        Button("Show Tour") { onShowWelcomeTour() }
                            .buttonStyle(ScalarButtonStyle())
                    }
                }

                SpecRow(
                    "Defaults",
                    detail: confirmingReset
                        ? "Every setting in this window goes back to its default. History and sheets are kept."
                        : nil
                ) {
                    HStack(spacing: ScalarSpace.s) {
                        if confirmingReset {
                            Button("Reset All Settings") {
                                settings.resetToDefaults()
                                onHotKeyChanged(settings.globalHotkeyKeyCode, settings.globalHotkeyModifiers)
                                onDockIconChanged(settings.showDockIcon)
                                onThemeChanged(settings.theme)
                                withAnimation(.easeOut(duration: 0.15)) { confirmingReset = false }
                            }
                            .buttonStyle(ScalarButtonStyle(role: .destructive))

                            Button("Cancel") {
                                withAnimation(.easeOut(duration: 0.15)) { confirmingReset = false }
                            }
                            .buttonStyle(ScalarButtonStyle())
                            .keyboardShortcut(.cancelAction)
                        } else {
                            Button("Restore Defaults…") {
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

    /// Four inputs an engineer types every day, answered as decimals with the current settings.
    /// Each line exercises a different group below, so a change shows up where it matters.
    private var previewLines: [PreviewLine] {
        let style = settings.numberFormat
        let digits = settings.decimalPrecision
        let si = settings.enableSIPrefixes
        func number(_ value: Double) -> String {
            ScalarNumberFormatter.format(value, style: style, precision: digits)
        }

        let sine = settings.angleMode == .deg ? sin(Double.pi / 6) : sin(30.0)
        let root = ScalarNumberFormatter.formatComplex(
            real: 0,
            imag: 2,
            imagUnit: settings.imagUnit,
            style: style,
            precision: digits
        )

        let parallelInput = si ? "4.7k || 10k" : "4700 || 10000"
        let parallel: PreviewLine = settings.enableParallelOp
            ? PreviewLine(id: "parallel", input: parallelInput, output: number(4700 * 10000 / (4700 + 10000)))
            : PreviewLine(id: "parallel", input: parallelInput, output: "|| is off", isMuted: true)

        let cutoffInput = si ? "1/(2*pi*4.7k*22n)" : "1/(2*pi*4700*22e-9)"

        return [
            PreviewLine(id: "sine", input: "sin(30)", output: number(sine)),
            PreviewLine(id: "root", input: "sqrt(-4)", output: root),
            parallel,
            PreviewLine(id: "cutoff", input: cutoffInput, output: number(1 / (2 * Double.pi * 4700 * 22e-9)))
        ]
    }

    private var mathAndEETab: some View {
        page {
            SpecSection("Preview", note: "Decimal answers to these inputs with the settings below.") {
                ForEach(previewLines) { line in
                    SpecPreviewRow(line: line)
                }
            }

            SpecSection("Angles and Complex Numbers") {
                SpecRow("Angle unit") {
                    ScalarSegmentedControl(
                        selection: $settings.angleMode,
                        options: [(.rad, "Radians"), (.deg, "Degrees")],
                        segmentWidth: 72
                    )
                }

                SpecRow("Imaginary unit", detail: "j is the electrical engineering convention, i the mathematical one.") {
                    ScalarSegmentedControl(
                        selection: $settings.imagUnit,
                        options: [(.j, "j"), (.i, "i")],
                        segmentWidth: 36
                    )
                }
            }

            SpecSection("Results") {
                SpecRow("Number format") {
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

                SpecRow("Significant digits") {
                    ScalarStepper(value: $settings.decimalPrecision, range: 2...15, label: "Significant digits")
                }

                SpecRow("Workbench answers", detail: "Which form of a number a sheet line shows first. The other form follows it, smaller.") {
                    ScalarSegmentedControl(
                        selection: $settings.workbenchAnswerLead,
                        options: [(.decimal, "Decimal"), (.exact, "Exact")],
                        segmentWidth: 72
                    )
                }
            }

            SpecSection("Input") {
                SpecToggle(
                    "SI prefixes",
                    detail: "Reads 4.7k, 100n, 22p and 2.4G as numbers.",
                    isOn: $settings.enableSIPrefixes
                )

                SpecToggle(
                    "Parallel operator",
                    detail: "a || b is the parallel combination of two impedances.",
                    isOn: $settings.enableParallelOp
                )

                SpecToggle(
                    "Parallel as //",
                    detail: settings.enableParallelOp
                        ? "Also accepts a // b. Workbench lines starting with // stop being comments."
                        : "Needs the parallel operator.",
                    isOn: $settings.allowDoubleSlashParallel,
                    isEnabled: settings.enableParallelOp
                )

                SpecToggle(
                    "Decimal fallback",
                    detail: "Shows a decimal answer when there's no exact form.",
                    isOn: $settings.autoNumericFallback
                )
            }
        }
    }

    // MARK: - Appearance

    private var appearanceTab: some View {
        page {
            SpecSection("Window") {
                SpecRow("Theme") {
                    HStack(spacing: ScalarSpace.m) {
                        ForEach([AppTheme.system, .light, .dark]) { theme in
                            ThemeSwatch(theme: theme, isSelected: settings.theme == theme) {
                                withAnimation(.easeOut(duration: 0.15)) { settings.theme = theme }
                                onThemeChanged(theme)
                            }
                        }
                    }
                    .padding(.vertical, ScalarSpace.xxs)
                }
            }

            SpecSection("Quick Bar") {
                SpecRow("Glass", detail: "How much of the desktop shows through the Quick Bar.") {
                    HStack(spacing: ScalarSpace.s) {
                        Text("Frosted")
                            .font(ScalarFont.meta)
                            .foregroundStyle(ScalarBrand.inkTertiary)
                        Slider(value: $settings.glassIntensity, in: 0.3...1.0) {
                            Text("Glass")
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: SpecLayout.sliderWidth)
                        Text("Clear")
                            .font(ScalarFont.meta)
                            .foregroundStyle(ScalarBrand.inkTertiary)
                    }
                }
            }

            SpecSection("Math") {
                SpecRow("Formula size") {
                    VStack(alignment: .leading, spacing: ScalarSpace.m) {
                        HStack(spacing: ScalarSpace.s) {
                            Slider(value: $settings.mathFontSize, in: 13...26, step: 1) {
                                Text("Formula size")
                            }
                            .labelsHidden()
                            .controlSize(.small)
                            .frame(width: SpecLayout.sliderWidth)
                            Text("\(Int(settings.mathFontSize)) pt")
                                .font(ScalarFont.mono)
                                .monospacedDigit()
                                .foregroundStyle(ScalarBrand.inkSecondary)
                        }
                        .frame(minHeight: SpecLayout.lineHeight)

                        MathFormulaView(
                            latex: "H(s) = \\frac{1}{1 + sRC}, \\quad f_c = \\frac{1}{2\\pi RC}",
                            fontSize: CGFloat(settings.mathFontSize)
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, ScalarSpace.l)
                        .padding(.vertical, ScalarSpace.l)
                        .scalarWell(cornerRadius: ScalarRadius.row)
                        .accessibilityLabel("Formula preview")
                    }
                }
            }
        }
    }

    // MARK: - Engine

    private var engineIsRunning: Bool {
        vm.engineStatusText.lowercased().contains("running")
    }

    private var engineTab: some View {
        page {
            SpecSection(
                "Math Engine",
                note: "The engine runs as its own process on your Mac. Restarting it clears its memory; your sheets aren't affected."
            ) {
                SpecRow("Status") {
                    HStack(spacing: ScalarSpace.m) {
                        HStack(spacing: 6) {
                            ScalarStatusDot(color: engineIsRunning ? ScalarBrand.accent : ScalarBrand.inkTertiary)
                            Text(vm.engineStatusText)
                                .font(ScalarFont.body)
                                .foregroundStyle(ScalarBrand.ink)
                                .lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)

                        Button("Restart") { onRestartEngine() }
                            .buttonStyle(ScalarButtonStyle())
                    }
                }

                SpecRow("Time limit", detail: "Stops a calculation that runs longer than this.") {
                    HStack(spacing: ScalarSpace.s) {
                        Slider(value: $settings.evalTimeoutSeconds, in: 1.0...15.0, step: 0.5) {
                            Text("Time limit")
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: SpecLayout.sliderWidth)
                        Text(String(format: "%.1f s", settings.evalTimeoutSeconds))
                            .font(ScalarFont.mono)
                            .monospacedDigit()
                            .foregroundStyle(ScalarBrand.inkSecondary)
                    }
                }

                SpecRow("Sleep when idle", detail: "The engine wakes again with your next calculation.") {
                    Picker("Sleep when idle", selection: $settings.idleSleepMinutes) {
                        Text("After 1 minute").tag(1)
                        Text("After 3 minutes").tag(3)
                        Text("After 5 minutes").tag(5)
                        Text("After 15 minutes").tag(15)
                        Text("After 30 minutes").tag(30)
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
        page {
            ScalarSearchField(text: $referenceQuery, prompt: "Filter functions, syntax and shortcuts")

            let sections = filteredReferenceSections
            if sections.isEmpty {
                ScalarEmptyState(
                    systemName: "text.magnifyingglass",
                    title: "No Matches",
                    message: "Nothing in the reference matches “\(effectiveReferenceQuery)”. Try a function name such as sqrt or det."
                )
            } else {
                ForEach(sections) { section in
                    SpecSection(section.title) {
                        ForEach(section.items) { item in
                            referenceRow(item)
                        }
                    }
                }

                Text("Click a line to copy what you'd type.")
                    .font(ScalarFont.caption)
                    .foregroundStyle(ScalarBrand.inkTertiary)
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
            HStack(alignment: .firstTextBaseline, spacing: SpecLayout.gutter) {
                Text(item.syntax)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(ScalarBrand.ink)
                    .lineLimit(1)
                    .frame(width: SpecLayout.referenceSyntaxWidth, alignment: .leading)

                Text(isCopied ? "Copied" : item.description)
                    .font(ScalarFont.body)
                    .foregroundStyle(isCopied ? ScalarBrand.accentText : ScalarBrand.inkSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10.5, weight: isCopied ? .semibold : .regular))
                    .foregroundStyle(isCopied ? ScalarBrand.accentText : ScalarBrand.inkTertiary)
                    .frame(width: 14)
                    .opacity(isCopied || isHovered ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, SpecLayout.rowPadding)
            .frame(minHeight: SpecLayout.rowMinHeight)
            .background {
                RoundedRectangle(cornerRadius: ScalarRadius.control, style: .continuous)
                    .fill(Color.primary.opacity(isHovered ? 0.045 : 0))
                    .padding(.horizontal, -ScalarSpace.s)
                    .padding(.vertical, ScalarSpace.xxs)
            }
            .overlay(alignment: .bottom) { HairlineDivider() }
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
        page {
            SpecSection("Software Update") {
                SpecRow("Installed") {
                    Text(updater.currentVersion)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(ScalarBrand.ink)
                        .textSelection(.enabled)
                }

                SpecRow("Status") {
                    updateStatus
                }

                SpecToggle(
                    "Check automatically",
                    detail: "Looks for a new version once a day and asks before installing anything.",
                    isOn: $settings.automaticallyCheckForUpdates
                )
            }

            SpecSection("Advanced") {
                SpecRow("Update feed", detail: "A GitHub Releases API URL, or the URL of an appcast.json feed.") {
                    HStack(spacing: ScalarSpace.s) {
                        TextField("Update feed URL", text: $settings.updateFeedURL)
                            .font(.system(size: 11.5, design: .monospaced))
                            .focused($feedURLFocused)
                            .scalarInputField(isFocused: feedURLFocused)
                            .accessibilityLabel("Update feed URL")

                        if settings.updateFeedURL != ScalarSettings.defaultUpdateFeedURL {
                            Button("Use Default") { settings.updateFeedURL = ScalarSettings.defaultUpdateFeedURL }
                                .buttonStyle(ScalarButtonStyle())
                                .fixedSize()
                        }
                    }
                }
            }
        }
    }

    /// The state of Software Update in one place: what's happening, what it means, and the one
    /// action that fits.
    private var updateStatus: some View {
        VStack(alignment: .leading, spacing: ScalarSpace.s) {
            HStack(spacing: 6) {
                if case .checking = updater.state {
                    ProgressView().controlSize(.mini)
                }
                Text(updateHeadline)
                    .font(.system(size: 13, weight: hasPendingUpdate ? .semibold : .regular))
                    .foregroundStyle(ScalarBrand.ink)
            }
            .frame(minHeight: SpecLayout.lineHeight, alignment: .leading)
            .accessibilityElement(children: .combine)

            if let updateDetail {
                Text(updateDetail)
                    .font(ScalarFont.caption)
                    .foregroundStyle(ScalarBrand.inkSecondary)
                    .lineLimit(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            if case .downloading(let progress) = updater.state {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .controlSize(.small)
                    .frame(maxWidth: 240)
            }

            if let installError {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.octagon.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(nsColor: .systemRed))
                        .accessibilityHidden(true)
                    Text(installError)
                        .font(ScalarFont.caption)
                        .foregroundStyle(ScalarBrand.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            updateAction
        }
    }

    private var updateHeadline: String {
        switch updater.state {
        case .idle: return lastCheckedText
        case .checking: return "Checking…"
        case .upToDate: return "Up to date"
        case .available(let release): return "Scalar \(release.version) is available"
        case .downloading(let progress): return "Downloading… \(Int((progress * 100).rounded()))%"
        case .readyToInstall(let release, _): return "Scalar \(release.version) is ready to install"
        case .error: return "Couldn't check for updates"
        }
    }

    private var updateDetail: String? {
        switch updater.state {
        case .upToDate: return lastCheckedText
        case .available(let release): return release.releaseNotes.isEmpty ? nil : release.releaseNotes
        case .readyToInstall: return "Scalar quits, installs the update and opens again."
        case .error(let message): return message.isEmpty ? nil : message
        default: return nil
        }
    }

    private var lastCheckedText: String {
        guard let date = updater.lastCheckedAt else { return "Not checked yet" }
        return "Checked \(date.formatted(.relative(presentation: .named)))"
    }

    @ViewBuilder
    private var updateAction: some View {
        switch updater.state {
        case .idle, .upToDate, .error:
            Button(updateIsError ? "Try Again" : "Check Now") {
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

    private var updateIsError: Bool {
        if case .error = updater.state { return true }
        return false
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
            ReferenceItem("R = 4.7k  # Ω", "A note after # is shown beside the answer, like a unit", copy: "R = 4.7k  # Ω"),
            ReferenceItem("partf ⇥", "Tab finishes a command's name: partfrac(", copy: "partfrac("),
            ReferenceItem("⌥Space", "Toggle Quick Bar"),
            ReferenceItem("↩", "Quick Bar: copy the answer, save it to History and close"),
            ReferenceItem("↑ / ↓", "Quick Bar: step through History"),
            ReferenceItem("⌘↩", "Open in Workbench"),
            ReferenceItem("⌘N", "New Workbench window"),
            ReferenceItem("⌘T", "New sheet tab"),
            ReferenceItem("⌘K", "Command palette: every Workbench command and syntax example"),
            ReferenceItem("⌘E", "Export / Actions menu"),
            ReferenceItem("⌘C", "Workbench: copy the selected line's answer (or the selected text)"),
            ReferenceItem("⌥⌘C / ⇧⌘C", "Workbench: copy the decimal / the LaTeX"),
            ReferenceItem("⌘D", "Duplicate line"),
            ReferenceItem("⌘I / ⇧⌘P", "Inspect / plot the selected line"),
            ReferenceItem("⌃⌘S / ⌥⌘I / ⌥⌘P", "Show or hide History / Inspector / Plotter"),
            ReferenceItem("⌘⌫", "Clear to line start; on an empty line, delete it"),
            ReferenceItem("⌘Z", "Undo typing, a deleted, moved or duplicated line, a closed sheet or cleared History"),
            ReferenceItem("⌥↑ / ⌥↓", "Reorder scratchpad line"),
            ReferenceItem("⌘,", "Open Settings")
        ])
    ]
}


// MARK: - Spec Sheet Layout

/// Settings is set like a datasheet: one parameter column, one value column, shared by every
/// page so labels and controls line up from top to bottom.
private enum SpecLayout {
    /// The parameter column.
    static let labelWidth: CGFloat = 152
    /// Between the parameter and its value.
    static let gutter: CGFloat = ScalarSpace.l
    /// The height a label and its control share, so their centres meet.
    static let lineHeight: CGFloat = 26
    static let rowPadding: CGFloat = 9
    static let rowMinHeight: CGFloat = 40
    static let sectionGap: CGFloat = ScalarSpace.xxxl
    static let sliderWidth: CGFloat = 160
    /// The syntax column on the Reference page, wide enough for `partfrac(1/(s*(s+1)))`.
    static let referenceSyntaxWidth: CGFloat = 196
}

/// A titled table of settings: the title in ink, a firm rule under it, then its rows, each closed
/// by a hairline. An optional note sits under the value column.
private struct SpecSection<Content: View>: View {
    let title: String
    let note: String?
    let content: Content

    init(_ title: String, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .kerning(-0.1)
                .foregroundStyle(ScalarBrand.ink)
                .padding(.bottom, ScalarSpace.s)
                .accessibilityAddTraits(.isHeader)

            Rectangle()
                .fill(ScalarBrand.ink.opacity(0.78))
                .frame(height: 1)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                content
            }

            if let note {
                Text(note)
                    .font(ScalarFont.caption)
                    .foregroundStyle(ScalarBrand.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, ScalarSpace.s + 2)
                    .padding(.leading, SpecLayout.labelWidth + SpecLayout.gutter)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One parameter: its name in the left column, its control in the right, and an optional line
/// under the control for what isn't obvious from the name. Lights up while a search matches it.
private struct SpecRow<Control: View>: View {
    let label: String
    let detail: String?
    let isEnabled: Bool
    let control: Control

    @Environment(\.scalarSearchHighlight) private var highlight

    init(
        _ label: String,
        detail: String? = nil,
        isEnabled: Bool = true,
        @ViewBuilder control: () -> Control
    ) {
        self.label = label
        self.detail = detail
        self.isEnabled = isEnabled
        self.control = control()
    }

    private var isHighlighted: Bool {
        let query = highlight.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return false }
        return label.lowercased().contains(query) || (detail?.lowercased().contains(query) ?? false)
    }

    var body: some View {
        HStack(alignment: .top, spacing: SpecLayout.gutter) {
            Text(label)
                .font(ScalarFont.body)
                .foregroundStyle(isHighlighted ? ScalarBrand.accentText : ScalarBrand.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: SpecLayout.labelWidth, alignment: .leading)
                .frame(minHeight: SpecLayout.lineHeight, alignment: .leading)
                .opacity(isEnabled ? 1 : 0.5)

            VStack(alignment: .leading, spacing: ScalarSpace.xs) {
                control
                    .frame(minHeight: SpecLayout.lineHeight, alignment: .leading)

                if let detail {
                    Text(detail)
                        .font(ScalarFont.caption)
                        .foregroundStyle(ScalarBrand.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .opacity(isEnabled ? 1 : 0.7)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, SpecLayout.rowPadding)
        .frame(minHeight: SpecLayout.rowMinHeight)
        .background {
            ScalarAccentWash(shape: RoundedRectangle(cornerRadius: ScalarRadius.row, style: .continuous))
                .padding(.horizontal, -ScalarSpace.s)
                .padding(.vertical, ScalarSpace.xxs)
                .opacity(isHighlighted ? 1 : 0)
        }
        .overlay(alignment: .bottom) { HairlineDivider() }
        .accessibilityElement(children: .contain)
        .animation(.easeOut(duration: 0.18), value: isHighlighted)
    }
}

/// A parameter with a switch, labelled for VoiceOver by its name.
private struct SpecToggle: View {
    let label: String
    let detail: String?
    @Binding var isOn: Bool
    let isEnabled: Bool

    init(_ label: String, detail: String? = nil, isOn: Binding<Bool>, isEnabled: Bool = true) {
        self.label = label
        self.detail = detail
        self._isOn = isOn
        self.isEnabled = isEnabled
    }

    var body: some View {
        SpecRow(label, detail: detail, isEnabled: isEnabled) {
            Toggle(label, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!isEnabled)
        }
    }
}

// MARK: - Preview

/// One line of the Math & EE preview: what you'd type and the decimal answer Scalar shows.
private struct PreviewLine: Identifiable {
    let id: String
    let input: String
    let output: String
    var isMuted: Bool = false
}

/// A preview line set as a table row: the input in the parameter column, the answer in the value
/// column. When a setting changes, the answer rolls to its new value.
private struct SpecPreviewRow: View {
    let line: PreviewLine

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SpecLayout.gutter) {
            Text(line.input)
                .font(ScalarFont.mono)
                .foregroundStyle(ScalarBrand.inkSecondary)
                .lineLimit(1)
                .frame(width: SpecLayout.labelWidth, alignment: .leading)
                .contentTransition(.opacity)

            Text(line.output)
                .font(.system(size: 13, weight: line.isMuted ? .regular : .semibold, design: .monospaced))
                .foregroundStyle(line.isMuted ? ScalarBrand.inkTertiary : ScalarBrand.ink)
                .lineLimit(1)
                .contentTransition(reduceMotion ? .opacity : .numericText())
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, SpecLayout.rowPadding)
        .frame(minHeight: SpecLayout.rowMinHeight - 4)
        .overlay(alignment: .bottom) { HairlineDivider() }
        .animation(
            reduceMotion ? .easeOut(duration: 0.12) : .timingCurve(0.16, 1, 0.3, 1, duration: 0.32),
            value: line.output
        )
        .animation(.easeOut(duration: 0.15), value: line.input)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(line.input) gives \(line.output)")
    }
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
