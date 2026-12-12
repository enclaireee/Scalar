import AppKit
import ScalarCore
import SwiftUI

/// Serene, high-legibility native macOS Workbench window view.
/// Hosted inside a standard `.fullSizeContentView` `NSWindow` via `WorkbenchWindowController`
/// with a unified 52pt transparent titlebar, `WindowDragArea()` toolbar dragging, hug-content
/// `ViewThatFits` sheet tabs, keyboard-first Soulver-meets-Apple-Notes scratchpad, actionable
/// Inspector cards, and dynamically clamped resizable 120fps Plotter.
struct ComprehensiveModeView: View {
    @Bindable var vm: WorkbenchViewModel
    var onNewWindow: () -> Void
    var onOpenSettings: () -> Void

    @FocusState private var focusedLineID: UUID?
    @FocusState private var focusedTabID: UUID?
    @FocusState private var rangeMinFocused: Bool
    @FocusState private var rangeMaxFocused: Bool

    @State private var historyQuery: String = ""
    @State private var editingTabID: UUID? = nil
    @State private var editingTabTitle: String = ""
    @State private var hoveredTabID: UUID? = nil
    @State private var hoveredRowID: UUID? = nil
    @State private var hoveredInspectorID: String? = nil
    @State private var hoveredBindingID: String? = nil
    @State private var hoveredHistoryID: UUID? = nil

    // Collapsible Inspector Variables & Functions section
    @State private var isBindingsExpanded: Bool = true

    // Resizable Plotter Pane state (dynamically clamped to window height)
    @State private var plotPaneHeight: CGFloat = 264
    @State private var plotResizeStartHeight: CGFloat? = nil
    @State private var isHoveringPlotDivider: Bool = false

    // Popover states
    @State private var showRangePopover: Bool = false
    @State private var rangeMinText: String = ""
    @State private var rangeMaxText: String = ""
    @State private var showExportPopover: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let toolbarHeight: CGFloat = ScalarMetrics.toolbarHeight
    private static let trafficLightClearance: CGFloat = 94
    private static let outerMargin: CGFloat = 16
    private static let toolbarIslandHeight: CGFloat = 30
    private static let sidebarHeaderHeight: CGFloat = ScalarMetrics.paneHeaderHeight
    private static let historyWidth: CGFloat = 248
    /// The narrowest the sheet may get beside a docked History; below it History floats over the sheet.
    private static let minDockedSheetWidth: CGFloat = 520
    private static let inspectorWidth: CGFloat = 288
    private static let statusBarHeight: CGFloat = ScalarMetrics.statusBarHeight
    private static let minPlotHeight: CGFloat = 160
    private static let maxPlotHeight: CGFloat = 480
    private static let inputFont = NSFont.monospacedSystemFont(ofSize: 15, weight: .regular)
    private static let errorRed = Color(nsColor: .systemRed)

    private var springAnim: Animation {
        reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.28, dampingFraction: 0.88)
    }

    private var canvasBackground: Color {
        ScalarBrand.canvas.opacity(colorScheme == .dark ? 0.93 : 0.96)
    }

    private var sidebarSurface: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.032 : 0.025)
    }

    private var glassInk: Color {
        ScalarBrand.ink
    }

    private var glassSecondaryInk: Color {
        ScalarBrand.inkSecondary
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                workbenchToolbar
                HairlineDivider()

                GeometryReader { geo in
                    let rightWidth: CGFloat = vm.showInspector ? (Self.inspectorWidth + 0.5) : 0
                    // History docks beside the sheet while the sheet keeps a comfortable width;
                    // in a narrower window it floats over the sheet instead of squeezing it.
                    let dockHistory = geo.size.width - rightWidth - Self.historyWidth >= Self.minDockedSheetWidth
                    let showDockedHistory = vm.showHistoryDrawer && dockHistory
                    let showFloatingHistory = vm.showHistoryDrawer && !dockHistory
                    let maxAllowedPlot = max(Self.minPlotHeight, geo.size.height * 0.58)
                    let clampedPlotHeight = min(plotPaneHeight, maxAllowedPlot)

                    HStack(spacing: 0) {
                        if showDockedHistory {
                            HStack(spacing: 0) {
                                historyDrawer
                                    .frame(width: Self.historyWidth)
                                HairlineDivider(axis: .vertical)
                            }
                            .clipped()
                            .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
                        }

                        // Center: Scratchpad + Dynamically Clamped Plotter + Quiet Status Bar
                        VStack(spacing: 0) {
                            scratchpadArea

                            if vm.showPlotPane {
                                VStack(spacing: 0) {
                                    plotResizeHandle(maxAllowedHeight: maxAllowedPlot)
                                    plotterPane
                                        .frame(height: clampedPlotHeight)
                                }
                                .clipped()
                                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                            }

                            HairlineDivider()
                            workbenchStatusBar
                        }
                        .clipped()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .layoutPriority(1)
                        .overlay(alignment: .topLeading) {
                            if showFloatingHistory {
                                floatingHistory
                                    .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
                            }
                        }

                        if vm.showInspector {
                            HStack(spacing: 0) {
                                HairlineDivider(axis: .vertical)
                                inspectorSidebar
                                    .frame(width: Self.inspectorWidth)
                            }
                            .clipped()
                            .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .background {
                ZStack {
                    canvasBackground
                    ScalarAmbientLight(intensity: 0.8)
                }
            }

            // Floating Toast Pill (lifted cleanly above the 28pt bottom status bar)
            if let toast = vm.toastMessage {
                floatingToastPill(toast)
                    .padding(.trailing, 20)
                    .padding(.bottom, Self.statusBarHeight + 14)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                    .allowsHitTesting(false)
            }

            if vm.isCommandPaletteOpen {
                commandPaletteOverlay
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .animation(springAnim, value: vm.toastMessage)
        .animation(.easeOut(duration: 0.14), value: vm.isCommandPaletteOpen)
        .background(silentKeyboardShortcuts)
        .onAppear {
            vm.evaluateActiveSheet()
            let initialTarget = vm.selectedLineID ?? vm.activeSheet?.lines.first?.id
            if let target = initialTarget {
                DispatchQueue.main.async {
                    focusedLineID = target
                }
            }
        }
        .onChange(of: focusedLineID) { _, newFocus in
            if let id = newFocus {
                vm.onLineFocused(id)
                // Focus from code or the arrow keys selects the whole line; start at its end instead.
                DispatchQueue.main.async {
                    FieldEditorBridge.collapseSelectAllToEnd()
                }
            }
        }
        .onChange(of: vm.isCommandPaletteOpen) { _, isOpen in
            // Back to the line you were on once the palette closes.
            if !isOpen, let id = vm.selectedLineID {
                DispatchQueue.main.async {
                    focusedLineID = id
                }
            }
        }
        .onChange(of: vm.renameSheetRequest) { _, _ in
            if let sheet = vm.activeSheet {
                beginTabRename(sheet)
            }
        }
        .onChange(of: vm.requestedFocusLineID) { _, requested in
            guard let target = requested else { return }
            DispatchQueue.main.async {
                focusedLineID = target
                if vm.requestedFocusLineID == target {
                    vm.requestedFocusLineID = nil
                }
            }
        }
        .onChange(of: vm.settingsObservationKey) { _, _ in
            vm.evaluateActiveSheet()
        }
        .onChange(of: focusedTabID) { oldTab, newTab in
            // Commit inline tab rename on blur
            if let wasEditing = oldTab, newTab != wasEditing, editingTabID == wasEditing {
                commitTabRename(sheetID: wasEditing)
            }
        }
        .scalarWindowRoot()
    }

    // MARK: - Unified 52pt Native Window Toolbar

    private var workbenchToolbar: some View {
        ScalarGlassContainer(spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                // Left: History drawer toggle (a neutral "on" state: orange is kept for the answer
                // and the active sheet).
                Button {
                    withAnimation(springAnim) {
                        vm.showHistoryDrawer.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(glassInk)
                        .frame(width: Self.toolbarIslandHeight, height: Self.toolbarIslandHeight)
                        .background(
                            Circle()
                                .fill(Color.primary.opacity(vm.showHistoryDrawer ? 0.10 : 0))
                        )
                }
                .buttonStyle(.plain)
                .scalarGlassCircle(interactive: true)
                .help(vm.showHistoryDrawer ? "Hide History (⌃⌘S)" : "Show History (⌃⌘S)")
                .accessibilityLabel("History")
                .accessibilityAddTraits(vm.showHistoryDrawer ? .isSelected : [])
                .fixedSize()

                // Sheet tabs and `+` share one glass capsule, like a segmented control; the active
                // sheet wears the molten wash. Overflowing tabs scroll with a trailing fade.
                HStack(spacing: 0) {
                    ViewThatFits(in: .horizontal) {
                        tabStripRow
                            .fixedSize(horizontal: true, vertical: false)

                        ScrollView(.horizontal, showsIndicators: false) {
                            tabStripRow
                                .padding(.trailing, 14)
                        }
                        .mask(
                            HStack(spacing: 0) {
                                Rectangle().fill(.black)
                                LinearGradient(
                                    colors: [.black, .clear],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(width: 18)
                            }
                        )
                    }

                    Button {
                        withAnimation(springAnim) {
                            _ = vm.addSheet()
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(glassSecondaryInk)
                            .frame(width: Self.toolbarIslandHeight - 4, height: Self.toolbarIslandHeight - 4)
                    }
                    .buttonStyle(ScalarHoverButtonStyle(cornerRadius: (Self.toolbarIslandHeight - 4) / 2))
                    .help("New Sheet (⌘T)")
                    .accessibilityLabel("New Sheet")
                    .fixedSize()
                }
                .padding(ScalarSpace.xxs)
                .frame(height: Self.toolbarIslandHeight)
                .scalarGlassCapsule(interactive: false)

                // Draggable empty space (backed by WindowDragArea)
                Spacer(minLength: 12)

                // Right Liquid Glass cluster: RAD/j + Plotter / Inspector / Export / Settings
                HStack(spacing: 8) {
                    ScalarModeToggle(
                        angleLabel: vm.settings.angleMode.displayName,
                        imaginaryLabel: vm.settings.imagUnit.displayName,
                        height: Self.toolbarIslandHeight,
                        onToggleAngle: { vm.toggleAngleMode() },
                        onToggleImaginary: { vm.toggleImagUnit() }
                    )

                    HStack(spacing: 2) {
                        glassToolbarIconButton(
                            systemImage: "chart.xyaxis.line",
                            isActive: vm.showPlotPane,
                            help: vm.showPlotPane ? "Hide Plotter (⌥⌘P)" : "Show Plotter (⌥⌘P)"
                        ) {
                            withAnimation(springAnim) {
                                vm.togglePlotPane()
                            }
                        }

                        glassToolbarIconButton(
                            systemImage: "sidebar.right",
                            isActive: vm.showInspector,
                            help: vm.showInspector ? "Hide Inspector (⌥⌘I)" : "Show Inspector (⌥⌘I)"
                        ) {
                            withAnimation(springAnim) {
                                vm.showInspector.toggle()
                            }
                        }

                        HairlineDivider(axis: .vertical)
                            .frame(height: 12)
                            .padding(.horizontal, 2)

                        glassToolbarIconButton(
                            systemImage: "ellipsis",
                            isActive: showExportPopover,
                            help: "Export & Actions (⌘E) · All Commands (⌘K)"
                        ) {
                            showExportPopover.toggle()
                        }
                        .popover(isPresented: $showExportPopover, arrowEdge: .bottom) {
                            exportActionsPopover
                        }

                        glassToolbarIconButton(
                            systemImage: "gearshape",
                            isActive: false,
                            help: "Settings (⌘,)"
                        ) {
                            onOpenSettings()
                        }
                    }
                    .padding(.horizontal, 3)
                    .frame(height: Self.toolbarIslandHeight)
                    .scalarGlassCapsule(interactive: true)
                }
                .fixedSize()
                .layoutPriority(1)
            }
        }
        .padding(.leading, Self.trafficLightClearance)
        .padding(.trailing, Self.outerMargin)
        .frame(height: Self.toolbarHeight)
        .background(WindowDragArea())
    }

    private var tabStripRow: some View {
        HStack(spacing: 0) {
            ForEach(vm.scratchpadStore.sheets) { sheet in
                sheetTabItem(sheet)
            }
        }
    }

    private func sheetTabItem(_ sheet: ScratchpadSheet) -> some View {
        let isActive = vm.activeSheet?.id == sheet.id
        let isHovered = hoveredTabID == sheet.id
        let isEditing = editingTabID == sheet.id
        let showClose = vm.scratchpadStore.sheets.count > 1 && !isEditing && (isActive || isHovered)

        return HStack(spacing: 6) {
            if isEditing {
                TextField("Title", text: $editingTabTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(glassInk)
                    .frame(width: 92)
                    .focused($focusedTabID, equals: sheet.id)
                    .onSubmit {
                        commitTabRename(sheetID: sheet.id)
                    }
                    .onKeyPress(.escape) {
                        cancelTabRename()
                        return .handled
                    }
            } else {
                Text(sheet.title)
                    .font(.system(size: 11.5, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? ScalarBrand.accentText : glassSecondaryInk)
                    .lineLimit(1)
            }

            if showClose {
                Button {
                    withAnimation(springAnim) {
                        vm.deleteSheet(id: sheet.id)
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(glassSecondaryInk)
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(ScalarHoverButtonStyle(cornerRadius: 8))
                .help("Close Sheet (⌘Z brings it back)")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, showClose ? 6 : 12)
        .frame(height: Self.toolbarIslandHeight - 4)
        .background {
            if isActive {
                ScalarAccentWash(shape: Capsule(style: .continuous))
            } else if isHovered {
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            }
        }
        .contentShape(Capsule())
        // The whole tab answers clicks, at once; a double click renames it.
        .onTapGesture {
            guard !isEditing, !isActive else { return }
            withAnimation(.easeOut(duration: 0.18)) {
                vm.selectSheet(id: sheet.id)
            }
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                guard !isEditing else { return }
                beginTabRename(sheet)
            }
        )
        .accessibilityElement(children: isEditing ? .contain : .combine)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Rename") {
            beginTabRename(sheet)
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.11)) {
                hoveredTabID = hovering ? sheet.id : (hoveredTabID == sheet.id ? nil : hoveredTabID)
            }
        }
        .contextMenu {
            Button("Rename Sheet…") {
                beginTabRename(sheet)
            }
            Button("New Sheet") {
                withAnimation(springAnim) {
                    _ = vm.addSheet()
                }
            }
            if vm.scratchpadStore.sheets.count > 1 {
                Divider()
                Button("Close Sheet", role: .destructive) {
                    withAnimation(springAnim) {
                        vm.deleteSheet(id: sheet.id)
                    }
                }
            }
        }
    }

    private func beginTabRename(_ sheet: ScratchpadSheet) {
        editingTabID = sheet.id
        editingTabTitle = sheet.title
        DispatchQueue.main.async {
            focusedTabID = sheet.id
        }
    }

    private func commitTabRename(sheetID: UUID) {
        let trimmed = editingTabTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            vm.renameSheet(id: sheetID, title: trimmed)
        }
        editingTabID = nil
        if focusedTabID == sheetID {
            focusedTabID = nil
        }
    }

    private func cancelTabRename() {
        editingTabID = nil
        focusedTabID = nil
    }

    private var exportActionsPopover: some View {
        VStack(alignment: .leading, spacing: 2) {
            popoverActionRow(title: "All Commands…", shortcut: "⌘K", icon: "command") {
                showExportPopover = false
                vm.isCommandPaletteOpen = true
            }

            popoverActionRow(title: "New Window", shortcut: "⌘N", icon: "macwindow.badge.plus") {
                showExportPopover = false
                onNewWindow()
            }

            HairlineDivider(inset: 6)
                .padding(.vertical, 5)

            popoverActionRow(title: "Copy Sheet as Markdown", shortcut: nil, icon: "doc.plaintext") {
                showExportPopover = false
                vm.copySheetAsMarkdown()
            }

            popoverActionRow(title: "Copy Sheet as LaTeX", shortcut: nil, icon: "sum") {
                showExportPopover = false
                vm.copySheetAsLatex()
            }

            popoverActionRow(
                title: "Copy Plot as PNG",
                shortcut: nil,
                icon: "photo",
                disabled: vm.activePlotPayload == nil
            ) {
                showExportPopover = false
                vm.copyPlotAsPNG(colorScheme: colorScheme)
            }

            HairlineDivider(inset: 6)
                .padding(.vertical, 5)

            popoverActionRow(title: "Clear Sheet", shortcut: nil, icon: "trash", isDestructive: true) {
                showExportPopover = false
                vm.clearActiveSheet()
            }
        }
        .padding(10)
        .frame(width: 232)
    }

    private func popoverActionRow(
        title: String,
        shortcut: String?,
        icon: String,
        disabled: Bool = false,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isDestructive ? Color.red : (disabled ? Color.secondary.opacity(0.42) : Color.secondary))
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(isDestructive ? Color.red : (disabled ? Color.secondary.opacity(0.42) : Color.primary))
                Spacer()
                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(ScalarHoverButtonStyle(cornerRadius: 7))
        .disabled(disabled)
    }

    /// An icon button in the toolbar's glass capsule. "On" is a neutral fill: in the toolbar,
    /// orange belongs to the active sheet alone.
    private func glassToolbarIconButton(systemImage: String, isActive: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(glassInk)
                .frame(width: 28, height: 24)
                .background(
                    Capsule()
                        .fill(Color.primary.opacity(isActive ? 0.10 : 0))
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    // MARK: - Editorial Scratchpad Canvas

    private var scratchpadArea: some View {
        Group {
            if let sheet = vm.activeSheet {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(Array(sheet.lines.enumerated()), id: \.element.id) { index, line in
                                scratchpadRow(
                                    index: index,
                                    line: line,
                                    totalLines: sheet.lines.count
                                )
                                .id(line.id)
                            }

                            // Quiet "New Line" affordance aligned directly to the row columns
                            Button {
                                if let newID = vm.appendLine() {
                                    DispatchQueue.main.async {
                                        focusedLineID = newID
                                    }
                                }
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .frame(width: 24, alignment: .trailing)
                                    Text("New Line")
                                        .font(.system(size: 12.5, weight: .regular))
                                    Spacer()
                                }
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, Self.outerMargin)
                        .padding(.top, 16)
                        .padding(.bottom, 28)
                    }
                    .onChange(of: focusedLineID) { _, newID in
                        // Only as far as needed: clicking a line never makes the sheet jump.
                        if let id = newID {
                            withAnimation(.easeOut(duration: 0.14)) {
                                proxy.scrollTo(id)
                            }
                        }
                    }
                    .onChange(of: vm.showPlotPane) { _, isShowing in
                        // The plotter takes the bottom of the window; keep the plotted line in view
                        // once it has opened.
                        guard isShowing, let id = vm.selectedLineID else { return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
                            withAnimation(.easeOut(duration: 0.18)) {
                                proxy.scrollTo(id)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func scratchpadRow(
        index: Int,
        line: ScratchpadLine,
        totalLines: Int
    ) -> some View {
        let isSelected = vm.selectedLineID == line.id
        let isFocused = focusedLineID == line.id
        let isHovered = hoveredRowID == line.id
        let trimmed = line.input.trimmingCharacters(in: .whitespaces)
        let isHeading = trimmed.hasPrefix("#")
        let isSlashComment = trimmed.hasPrefix("//") && !vm.settings.allowDoubleSlashParallel
        let isComment = isHeading || isSlashComment
        let expression = vm.expressionText(of: line)
        let note = isComment ? nil : ScratchpadLineParts.split(line.input).note
        let isCalculable = !isComment && !expression.trimmingCharacters(in: .whitespaces).isEmpty
        let hasResult = (line.lastLatex?.isEmpty == false) || (line.lastExact?.isEmpty == false)
        let explainedError: ExplainedError? = {
            guard isCalculable, let raw = line.lastError, !raw.isEmpty else { return nil }
            return ScalarErrorExplainer.explain(raw, input: expression)
        }()
        let syntaxHint: SyntaxGuideEntry? = (isFocused && !isComment && explainedError == nil)
            ? ScalarSyntaxGuide.entry(forInput: expression)
            : nil
        let scrubSpec = vm.parameterScrubSpec(for: line)
        let isScrubberOpen = scrubSpec != nil && vm.openScrubberLineIDs.contains(line.id)
        let isPinnedOverlay = vm.isLinePinnedForPlot(line.id)
        let showMenu = isCalculable && (isHovered || isSelected)

        return VStack(alignment: .leading, spacing: 0) {
            ScratchpadRowLayout(
                inputTextWidth: isComment ? 0 : ScratchpadRowLayout.inputTextWidth(line.input, font: Self.inputFont)
            ) {
                lineNumberGutter(index: index, isSelected: isSelected, isPinned: isPinnedOverlay)
                    .scratchpadRowSlot(.gutter)

                lineInputField(
                    index: index,
                    line: line,
                    totalLines: totalLines,
                    isHeading: isHeading,
                    isSlashComment: isSlashComment
                )
                .scratchpadRowSlot(.input)

                if isCalculable && hasResult && explainedError == nil {
                    rowAnswer(for: line, note: note)
                        .scratchpadRowSlot(.answer)
                }

                Group {
                    if isCalculable {
                        lineActionsMenu(for: line, index: index, totalLines: totalLines)
                            .opacity(showMenu ? 1 : 0)
                            .allowsHitTesting(showMenu)
                    } else {
                        Color.clear
                            .frame(width: 24, height: 24)
                    }
                }
                .scratchpadRowSlot(.accessory)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, isHeading ? 8 : 9)
            .frame(minHeight: isHeading ? 36 : 42)

            if let explainedError {
                // A line being typed shows its problem once you pause; any other line at once.
                SettledReveal(key: "\(line.input)|\(isFocused)", delay: isFocused ? 0.9 : 0) {
                    lineErrorView(explainedError, source: expression)
                        .padding(.leading, Self.rowContentInset)
                        .padding(.trailing, 14)
                        .padding(.bottom, 10)
                }
            } else if let syntaxHint {
                syntaxHintView(syntaxHint, canComplete: ScalarSyntaxGuide.completion(forInput: line.input) != nil)
                    .padding(.leading, Self.rowContentInset)
                    .padding(.trailing, 14)
                    .padding(.bottom, 9)
                    .transition(.opacity)
            }

            if isHeading {
                HairlineDivider(inset: 14)
                    .padding(.bottom, 2)
            }

            // Opt-in sleek inline parameter scrubber directly below the row
            if let spec = scrubSpec, isScrubberOpen {
                parameterScrubberBar(line: line, spec: spec)
                    .padding(.leading, 50)
                    .padding(.trailing, 14)
                    .padding(.bottom, 10)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.top, isHeading && index > 0 ? 10 : 0)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    // The active line glows like the website's: a wash of orange light.
                    isSelected
                        ? ScalarBrand.accentWash
                        : (isHovered ? Color.primary.opacity(0.04) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isSelected
                        ? ScalarBrand.accent.opacity(colorScheme == .dark ? 0.32 : 0.26)
                        : Color.clear,
                    lineWidth: 0.5
                )
                .allowsHitTesting(false)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.11)) {
                hoveredRowID = hovering ? line.id : (hoveredRowID == line.id ? nil : hoveredRowID)
            }
        }
        .onTapGesture {
            focusedLineID = line.id
            if isCalculable {
                vm.selectLineForInspection(line)
            }
        }
        .contextMenu {
            lineCommandItems(for: line, index: index, totalLines: totalLines)
        }
    }

    /// Where a line's text starts: past the row inset, the line number and the gap after it.
    private static let rowContentInset: CGFloat = 14 + 24 + 14

    private func lineNumberGutter(index: Int, isSelected: Bool, isPinned: Bool) -> some View {
        HStack(spacing: 3) {
            if isPinned {
                Circle()
                    .fill(ScalarBrand.accent)
                    .frame(width: 5, height: 5)
                    .help("Pinned to the plot")
            }
            Text("\(index + 1)")
                .font(.system(size: 11, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(isSelected ? ScalarBrand.accentText : Color.secondary.opacity(0.35))
        }
        .frame(width: 24, alignment: .trailing)
        .accessibilityHidden(true)
    }

    private func lineInputField(
        index: Int,
        line: ScratchpadLine,
        totalLines: Int,
        isHeading: Bool,
        isSlashComment: Bool
    ) -> some View {
        TextField(
            index == 0 ? "R = 4.7k   or   f(x) = sin(x)/x" : "",
            text: Binding(
                get: { line.input },
                set: { newVal in
                    vm.updateLineInput(id: line.id, text: newVal)
                }
            )
        )
        .textFieldStyle(.plain)
        .font(rowInputFont(isHeading: isHeading, isSlashComment: isSlashComment))
        .foregroundStyle(rowInputColor(isHeading: isHeading, isSlashComment: isSlashComment))
        .focused($focusedLineID, equals: line.id)
        .onSubmit {
            if let newID = vm.insertLineAfter(id: line.id) {
                DispatchQueue.main.async {
                    focusedLineID = newID
                }
            }
        }
        .onKeyPress(.delete) {
            if line.input.isEmpty && totalLines > 1 {
                if let nextFocus = vm.deleteLine(id: line.id) {
                    DispatchQueue.main.async {
                        focusedLineID = nextFocus
                    }
                }
                return .handled
            }
            return .ignored
        }
        .onKeyPress(keys: [.upArrow, .downArrow], phases: .down) { press in
            let delta = press.key == .upArrow ? -1 : 1
            if press.modifiers.contains(.option) {
                vm.moveLine(id: line.id, direction: delta)
                return .handled
            }
            // ⌘↑ / ⌘↓ keep their macOS meaning (start / end of the text).
            if press.modifiers.isEmpty {
                if let adjacent = vm.focusAdjacentLine(from: line.id, offset: delta) {
                    focusedLineID = adjacent
                }
                return .handled
            }
            return .ignored
        }
        // Tab finishes a command's name while it's being typed (`partf` → `partfrac(`); otherwise
        // it moves focus as usual.
        .onKeyPress(.tab, phases: .down) { press in
            guard press.modifiers.isEmpty,
                  let completed = ScalarSyntaxGuide.completion(forInput: line.input)
            else { return .ignored }
            if !FieldEditorBridge.replaceText(with: completed) {
                vm.updateLineInput(id: line.id, text: completed)
            }
            return .handled
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("Line \(index + 1)")
    }

    // MARK: Line Answer

    /// The answer, at its natural width; when the row can't give it that much, it scrolls
    /// sideways instead of being cut off.
    private func rowAnswer(for line: ScratchpadLine, note: String?) -> some View {
        ViewThatFits(in: .horizontal) {
            rowAnswerContent(for: line, note: note)
                .fixedSize()

            ScrollView(.horizontal, showsIndicators: false) {
                rowAnswerContent(for: line, note: note)
                    .fixedSize()
            }
        }
    }

    private func rowAnswerContent(for line: ScratchpadLine, note: String?) -> some View {
        let display = RowAnswerDisplay(line: line, decimalFirst: vm.settings.workbenchAnswerLead == .decimal)
        let primarySize = CGFloat(max(14, vm.settings.mathFontSize - 2))

        return HStack(alignment: .center, spacing: 8) {
            answerPart(display.primary, fontSize: primarySize, color: ScalarBrand.ink)

            // A short note reads as the answer's unit: `R = 4.7k  # Ω` shows 4.7 k Ω.
            if let note, note.count <= 16 {
                Text(note)
                    .font(.system(size: 13))
                    .foregroundStyle(ScalarBrand.inkSecondary)
                    .lineLimit(1)
            }

            if let secondary = display.secondary {
                HStack(spacing: 4) {
                    Text(display.secondaryPrefix)
                        .font(.system(size: 12.5))
                        .foregroundStyle(ScalarBrand.inkTertiary)
                    answerPart(secondary, fontSize: 12.5, color: ScalarBrand.inkSecondary)
                }
            }

            rowSecondaryChip(for: line)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func answerPart(_ part: RowAnswerDisplay.Part, fontSize: CGFloat, color: Color) -> some View {
        switch part {
        case .latex(let latex):
            MathFormulaView(latex: latex, fontSize: fontSize, color: color)
        case .text(let text):
            Text(text)
                .font(.system(size: fontSize, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .contentTransition(.numericText())
        }
    }

    // MARK: Line Problems & Hints

    private func lineErrorView(_ error: ExplainedError, source: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Self.errorRed)
                Text(error.message)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Self.errorRed)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let excerpt = errorExcerpt(source, position: error.position) {
                excerpt
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(1)
                    .padding(.leading, 17)
            }

            if let hint = error.hint {
                Text(hint)
                    .font(ScalarFont.caption)
                    .foregroundStyle(ScalarBrand.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 17)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
        .accessibilityElement(children: .combine)
    }

    /// The text around the problem, with the character at fault in red.
    private func errorExcerpt(_ source: String, position: Int?) -> Text? {
        guard let position else { return nil }
        let chars = Array(source)
        guard position >= 0, position < chars.count else { return nil }
        let start = max(0, position - 28)
        let end = min(chars.count, position + 16)
        let before = (start > 0 ? "…" : "") + String(chars[start..<position])
        let after = String(chars[(position + 1)..<end]) + (end < chars.count ? "…" : "")

        let beforeText: Text = Text(before).foregroundStyle(ScalarBrand.inkTertiary)
        let markedText: Text = Text(String(chars[position]))
            .foregroundStyle(Self.errorRed)
            .bold()
            .underline(true, color: Self.errorRed)
        let afterText: Text = Text(after).foregroundStyle(ScalarBrand.inkTertiary)
        return Text("\(beforeText)\(markedText)\(afterText)")
    }

    private func syntaxHintView(_ entry: SyntaxGuideEntry, canComplete: Bool) -> some View {
        let example = "e.g. " + entry.example
        return HStack(spacing: ScalarSpace.s) {
            Image(systemName: "lightbulb")
                .font(.system(size: 10))
                .foregroundStyle(ScalarBrand.inkTertiary)
            Text(entry.summary)
                .font(ScalarFont.caption)
                .foregroundStyle(ScalarBrand.inkSecondary)
                .fixedSize()
            Text(example)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(ScalarBrand.inkTertiary)
                .lineLimit(1)
                .truncationMode(.tail)
            if canComplete {
                Text("⇥ Tab completes")
                    .font(ScalarFont.meta)
                    .foregroundStyle(ScalarBrand.inkTertiary)
                    .fixedSize()
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Line Commands (the ⋯ menu and the right-click menu)

    private func lineActionsMenu(for line: ScratchpadLine, index: Int, totalLines: Int) -> some View {
        Menu {
            lineCommandItems(for: line, index: index, totalLines: totalLines)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ScalarBrand.inkSecondary)
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .menuIndicator(.hidden)
        .frame(width: 24, height: 24)
        .contentShape(Rectangle())
        .help("Line Actions: copy, inspect, plot, scrub, move")
        .accessibilityLabel("Actions for line \(index + 1)")
    }

    @ViewBuilder
    private func lineCommandItems(for line: ScratchpadLine, index: Int, totalLines: Int) -> some View {
        let expression = vm.expressionText(of: line).trimmingCharacters(in: .whitespaces)
        let isCalculable = !expression.isEmpty && !vm.isCommentInput(expression)
        let hasResult = (line.lastLatex?.isEmpty == false) || (line.lastExact?.isEmpty == false)
        let decimal = line.lastNumeric.flatMap { ($0.isEmpty || $0 == line.lastExact) ? nil : $0 }
        let canScrub = vm.parameterScrubSpec(for: line) != nil
        let isScrubberOpen = canScrub && vm.openScrubberLineIDs.contains(line.id)
        let isPinned = vm.isLinePinnedForPlot(line.id)

        if hasResult {
            Button("Copy Result") {
                vm.copyText(line.lastExact ?? line.lastNumeric ?? "", label: "Result")
            }
            if let decimal {
                Button("Copy Decimal") {
                    vm.copyText(decimal, label: "Decimal")
                }
            }
            Button("Copy LaTeX") {
                vm.copyText(line.lastLatex ?? line.lastExact ?? "", label: "LaTeX")
            }
            Divider()
        }

        if isCalculable {
            Button("Inspect") {
                withAnimation(springAnim) {
                    vm.selectLineForInspection(line, openInspector: true)
                }
            }
            Button("Plot") {
                withAnimation(springAnim) {
                    vm.plotLine(line)
                }
            }
            Button(isPinned ? "Unpin from Plot Overlay" : "Pin to Plot Overlay") {
                withAnimation(springAnim) {
                    vm.togglePinLineForPlot(line.id)
                }
            }
            if canScrub {
                Button(isScrubberOpen ? "Hide Scrubber" : "Scrub Value") {
                    withAnimation(springAnim) {
                        vm.toggleScrubber(for: line)
                    }
                }
            }
            Divider()
        }

        Button("Duplicate Line") {
            _ = vm.duplicateLine(id: line.id)
        }
        if index > 0 {
            Button("Move Line Up") {
                vm.moveLine(id: line.id, direction: -1)
            }
        }
        if index < totalLines - 1 {
            Button("Move Line Down") {
                vm.moveLine(id: line.id, direction: 1)
            }
        }
        Divider()
        Button("Delete Line", role: .destructive) {
            _ = vm.deleteLine(id: line.id)
        }
    }

    private func rowInputFont(isHeading: Bool, isSlashComment: Bool) -> Font {
        if isHeading {
            return .system(size: 13.5, weight: .semibold)
        }
        if isSlashComment {
            return .system(size: 13, weight: .regular).italic()
        }
        return .system(size: 15, weight: .regular, design: .monospaced)
    }

    private func rowInputColor(isHeading: Bool, isSlashComment: Bool) -> Color {
        if isHeading {
            return Color.primary.opacity(0.78)
        }
        if isSlashComment {
            return Color.secondary.opacity(0.62)
        }
        return Color.primary
    }

    @ViewBuilder
    private func rowSecondaryChip(for line: ScratchpadLine) -> some View {
        if let polar = line.lastPolar, !polar.isEmpty {
            let chipText: String = {
                if let db = line.lastDB, !db.isEmpty {
                    return "\(polar) · \(db)"
                }
                return polar
            }()
            quietRowChip(chipText)
        } else if let bases = line.lastBases, shouldShowHexChip(line: line) {
            quietRowChip(bases.hex)
        }
    }

    /// Only display HEX secondary chip when the user explicitly enters base literals,
    /// base conversions, or bitwise operators — never on plain decimal integers like `4700`.
    private func shouldShowHexChip(line: ScratchpadLine) -> Bool {
        let lower = line.input.lowercased()
        if lower.contains("0x") || lower.contains("0b") || lower.contains("0o")
            || lower.contains("hex") || lower.contains("bin") || lower.contains("oct")
            || lower.contains("&") || lower.contains("<<") || lower.contains(">>") {
            return true
        }
        // Single bitwise OR `|` (excluding EE parallel resistor operator `||`)
        if lower.contains("|") && !lower.contains("||") {
            return true
        }
        return false
    }

    private func quietRowChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.055))
            )
            .fixedSize()
    }

    // MARK: - Opt-in Inline Parameter Scrubber Card

    private func parameterScrubberBar(line: ScratchpadLine, spec: ParameterScrubSpec) -> some View {
        let range = vm.scrubberRange(for: line, spec: spec)
        let normalizedBinding = Binding<Double>(
            get: {
                if range.isLog {
                    let lo = log10(max(range.min, 1e-18))
                    let hi = log10(max(range.max, range.min * 1.0001))
                    let cur = log10(max(spec.value, range.min))
                    return min(max((cur - lo) / max(hi - lo, 1e-9), 0.0), 1.0)
                } else {
                    return min(max((spec.value - range.min) / max(range.max - range.min, 1e-9), 0.0), 1.0)
                }
            },
            set: { t in
                let clamped = min(max(t, 0.0), 1.0)
                let newValue: Double
                if range.isLog {
                    let lo = log10(max(range.min, 1e-18))
                    let hi = log10(max(range.max, range.min * 1.0001))
                    newValue = pow(10.0, lo + clamped * (hi - lo))
                } else {
                    newValue = range.min + clamped * (range.max - range.min)
                }
                vm.applyScrubbedValue(lineID: line.id, varName: spec.varName, newValue: newValue)
            }
        )

        return HStack(spacing: 8) {
            Text(range.isLog ? "LOG" : "LIN")
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                )

            if range.isLog {
                Button {
                    vm.shiftScrubberDecade(for: line.id, factor: 0.1)
                } label: {
                    Text("÷10")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                }
                .buttonStyle(ScalarHoverButtonStyle(cornerRadius: 5))
                .help("Shift range down one decade")
            }

            Text(WorkbenchViewModel.formatEngineeringInput(range.min))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .fixedSize()

            Slider(value: normalizedBinding, in: 0.0...1.0)
                .controlSize(.mini)

            Text(WorkbenchViewModel.formatEngineeringInput(range.max))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .fixedSize()

            if range.isLog {
                Button {
                    vm.shiftScrubberDecade(for: line.id, factor: 10.0)
                } label: {
                    Text("×10")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                }
                .buttonStyle(ScalarHoverButtonStyle(cornerRadius: 5))
                .help("Shift range up one decade")
            }

            Button {
                withAnimation(springAnim) {
                    vm.toggleScrubber(for: line)
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(ScalarHoverButtonStyle(cornerRadius: 5))
            .help("Hide Scrubber")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .scalarRaised(cornerRadius: 8, elevation: .low)
    }

    // MARK: - Quiet Bottom Status Bar (28pt)

    private var workbenchStatusBar: some View {
        let lineCount = vm.activeSheet?.lines.count ?? 0
        let varCount = vm.activeBindings.filter { !$0.isFunction }.count
        let fnCount = vm.activeBindings.filter(\.isFunction).count

        let leftSummary: String = {
            var parts: [String] = ["\(lineCount) \(lineCount == 1 ? "line" : "lines")"]
            if varCount > 0 {
                parts.append("\(varCount) \(varCount == 1 ? "var" : "vars")")
            }
            if fnCount > 0 {
                parts.append("\(fnCount) \(fnCount == 1 ? "fn" : "fns")")
            }
            return parts.joined(separator: " · ")
        }()

        let formatSummary = "\(vm.settings.numberFormat.displayName) · \(vm.settings.decimalPrecision) digits"

        return HStack(spacing: ScalarSpace.m) {
            Text(leftSummary)
                .font(ScalarFont.meta)
                .monospacedDigit()
                .foregroundStyle(ScalarBrand.inkTertiary)
                .lineLimit(1)
                .fixedSize()

            Spacer(minLength: ScalarSpace.m)

            // The key hints step aside first when the window is narrow; nothing ever wraps.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: ScalarSpace.s) {
                    Text(formatSummary)
                    Text("·")
                    Text("↩ New line   ⌘K Commands   ⌘Z Undo")
                }
                .fixedSize()

                HStack(spacing: ScalarSpace.s) {
                    Text(formatSummary)
                    Text("·")
                    Text("⌘K Commands")
                }
                .fixedSize()

                Text(formatSummary)
                    .fixedSize()
            }
            .font(ScalarFont.meta)
            .monospacedDigit()
            .foregroundStyle(ScalarBrand.inkTertiary)
            .lineLimit(1)
        }
        .padding(.horizontal, ScalarSpace.xl)
        .frame(height: Self.statusBarHeight)
        .background(Color.primary.opacity(colorScheme == .dark ? 0.018 : 0.014))
    }

    // MARK: - Actionable Result Inspector Sidebar (Uniform 44pt Header + Elevated Cards)

    private var inspectorSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text("Inspector")
                    .font(ScalarFont.paneTitle)
                    .foregroundStyle(ScalarBrand.inkSecondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if vm.isLoadingInspector {
                    ProgressView().controlSize(.mini)
                }
            }
            .padding(.horizontal, ScalarSpace.l)
            .frame(height: Self.sidebarHeaderHeight)

            HairlineDivider()

            ScrollView {
                VStack(alignment: .leading, spacing: ScalarSpace.xl) {
                    if !vm.activeBindings.isEmpty {
                        variablesAndFunctionsCard
                    }

                    // Alternate forms, derivatives, poles and zeros, stability: one grouped card.
                    if vm.inspectorItems.isEmpty && !vm.isLoadingInspector {
                        ScalarEmptyState(
                            systemName: "sparkle.magnifyingglass",
                            title: "Nothing Selected",
                            message: "Select a line to see its other forms, derivatives and roots, or the poles, zeros and stability of a transfer function."
                        )
                    } else if !vm.inspectorItems.isEmpty {
                        VStack(alignment: .leading, spacing: ScalarSpace.s) {
                            inspectorSectionTitle("Selected Line")

                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(vm.inspectorItems.enumerated()), id: \.element.id) { index, item in
                                    if index > 0 { ScalarRowDivider() }
                                    inspectorCard(item)
                                }
                            }
                            .scalarRaised(cornerRadius: ScalarRadius.card, elevation: .flush, clips: true)
                        }
                    }
                }
                .padding(.horizontal, ScalarSpace.m)
                .padding(.top, ScalarSpace.m)
                .padding(.bottom, ScalarSpace.xl)
            }
        }
        .background(sidebarSurface)
    }

    private func inspectorSectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(ScalarBrand.ink)
            .padding(.leading, ScalarSpace.xs)
            .accessibilityAddTraits(.isHeader)
    }

    private var variablesAndFunctionsCard: some View {
        VStack(alignment: .leading, spacing: ScalarSpace.s) {
            Button {
                withAnimation(springAnim) {
                    isBindingsExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    inspectorSectionTitle("Variables & Functions")
                    Text("\(vm.activeBindings.count)")
                        .font(ScalarFont.meta)
                        .monospacedDigit()
                        .foregroundStyle(ScalarBrand.inkTertiary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(ScalarBrand.inkTertiary)
                        .rotationEffect(.degrees(isBindingsExpanded ? 90 : 0))
                        .padding(.trailing, ScalarSpace.xs)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Variables and functions, \(vm.activeBindings.count)")
            .accessibilityValue(isBindingsExpanded ? "Expanded" : "Collapsed")

            if isBindingsExpanded {
                VStack(spacing: 0) {
                    ForEach(Array(vm.activeBindings.enumerated()), id: \.element.id) { idx, binding in
                        if idx > 0 {
                            ScalarRowDivider()
                        }
                        bindingRow(binding)
                    }
                }
                .scalarRaised(cornerRadius: ScalarRadius.card, elevation: .flush, clips: true)
                .transition(.opacity)
            }
        }
    }

    private func bindingRow(_ binding: SheetBindingItem) -> some View {
        let isHovered = hoveredBindingID == binding.id
        return HStack(spacing: 8) {
            Text(binding.isFunction ? "fn" : "var")
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(ScalarBrand.inkSecondary)
                .frame(minWidth: 22)
                .padding(.horizontal, 3)
                .padding(.vertical, 1.5)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06))
                )

            Text(binding.name)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(ScalarBrand.ink)
                .lineLimit(1)

            Spacer(minLength: ScalarSpace.xs)

            Text(binding.displayValue)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(ScalarBrand.inkSecondary)
                .lineLimit(1)

            if isHovered {
                CopyFeedbackButton(
                    helpText: "Copy \(binding.name)",
                    iconSize: 10,
                    buttonSize: 20,
                    cornerRadius: 5
                ) {
                    vm.copyText(binding.rawCopyValue, label: binding.name)
                }
            }
        }
        .padding(.horizontal, ScalarSpace.m)
        .frame(minHeight: 34)
        .background(Color.primary.opacity(isHovered ? 0.04 : 0))
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.11)) {
                hoveredBindingID = hovering ? binding.id : (hoveredBindingID == binding.id ? nil : hoveredBindingID)
            }
        }
        .onTapGesture {
            vm.copyText(binding.rawCopyValue, label: binding.name)
        }
        .help("Click to copy \(binding.name)")
    }

    private func inspectorCard(_ item: InspectorDisplayItem) -> some View {
        let isHovered = hoveredInspectorID == item.id
        let isStability = item.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "stability"
        // "Poles: none" is a fact, not a formula: plain text, nothing to insert or copy.
        let isEmptyValue = ["", "none", "\\text{none}"].contains(item.exact.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())

        return VStack(alignment: .leading, spacing: ScalarSpace.xs) {
            HStack(alignment: .center, spacing: ScalarSpace.xs) {
                Text(item.label)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(ScalarBrand.inkSecondary)
                Spacer()

                HStack(spacing: 2) {
                    if !isStability && !isEmptyValue {
                        Button {
                            vm.insertInspectorItem(item)
                        } label: {
                            Image(systemName: "plus.circle")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(ScalarHoverButtonStyle(cornerRadius: 7))
                        .help("Insert into Sheet")
                    }

                    CopyFeedbackButton(
                        helpText: "Copy \(item.label)",
                        iconSize: 10.5,
                        buttonSize: 24,
                        cornerRadius: 7
                    ) {
                        vm.copyText(item.exact, label: item.label)
                    }
                }
                .opacity(isHovered && !isEmptyValue ? 1.0 : 0.0)
                .allowsHitTesting(isHovered && !isEmptyValue)
            }

            if isStability {
                stabilityBadge(for: item.exact)
            } else if isEmptyValue {
                Text("None")
                    .font(ScalarFont.body)
                    .foregroundStyle(ScalarBrand.inkTertiary)
                    .padding(.vertical, 2)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    MathFormulaView(
                        latex: item.latex.isEmpty ? item.exact : item.latex,
                        fontSize: CGFloat(max(13, vm.settings.mathFontSize - 2)),
                        color: .primary
                    )
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(.horizontal, ScalarSpace.m)
        .padding(.top, ScalarSpace.s)
        .padding(.bottom, ScalarSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(isHovered ? 0.03 : 0))
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.11)) {
                hoveredInspectorID = hovering ? item.id : (hoveredInspectorID == item.id ? nil : hoveredInspectorID)
            }
        }
    }

    private func stabilityBadge(for rawText: String) -> some View {
        let lower = rawText.lowercased()
        let tint: Color
        if lower.contains("unstable") {
            tint = .red
        } else if lower.contains("marginal") {
            tint = ScalarBrand.accentText
        } else {
            tint = .green
        }

        return HStack(spacing: 6) {
            Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
            Text(rawText)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(tint.opacity(colorScheme == .dark ? 0.16 : 0.12))
        )
        .overlay(
            Capsule()
                .strokeBorder(tint.opacity(0.28), lineWidth: 0.5)
                .allowsHitTesting(false)
        )
    }

    // MARK: - Resizable Plotter Pane (42pt Header + Clamped Drag Handle)

    private func plotResizeHandle(maxAllowedHeight: CGFloat) -> some View {
        let isActive = isHoveringPlotDivider || plotResizeStartHeight != nil

        return ZStack {
            HairlineDivider()
            Capsule()
                .fill(Color.primary.opacity(isActive ? 0.36 : 0.15))
                .frame(width: isActive ? 46 : 32, height: 3)
                .animation(.easeOut(duration: 0.14), value: isActive)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 12)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHoveringPlotDivider = hovering
            if hovering {
                NSCursor.resizeUpDown.set()
            } else if plotResizeStartHeight == nil {
                NSCursor.arrow.set()
            }
        }
        .onDisappear {
            if isHoveringPlotDivider || plotResizeStartHeight != nil {
                NSCursor.arrow.set()
            }
            isHoveringPlotDivider = false
            plotResizeStartHeight = nil
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if plotResizeStartHeight == nil {
                        plotResizeStartHeight = min(plotPaneHeight, maxAllowedHeight)
                    }
                    let base = plotResizeStartHeight ?? plotPaneHeight
                    let proposed = base - value.translation.height
                    let upperBound = min(Self.maxPlotHeight, maxAllowedHeight)
                    plotPaneHeight = min(max(proposed, Self.minPlotHeight), upperBound)
                }
                .onEnded { _ in
                    plotResizeStartHeight = nil
                    if !isHoveringPlotDivider {
                        NSCursor.arrow.set()
                    }
                }
        )
    }

    private var plotterPane: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                ScalarSegmentedControl(
                    selection: Binding<ScalarViewModel.PlotTab>(
                        get: { vm.selectedPlotTab },
                        set: { vm.selectPlotTab($0) }
                    ),
                    options: [(.cartesian, "2D"), (.bode, "Bode"), (.poleZero, "Pole-Zero")],
                    style: .glass,
                    height: 24
                )

                if !vm.activePlotLabel.isEmpty {
                    let showVarBadge: Bool = {
                        guard !vm.activePlotVar.isEmpty else { return false }
                        switch vm.selectedPlotTab {
                        case .cartesian:
                            return vm.activePlotVar != "x"
                        case .bode, .poleZero:
                            return vm.activePlotVar != "s"
                        }
                    }()
                    HStack(spacing: 6) {
                        Text(vm.activePlotLabel)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        if showVarBadge {
                            Text("vs \(vm.activePlotVar)")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))
                        }
                    }
                }

                if !vm.pinnedPlotLineIDs.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(ScalarBrand.accentText)
                        Text("\(vm.pinnedPlotLineIDs.count) pinned")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Button {
                            vm.clearPinnedPlotLines()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .help("Clear Pinned Overlays")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.055)))
                }

                Spacer(minLength: 8)

                if vm.isLoadingPlot {
                    ProgressView().controlSize(.mini)
                }

                if vm.selectedPlotTab != .poleZero {
                    Button {
                        seedRangePopoverFields()
                        showRangePopover.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.left.and.right")
                                .font(.system(size: 10, weight: .medium))
                            Text("Range")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(vm.hasCustomPlotRange ? glassInk : glassSecondaryInk)
                        .padding(.horizontal, ScalarSpace.m)
                        .frame(height: 28)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(vm.hasCustomPlotRange ? 0.10 : 0))
                        )
                    }
                    .buttonStyle(.plain)
                    .scalarGlassCapsule(interactive: true)
                    .help(vm.hasCustomPlotRange ? "Plot Range (custom)" : "Plot Range")
                    .popover(isPresented: $showRangePopover, arrowEdge: .top) {
                        plotRangePopover
                    }
                }
            }
            .padding(.horizontal, Self.outerMargin)
            .padding(.top, ScalarSpace.xs)
            .padding(.bottom, ScalarSpace.m)

            if let payload = vm.activePlotPayload {
                PlotCanvasView(
                    payload: payload,
                    compact: false,
                    plotKey: vm.activePlotKey,
                    onRangeChange: { minV, maxV in
                        vm.handlePlotRangeChange(minVal: minV, maxVal: maxV)
                    },
                    onCopyPNG: {
                        vm.copyPlotAsPNG(colorScheme: colorScheme)
                    }
                )
                .padding(.horizontal, Self.outerMargin)
                .padding(.bottom, ScalarSpace.m)
            } else if let err = vm.activePlotError, !err.isEmpty {
                VStack(spacing: ScalarSpace.m) {
                    ScalarEmptyState(
                        systemName: "chart.xyaxis.line",
                        title: "Can't Plot This",
                        message: err
                    )
                    .padding(.vertical, -ScalarSpace.l)
                    if vm.hasCustomPlotRange {
                        Button("Reset Range") {
                            vm.resetPlotRange()
                        }
                        .buttonStyle(ScalarButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScalarEmptyState(
                    systemName: "chart.xyaxis.line",
                    title: "Nothing to Plot",
                    message: "Select a line with a variable such as x, t or s."
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func seedRangePopoverFields() {
        switch vm.selectedPlotTab {
        case .cartesian:
            rangeMinText = formatRangeNumber(vm.customXMin ?? vm.currentXRange.0)
            rangeMaxText = formatRangeNumber(vm.customXMax ?? vm.currentXRange.1)
        case .bode:
            rangeMinText = formatRangeNumber(vm.customFMin ?? vm.currentFRange.0)
            rangeMaxText = formatRangeNumber(vm.customFMax ?? vm.currentFRange.1)
        case .poleZero:
            break
        }
    }

    private func formatRangeNumber(_ val: Double) -> String {
        if val == 0 { return "0" }
        if abs(val) >= 1e5 || abs(val) < 1e-3 {
            return String(format: "%.3g", val)
        }
        return String(format: "%.4g", val)
    }

    private var plotRangePopover: some View {
        let isBode = vm.selectedPlotTab == .bode
        return VStack(alignment: .leading, spacing: ScalarSpace.m) {
            Text(isBode ? "Frequency Range (Hz)" : "Range of \(vm.activePlotVar.isEmpty ? "x" : vm.activePlotVar)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ScalarBrand.ink)

            HStack(spacing: ScalarSpace.s) {
                VStack(alignment: .leading, spacing: ScalarSpace.xs) {
                    Text(isBode ? "From" : "Min")
                        .font(ScalarFont.meta)
                        .foregroundStyle(ScalarBrand.inkSecondary)
                    TextField(isBode ? "1" : "-10", text: $rangeMinText)
                        .font(.system(size: 12, design: .monospaced))
                        .focused($rangeMinFocused)
                        .scalarInputField(isFocused: rangeMinFocused)
                        .frame(width: 96)
                        .accessibilityLabel(isBode ? "Lowest frequency" : "Minimum")
                }

                VStack(alignment: .leading, spacing: ScalarSpace.xs) {
                    Text(isBode ? "To" : "Max")
                        .font(ScalarFont.meta)
                        .foregroundStyle(ScalarBrand.inkSecondary)
                    TextField(isBode ? "1e6" : "10", text: $rangeMaxText)
                        .font(.system(size: 12, design: .monospaced))
                        .focused($rangeMaxFocused)
                        .scalarInputField(isFocused: rangeMaxFocused)
                        .frame(width: 96)
                        .accessibilityLabel(isBode ? "Highest frequency" : "Maximum")
                }
            }

            HStack(spacing: ScalarSpace.s) {
                Button("Automatic") {
                    vm.resetPlotRange()
                    showRangePopover = false
                }
                .buttonStyle(ScalarButtonStyle())
                .help("Let Scalar choose the range")

                Spacer(minLength: ScalarSpace.s)

                Button("Apply") {
                    if let lo = Self.parseRangeNumber(rangeMinText),
                       let hi = Self.parseRangeNumber(rangeMaxText) {
                        vm.applyCustomPlotRange(minVal: lo, maxVal: hi)
                        showRangePopover = false
                    } else {
                        vm.showToast("Enter two numbers for the range (e.g. 10, 100k, 1M)")
                    }
                }
                .buttonStyle(ScalarProminentButtonStyle(size: .small))
                .keyboardShortcut(.return, modifiers: [])
            }
        }
        .padding(ScalarSpace.l)
    }

    /// Parses plain numbers, scientific notation (`1e6`), and SI-prefixed values (`10k`, `100n`, `1M`, `2.4G`).
    private static func parseRangeNumber(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let direct = Double(trimmed), direct.isFinite {
            return direct
        }
        let multipliers: [Character: Double] = [
            "f": 1e-15, "p": 1e-12, "n": 1e-9, "u": 1e-6, "µ": 1e-6, "μ": 1e-6,
            "m": 1e-3, "k": 1e3, "K": 1e3, "M": 1e6, "G": 1e9, "T": 1e12, "P": 1e15
        ]
        if let last = trimmed.last, let mult = multipliers[last] {
            let numPart = String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces)
            if let base = Double(numPart), base.isFinite {
                return base * mult
            }
        }
        return nil
    }

    // MARK: - Collapsible Searchable History Drawer (Uniform 44pt Header)

    private var sortedHistoryItems: [HistoryEntry] {
        vm.historyStore.search(historyQuery, pinnedFirst: true)
    }

    private var historyDrawer: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text("History")
                    .font(ScalarFont.paneTitle)
                    .foregroundStyle(ScalarBrand.inkSecondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
            }
            .padding(.horizontal, ScalarSpace.l)
            .frame(height: Self.sidebarHeaderHeight)

            HairlineDivider()

            ScalarSearchField(text: $historyQuery, prompt: "Search history")
                .padding(.horizontal, ScalarSpace.m)
                .padding(.top, ScalarSpace.m)
                .padding(.bottom, ScalarSpace.s)

            let items = sortedHistoryItems
            if items.isEmpty {
                Group {
                    if historyQuery.isEmpty {
                        ScalarEmptyState(
                            systemName: "clock.arrow.circlepath",
                            title: "No History Yet",
                            message: "Answers you calculate appear here. Click one to add it to the sheet."
                        )
                    } else {
                        ScalarEmptyState(
                            systemName: "text.magnifyingglass",
                            title: "No Matches",
                            message: "Nothing in your history matches “\(historyQuery)”."
                        )
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                ScrollView {
                    LazyVStack(spacing: ScalarSpace.xxs) {
                        ForEach(items) { entry in
                            historyRow(entry)
                        }
                    }
                    .padding(.horizontal, ScalarSpace.s)
                    .padding(.top, ScalarSpace.xs)
                    .padding(.bottom, ScalarSpace.l)
                }
            }

            if !vm.historyStore.entries.isEmpty {
                HairlineDivider()
                HStack {
                    Text("\(vm.historyStore.entries.count) \(vm.historyStore.entries.count == 1 ? "item" : "items")")
                        .font(ScalarFont.meta)
                        .monospacedDigit()
                        .foregroundStyle(ScalarBrand.inkTertiary)
                        .contentTransition(.numericText())
                    Spacer()
                    Button("Clear Unpinned") {
                        withAnimation(.easeOut(duration: 0.16)) {
                            vm.clearUnpinnedHistory()
                        }
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ScalarBrand.inkSecondary)
                    .buttonStyle(.plain)
                    .help("Remove every entry that isn't pinned")
                }
                .padding(.horizontal, ScalarSpace.l)
                .frame(height: Self.statusBarHeight)
            }
        }
        .background(sidebarSurface)
    }

    /// History over the sheet, when the window is too narrow to dock it beside the sheet.
    private var floatingHistory: some View {
        ZStack(alignment: .topLeading) {
            // A click on the sheet around it puts History away, as a popover would.
            Color.black.opacity(0.0001)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(springAnim) {
                        vm.showHistoryDrawer = false
                    }
                }

            historyDrawer
                .frame(width: Self.historyWidth)
                .frame(maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: ScalarRadius.pane, style: .continuous))
                .scalarGlass(
                    in: RoundedRectangle(cornerRadius: ScalarRadius.pane, style: .continuous),
                    tint: ScalarBrand.canvas.opacity(colorScheme == .dark ? 0.72 : 0.78)
                )
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.14), radius: 22, x: 0, y: 10)
                .padding(ScalarSpace.s)
        }
    }

    // MARK: - Command Palette (⌘K)

    private var commandPaletteOverlay: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(colorScheme == .dark ? 0.28 : 0.12)
                .contentShape(Rectangle())
                .onTapGesture {
                    vm.isCommandPaletteOpen = false
                }

            WorkbenchCommandPalette(commands: paletteCommands) {
                vm.isCommandPaletteOpen = false
            }
            .padding(.top, Self.toolbarHeight + ScalarSpace.xl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Every Workbench command, for the palette. The shortcuts match the menu bar.
    private var paletteCommands: [WorkbenchPaletteCommand] {
        let angleTitle = vm.settings.angleMode == .rad ? "Use Degrees" : "Use Radians"
        let imagTitle = vm.settings.imagUnit == .j ? "Write the Imaginary Unit as i" : "Write the Imaginary Unit as j"

        var commands: [WorkbenchPaletteCommand] = [
            WorkbenchPaletteCommand(id: "sheet.new", title: "New Sheet", systemImage: "plus.rectangle.on.rectangle", shortcut: "⌘T", keywords: "tab add") {
                withAnimation(springAnim) {
                    _ = vm.addSheet()
                }
            },
            WorkbenchPaletteCommand(id: "sheet.rename", title: "Rename Sheet…", systemImage: "pencil", keywords: "tab title") {
                vm.requestRenameActiveSheet()
            },
            WorkbenchPaletteCommand(id: "sheet.close", title: "Close Sheet", systemImage: "xmark.rectangle", keywords: "tab remove") {
                withAnimation(springAnim) {
                    vm.closeActiveSheet()
                }
            },
            WorkbenchPaletteCommand(id: "sheet.clear", title: "Clear Sheet", systemImage: "trash", keywords: "erase empty") {
                vm.clearActiveSheet()
            },
            WorkbenchPaletteCommand(id: "window.new", title: "New Window", systemImage: "macwindow.badge.plus", shortcut: "⌘N") {
                onNewWindow()
            },

            WorkbenchPaletteCommand(id: "line.inspect", title: "Inspect Line", systemImage: "sparkle.magnifyingglass", shortcut: "⌘I", keywords: "forms derivative roots") {
                withAnimation(springAnim) {
                    vm.inspectSelectedLine()
                }
            },
            WorkbenchPaletteCommand(id: "line.plot", title: "Plot Line", systemImage: "chart.xyaxis.line", shortcut: "⇧⌘P", keywords: "graph bode") {
                withAnimation(springAnim) {
                    vm.plotSelectedLine()
                }
            },
            WorkbenchPaletteCommand(id: "line.pin", title: "Pin Line to Plot Overlay", systemImage: "pin", keywords: "compare overlay unpin") {
                withAnimation(springAnim) {
                    vm.togglePinSelectedLine()
                }
            },
            WorkbenchPaletteCommand(id: "line.scrub", title: "Scrub Value", systemImage: "slider.horizontal.3", keywords: "slider parameter") {
                withAnimation(springAnim) {
                    vm.toggleScrubberForSelectedLine()
                }
            },
            WorkbenchPaletteCommand(id: "line.duplicate", title: "Duplicate Line", systemImage: "plus.square.on.square", shortcut: "⌘D", keywords: "copy") {
                vm.duplicateSelectedLine()
            },
            WorkbenchPaletteCommand(id: "line.up", title: "Move Line Up", systemImage: "arrow.up", shortcut: "⌥↑") {
                vm.moveSelectedLine(direction: -1)
            },
            WorkbenchPaletteCommand(id: "line.down", title: "Move Line Down", systemImage: "arrow.down", shortcut: "⌥↓") {
                vm.moveSelectedLine(direction: 1)
            },
            WorkbenchPaletteCommand(id: "line.delete", title: "Delete Line", systemImage: "delete.left", shortcut: "⌘⌫", keywords: "remove") {
                if let id = vm.selectedLineID {
                    _ = vm.deleteLine(id: id)
                }
            },
            WorkbenchPaletteCommand(id: "copy.result", title: "Copy Result", systemImage: "doc.on.doc", shortcut: "⌘C", keywords: "answer clipboard") {
                vm.copySelectedResult()
            },
            WorkbenchPaletteCommand(id: "copy.decimal", title: "Copy Decimal", systemImage: "number", shortcut: "⌥⌘C", keywords: "approximate clipboard") {
                vm.copySelectedDecimal()
            },
            WorkbenchPaletteCommand(id: "copy.latex", title: "Copy LaTeX", systemImage: "function", shortcut: "⇧⌘C", keywords: "tex clipboard") {
                vm.copySelectedLatex()
            },

            WorkbenchPaletteCommand(id: "view.history", title: vm.showHistoryDrawer ? "Hide History" : "Show History", systemImage: "sidebar.left", shortcut: "⌃⌘S", keywords: "toggle past") {
                withAnimation(springAnim) {
                    vm.showHistoryDrawer.toggle()
                }
            },
            WorkbenchPaletteCommand(id: "view.inspector", title: vm.showInspector ? "Hide Inspector" : "Show Inspector", systemImage: "sidebar.right", shortcut: "⌥⌘I", keywords: "toggle") {
                withAnimation(springAnim) {
                    vm.showInspector.toggle()
                }
            },
            WorkbenchPaletteCommand(id: "view.plotter", title: vm.showPlotPane ? "Hide Plotter" : "Show Plotter", systemImage: "chart.xyaxis.line", shortcut: "⌥⌘P", keywords: "toggle graph") {
                withAnimation(springAnim) {
                    vm.togglePlotPane()
                }
            },
            WorkbenchPaletteCommand(id: "mode.angle", title: angleTitle, systemImage: "angle", keywords: "rad deg angle mode") {
                vm.toggleAngleMode()
            },
            WorkbenchPaletteCommand(id: "mode.imag", title: imagTitle, systemImage: "i.circle", keywords: "complex imaginary unit") {
                vm.toggleImagUnit()
            },

            WorkbenchPaletteCommand(id: "export.markdown", title: "Copy Sheet as Markdown", systemImage: "doc.plaintext", keywords: "export") {
                vm.copySheetAsMarkdown()
            },
            WorkbenchPaletteCommand(id: "export.latex", title: "Copy Sheet as LaTeX", systemImage: "sum", keywords: "export tex") {
                vm.copySheetAsLatex()
            },
            WorkbenchPaletteCommand(id: "app.settings", title: "Settings…", systemImage: "gearshape", shortcut: "⌘,", keywords: "preferences") {
                onOpenSettings()
            }
        ]

        if vm.activePlotPayload != nil {
            commands.append(
                WorkbenchPaletteCommand(id: "export.png", title: "Copy Plot as PNG", systemImage: "photo", keywords: "export image") {
                    vm.copyPlotAsPNG(colorScheme: colorScheme)
                }
            )
        }

        // Examples to learn the syntax from: each one goes on a new line.
        let basics: [(String, String, String)] = [
            ("A value with a unit note", "R = 4.7k  # Ω", "variable assign si prefix note"),
            ("A function", "f(x) = sin(x)/x", "define"),
            ("A transfer function", "H(s) = 1/(1 + s*R*C)", "laplace filter bode"),
            ("Resistors in parallel", "4.7k || 10k", "parallel")
        ]
        for (index, basic) in basics.enumerated() {
            commands.append(
                WorkbenchPaletteCommand(id: "example.basic.\(index)", title: "Example: \(basic.0)", systemImage: "text.insert", detail: basic.1, keywords: "example syntax insert " + basic.2) {
                    vm.insertLineText(basic.1)
                }
            )
        }
        for entry in ScalarSyntaxGuide.entries {
            commands.append(
                WorkbenchPaletteCommand(id: "example.\(entry.keyword)", title: "Example: \(entry.summary)", systemImage: "text.insert", detail: entry.example, keywords: "example syntax insert " + entry.keyword) {
                    vm.insertLineText(entry.example)
                }
            )
        }
        return commands
    }

    private func historyRow(_ entry: HistoryEntry) -> some View {
        let isHovered = hoveredHistoryID == entry.id

        return HStack(alignment: .center, spacing: 6) {
            Button {
                vm.insertHistoryEntry(entry)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        if entry.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(ScalarBrand.accentText)
                        }
                        Text(entry.input)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(ScalarBrand.ink)
                            .lineLimit(1)
                    }
                    Text(entry.numeric ?? entry.exact)
                        .font(ScalarFont.caption)
                        .monospacedDigit()
                        .foregroundStyle(ScalarBrand.inkSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeOut(duration: 0.14)) {
                    vm.historyStore.togglePin(id: entry.id)
                }
            } label: {
                Image(systemName: entry.isPinned ? "pin.slash" : "pin")
                    .font(.system(size: 10.5))
                    .foregroundStyle(entry.isPinned ? ScalarBrand.accentText : Color.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(ScalarHoverButtonStyle(cornerRadius: 6))
            .opacity(isHovered ? 1.0 : 0.0)
            .allowsHitTesting(isHovered)
            .help(entry.isPinned ? "Unpin" : "Pin to Top")
        }
        .padding(.horizontal, ScalarSpace.s + 2)
        .padding(.vertical, ScalarSpace.s)
        .background(
            RoundedRectangle(cornerRadius: ScalarRadius.row, style: .continuous)
                .fill(
                    isHovered
                        ? Color.primary.opacity(0.05)
                        : (entry.isPinned ? Color.primary.opacity(colorScheme == .dark ? 0.035 : 0.025) : Color.clear)
                )
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.11)) {
                hoveredHistoryID = hovering ? entry.id : (hoveredHistoryID == entry.id ? nil : hoveredHistoryID)
            }
        }
        .contextMenu {
            Button("Insert into Scratchpad") {
                vm.insertHistoryEntry(entry)
            }
            Button(entry.isPinned ? "Unpin" : "Pin to Top") {
                vm.historyStore.togglePin(id: entry.id)
            }
            Button("Copy Result") {
                vm.copyText(entry.exact, label: "Result")
            }
            Divider()
            Button("Delete", role: .destructive) {
                vm.deleteHistoryEntry(id: entry.id)
            }
        }
    }

    // MARK: - Floating Toast Pill & Silent Keyboard Shortcuts

    private func floatingToastPill(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(ScalarBrand.accentText)
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary.opacity(0.92))
        }
        .padding(.horizontal, 14)
        .frame(height: 32)
        .scalarGlassCapsule(interactive: false)
    }

    private var silentKeyboardShortcuts: some View {
        Group {
            Button("") { onNewWindow() }
                .keyboardShortcut("n", modifiers: .command)
            Button("") { onOpenSettings() }
                .keyboardShortcut(",", modifiers: .command)
            Button("") {
                withAnimation(springAnim) {
                    _ = vm.addSheet()
                }
            }
            .keyboardShortcut("t", modifiers: .command)
            Button("") { showExportPopover.toggle() }
                .keyboardShortcut("e", modifiers: .command)
            Button("") { vm.isCommandPaletteOpen.toggle() }
                .keyboardShortcut("k", modifiers: .command)
            // ⌘C copies the text you've selected; with nothing selected it copies the selected
            // line's answer, as in the Quick Bar.
            Button("") {
                if FieldEditorBridge.hasSelection || (FieldEditorBridge.activeEditor != nil && focusedLineID == nil) {
                    FieldEditorBridge.send(#selector(NSText.copy(_:)))
                } else {
                    vm.copySelectedResult()
                }
            }
            .keyboardShortcut("c", modifiers: .command)
            // ⌘⌫ keeps its macOS meaning (delete to the start of the line) in any field being
            // edited: a line with text, the History search, a tab title. On an empty line, or with
            // no field being edited, it deletes the line. Undo with ⌘Z.
            Button("") {
                if FieldEditorBridge.activeEditor != nil && (focusedLineID == nil || FieldEditorBridge.hasText) {
                    FieldEditorBridge.send(#selector(NSResponder.deleteToBeginningOfLine(_:)))
                    return
                }
                if let targetID = focusedLineID ?? vm.selectedLineID {
                    if let nextFocus = vm.deleteLine(id: targetID) {
                        DispatchQueue.main.async {
                            focusedLineID = nextFocus
                        }
                    }
                }
            }
            .keyboardShortcut(.delete, modifiers: .command)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}

// MARK: - Line Answer Display

/// What a line's answer shows first, and the other form beside it in a smaller, quieter size.
private struct RowAnswerDisplay {
    enum Part {
        case latex(String)
        case text(String)
    }

    var primary: Part
    /// The decimal under an exact answer, or the exact form under a decimal one.
    var secondary: Part?
    /// `≈` before a decimal, `=` before an exact form.
    var secondaryPrefix: String = "≈"

    @MainActor
    init(line: ScratchpadLine, decimalFirst: Bool) {
        let latex = line.lastLatex.flatMap { $0.isEmpty ? nil : $0 }
        let exact = line.lastExact.flatMap { $0.isEmpty ? nil : $0 }
        let decimal = line.lastNumeric.flatMap { ($0.isEmpty || $0 == exact) ? nil : $0 }
        let exactPart: Part = latex.map { Part.latex($0) } ?? .text(exact ?? "")
        let isNumber = line.lastKind.map { [ResultKind.number, .integer, .complex].contains($0) } ?? false

        if decimalFirst, isNumber, let decimal {
            // A number reads best as a number: 338.6 first, then = 1/(2π·…) for those who want it.
            primary = .latex(ScalarViewModel.numericDisplayLatex(decimal))
            secondary = exactPart
            secondaryPrefix = "="
        } else {
            primary = exactPart
            secondary = decimal.map { Part.text($0) }
            secondaryPrefix = "≈"
        }
    }
}

// MARK: - Settled Reveal

/// Shows its content once `key` has stopped changing for `delay` seconds (at once when `delay`
/// is zero). A line's problem waits until you pause typing instead of flashing on every key.
private struct SettledReveal<Content: View>: View {
    let key: String
    let delay: Double
    @ViewBuilder let content: () -> Content

    @State private var isShown: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isShown {
                content()
                    .transition(.opacity)
            }
        }
        .task(id: key) {
            guard delay > 0 else {
                isShown = true
                return
            }
            isShown = false
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.16)) {
                isShown = true
            }
        }
    }
}
