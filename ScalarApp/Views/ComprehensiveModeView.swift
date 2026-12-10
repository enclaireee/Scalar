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
    @State private var resizeCursorPushed: Bool = false

    // Popover states
    @State private var showRangePopover: Bool = false
    @State private var rangeMinText: String = ""
    @State private var rangeMaxText: String = ""
    @State private var showExportPopover: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let toolbarHeight: CGFloat = 52
    private static let trafficLightClearance: CGFloat = 94
    private static let outerMargin: CGFloat = 16
    private static let toolbarIslandHeight: CGFloat = 30
    private static let sidebarHeaderHeight: CGFloat = 44
    private static let historyWidth: CGFloat = 248
    private static let inspectorWidth: CGFloat = 288
    private static let statusBarHeight: CGFloat = 30
    private static let minPlotHeight: CGFloat = 160
    private static let maxPlotHeight: CGFloat = 480

    private var springAnim: Animation {
        reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.28, dampingFraction: 0.88)
    }

    private var canvasBackground: Color {
        colorScheme == .dark
            ? Color(red: 0.112, green: 0.118, blue: 0.132).opacity(0.93)
            : Color(red: 0.976, green: 0.979, blue: 0.986).opacity(0.96)
    }

    private var sidebarSurface: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.032 : 0.025)
    }

    private var cardSurface: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.042 : 0.030)
    }

    private var cardBorder: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.085 : 0.075)
    }

    private var glassInk: Color {
        colorScheme == .dark ? Color.white.opacity(0.92) : Color.black.opacity(0.84)
    }

    private var glassSecondaryInk: Color {
        colorScheme == .dark ? Color.white.opacity(0.68) : Color.black.opacity(0.58)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                workbenchToolbar
                HairlineDivider()

                GeometryReader { geo in
                    let leftWidth: CGFloat = vm.showHistoryDrawer ? (Self.historyWidth + 0.5) : 0
                    let rightWidth: CGFloat = vm.showInspector ? (Self.inspectorWidth + 0.5) : 0
                    let centerWidth = max(320, geo.size.width - leftWidth - rightWidth)
                    let maxAllowedPlot = max(Self.minPlotHeight, geo.size.height * 0.58)
                    let clampedPlotHeight = min(plotPaneHeight, maxAllowedPlot)

                    HStack(spacing: 0) {
                        if vm.showHistoryDrawer {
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
                            scratchpadArea(centerWidth: centerWidth)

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
            .background(canvasBackground)

            // Floating Toast Pill (lifted cleanly above the 28pt bottom status bar)
            if let toast = vm.toastMessage {
                floatingToastPill(toast)
                    .padding(.trailing, 20)
                    .padding(.bottom, Self.statusBarHeight + 14)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                    .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .animation(springAnim, value: vm.toastMessage)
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
    }

    // MARK: - Unified 52pt Native Window Toolbar

    private var workbenchToolbar: some View {
        ScalarGlassContainer(spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                // Left: History drawer toggle
                Button {
                    withAnimation(springAnim) {
                        vm.showHistoryDrawer.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(vm.showHistoryDrawer ? Color.accentColor : glassInk)
                        .frame(width: Self.toolbarIslandHeight, height: Self.toolbarIslandHeight)
                }
                .buttonStyle(.plain)
                .scalarGlassCircle(
                    interactive: true,
                    tint: vm.showHistoryDrawer ? Color.accentColor.opacity(0.24) : nil
                )
                .help("Toggle History")
                .fixedSize()

                // Hug-content Sheet Tabs + `+` (falls back to horizontal ScrollView with trailing fade on overflow)
                HStack(spacing: 6) {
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
                    .frame(height: Self.toolbarIslandHeight + 2)

                    Button {
                        withAnimation(springAnim) {
                            _ = vm.addSheet()
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(glassInk)
                            .frame(width: Self.toolbarIslandHeight, height: Self.toolbarIslandHeight)
                    }
                    .buttonStyle(.plain)
                    .scalarGlassCircle(interactive: true)
                    .help("New Sheet (⌘T)")
                    .fixedSize()
                }

                // Draggable empty space (backed by WindowDragArea)
                Spacer(minLength: 12)

                // Right Liquid Glass cluster: RAD/j + Plotter / Inspector / Export / Settings
                HStack(spacing: 8) {
                    HStack(spacing: 0) {
                        Button {
                            vm.toggleAngleMode()
                        } label: {
                            Text(vm.settings.angleMode.displayName)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(glassInk)
                                .padding(.horizontal, 10)
                                .frame(height: Self.toolbarIslandHeight)
                        }
                        .buttonStyle(.plain)
                        .help("Toggle Radians / Degrees")

                        HairlineDivider(axis: .vertical)
                            .frame(height: 12)

                        Button {
                            vm.toggleImagUnit()
                        } label: {
                            Text(vm.settings.imagUnit.displayName)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(glassInk)
                                .padding(.horizontal, 10)
                                .frame(height: Self.toolbarIslandHeight)
                        }
                        .buttonStyle(.plain)
                        .help("Toggle Imaginary Unit (j / i)")
                    }
                    .scalarGlassCapsule(interactive: true)

                    HStack(spacing: 2) {
                        glassToolbarIconButton(
                            systemImage: "chart.xyaxis.line",
                            isActive: vm.showPlotPane,
                            help: "Toggle Plotter"
                        ) {
                            withAnimation(springAnim) {
                                vm.showPlotPane.toggle()
                                if vm.showPlotPane {
                                    vm.refreshActivePlot(resetKey: false)
                                }
                            }
                        }

                        glassToolbarIconButton(
                            systemImage: "sidebar.right",
                            isActive: vm.showInspector,
                            help: "Toggle Inspector"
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
                            help: "Export & Actions (⌘E)"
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
        HStack(spacing: 6) {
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
                    .foregroundStyle(isActive ? glassInk : glassSecondaryInk)
                    .lineLimit(1)
                    .onTapGesture(count: 2) {
                        beginTabRename(sheet)
                    }
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.14)) {
                            vm.selectSheet(id: sheet.id)
                        }
                    }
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
                .buttonStyle(.plain)
                .help("Close Sheet")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, showClose ? 8 : 12)
        .frame(height: Self.toolbarIslandHeight)
        .scalarGlassCapsule(
            interactive: true,
            tint: isActive ? Color.accentColor.opacity(colorScheme == .dark ? 0.28 : 0.18) : nil
        )
        .contentShape(Capsule())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.11)) {
                hoveredTabID = hovering ? sheet.id : (hoveredTabID == sheet.id ? nil : hoveredTabID)
            }
        }
        .contextMenu {
            Button("Rename Sheet") {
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

    private func glassToolbarIconButton(systemImage: String, isActive: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isActive ? Color.accentColor : glassInk)
                .frame(width: 28, height: 24)
                .background(
                    Capsule()
                        .fill(isActive ? Color.accentColor.opacity(0.18) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Editorial Scratchpad Canvas

    private func scratchpadArea(centerWidth: CGFloat) -> some View {
        let answerMaxWidth = min(340, max(160, centerWidth * 0.46))

        return Group {
            if let sheet = vm.activeSheet {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(Array(sheet.lines.enumerated()), id: \.element.id) { index, line in
                                scratchpadRow(
                                    index: index,
                                    line: line,
                                    totalLines: sheet.lines.count,
                                    answerMaxWidth: answerMaxWidth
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
                        if let id = newID {
                            withAnimation(.easeOut(duration: 0.14)) {
                                proxy.scrollTo(id, anchor: .center)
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
        totalLines: Int,
        answerMaxWidth: CGFloat
    ) -> some View {
        let isSelected = vm.selectedLineID == line.id
        let isHovered = hoveredRowID == line.id
        let trimmed = line.input.trimmingCharacters(in: .whitespaces)
        let isHeading = trimmed.hasPrefix("#")
        let isSlashComment = trimmed.hasPrefix("//") && !vm.settings.allowDoubleSlashParallel
        let isComment = isHeading || isSlashComment
        let hasResult = (line.lastLatex?.isEmpty == false) || (line.lastExact?.isEmpty == false)
        let scrubSpec = vm.parameterScrubSpec(for: line)
        let isScrubberOpen = scrubSpec != nil && vm.openScrubberLineIDs.contains(line.id)
        let isPinnedOverlay = vm.isLinePinnedForPlot(line.id)
        let showActions = !trimmed.isEmpty && !isComment && (isHovered || isSelected || isScrubberOpen || isPinnedOverlay)

        return VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                // Whisper-quiet line number (with subtle pin indicator when pinned to plot overlay)
                HStack(spacing: 3) {
                    if isPinnedOverlay {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 5, height: 5)
                    }
                    Text("\(index + 1)")
                        .font(.system(size: 11, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? Color.accentColor.opacity(0.85) : Color.secondary.opacity(0.35))
                }
                .frame(width: 24, alignment: .trailing)
                .offset(y: 0.5)

                // Expression input with full keyboard navigation & editing flow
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
                    if press.modifiers.isEmpty || press.modifiers == .command {
                        if let adjacent = vm.focusAdjacentLine(from: line.id, offset: delta) {
                            focusedLineID = adjacent
                        }
                        return .handled
                    }
                    return .ignored
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 8)

                // Right-aligned live answer + quiet secondary chips + compact hover actions
                HStack(alignment: .center, spacing: 12) {
                    if let err = line.lastError, !err.isEmpty {
                        Text(err)
                            .font(.system(size: 12))
                            .foregroundStyle(.orange.opacity(0.9))
                            .lineLimit(1)
                            .frame(maxWidth: answerMaxWidth, alignment: .trailing)
                    } else if let latex = line.lastLatex, !latex.isEmpty {
                        let answerContent = HStack(alignment: .center, spacing: 8) {
                            MathFormulaView(
                                latex: latex,
                                fontSize: CGFloat(max(14, vm.settings.mathFontSize - 2)),
                                color: .primary.opacity(0.94)
                            )
                            if let numeric = line.lastNumeric, !numeric.isEmpty, numeric != line.lastExact {
                                Text("≈ \(numeric)")
                                    .font(.system(size: 12.5, weight: .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .contentTransition(.numericText())
                                    .fixedSize()
                            }
                            rowSecondaryChip(for: line)
                        }

                        ViewThatFits(in: .horizontal) {
                            answerContent
                                .fixedSize()
                            ScrollView(.horizontal, showsIndicators: false) {
                                answerContent
                            }
                        }
                        .frame(maxWidth: answerMaxWidth, alignment: .trailing)
                    } else if let exact = line.lastExact, !exact.isEmpty {
                        HStack(alignment: .center, spacing: 8) {
                            Text(exact)
                                .font(.system(size: 14.5, weight: .regular))
                                .monospacedDigit()
                                .foregroundStyle(.primary.opacity(0.94))
                                .lineLimit(1)
                                .contentTransition(.numericText())
                            rowSecondaryChip(for: line)
                        }
                        .frame(maxWidth: answerMaxWidth, alignment: .trailing)
                    }

                    // Dynamic compact hover action slot (no rigid 78pt empty reservation)
                    HStack(spacing: 4) {
                        if scrubSpec != nil {
                            Button {
                                withAnimation(springAnim) {
                                    vm.toggleScrubber(for: line)
                                }
                            } label: {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(isScrubberOpen ? Color.accentColor : Color.secondary)
                                    .frame(width: 24, height: 24)
                            }
                            .buttonStyle(ScalarHoverButtonStyle(cornerRadius: 7, isActive: isScrubberOpen, accentTint: true))
                            .help("Toggle Interactive Parameter Scrubber")
                        }

                        if hasResult {
                            CopyFeedbackButton(
                                helpText: "Copy Result",
                                iconSize: 11,
                                buttonSize: 24,
                                cornerRadius: 7
                            ) {
                                vm.copyText(line.lastExact ?? line.lastNumeric ?? "", label: "Result")
                            }
                        }

                        Button {
                            withAnimation(springAnim) {
                                vm.showInspector = true
                            }
                            vm.selectLineForInspection(line, openInspector: true)
                        } label: {
                            Image(systemName: "sparkle.magnifyingglass")
                                .font(.system(size: 11))
                                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(ScalarHoverButtonStyle(cornerRadius: 7))
                        .help("Inspect Alternate Forms & Plot")
                    }
                    .fixedSize()
                    .opacity(showActions ? 1.0 : 0.0)
                    .allowsHitTesting(showActions)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, isHeading ? 8 : 10)
            .frame(minHeight: isHeading ? 36 : 42)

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
                    isSelected
                        ? Color.accentColor.opacity(colorScheme == .dark ? 0.11 : 0.075)
                        : (isHovered ? Color.primary.opacity(0.04) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isSelected
                        ? Color.accentColor.opacity(colorScheme == .dark ? 0.32 : 0.26)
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
            if !isComment && !trimmed.isEmpty {
                vm.selectLineForInspection(line)
            }
        }
        .contextMenu {
            if hasResult {
                Button("Copy Result") {
                    vm.copyText(line.lastExact ?? line.lastNumeric ?? "", label: "Result")
                }
                Button("Copy LaTeX") {
                    vm.copyText(line.lastLatex ?? line.lastExact ?? "", label: "LaTeX")
                }
                Divider()
            }

            if !isComment && !trimmed.isEmpty {
                Button("Inspect") {
                    withAnimation(springAnim) {
                        vm.showInspector = true
                    }
                    vm.selectLineForInspection(line, openInspector: true)
                }
                Button("Plot") {
                    withAnimation(springAnim) {
                        vm.showPlotPane = true
                    }
                    vm.plotLine(line)
                }
                Button(isPinnedOverlay ? "Unpin from Plot Overlay" : "Pin to Plot Overlay") {
                    withAnimation(springAnim) {
                        vm.togglePinLineForPlot(line.id)
                    }
                }
                if scrubSpec != nil {
                    Button(isScrubberOpen ? "Hide Parameter Scrubber" : "Scrub Parameter") {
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
                Button("Move Up (⌥↑)") {
                    vm.moveLine(id: line.id, direction: -1)
                }
            }
            if index < totalLines - 1 {
                Button("Move Down (⌥↓)") {
                    vm.moveLine(id: line.id, direction: 1)
                }
            }
            Divider()
            Button("Delete Line (⌘⌫)", role: .destructive) {
                _ = vm.deleteLine(id: line.id)
            }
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
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(cardBorder, lineWidth: 0.5)
                .allowsHitTesting(false)
        )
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

        return HStack(spacing: 12) {
            Text(leftSummary)
                .font(.system(size: 10.5, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(.tertiary)

            Spacer()

            HStack(spacing: 8) {
                Text("\(vm.settings.numberFormat.displayName) · \(vm.settings.decimalPrecision) sig figs")
                    .font(.system(size: 10.5, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)

                Text("·")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.quaternary)

                Text("↩ New Line  ·  ⌘⌫ Delete")
                    .font(.system(size: 10.5, weight: .regular))
                    .foregroundStyle(.quaternary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 2)
        .frame(height: Self.statusBarHeight)
        .background(Color.primary.opacity(colorScheme == .dark ? 0.018 : 0.014))
    }

    // MARK: - Actionable Result Inspector Sidebar (Uniform 44pt Header + Elevated Cards)

    private var inspectorSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text("Inspector")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if vm.isLoadingInspector {
                    ProgressView().controlSize(.mini)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: Self.sidebarHeaderHeight)

            HairlineDivider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Collapsible Variables & Functions bordered card
                    if !vm.activeBindings.isEmpty {
                        variablesAndFunctionsCard
                    }

                    // Alternate forms, derivatives, poles/zeros, stability, etc.
                    if vm.inspectorItems.isEmpty && !vm.isLoadingInspector {
                        VStack(spacing: 8) {
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.system(size: 18, weight: .light))
                                .foregroundStyle(.tertiary)
                            Text("Select a line to inspect alternate forms, derivatives, roots, and transfer functions.")
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 32)
                        .frame(maxWidth: .infinity)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(vm.inspectorItems) { item in
                                inspectorCard(item)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 20)
            }
        }
        .background(sidebarSurface)
    }

    private var variablesAndFunctionsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(springAnim) {
                    isBindingsExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isBindingsExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .frame(width: 12)
                    Text("Variables & Functions")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(vm.activeBindings.count)")
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isBindingsExpanded {
                HairlineDivider(inset: 10)
                VStack(spacing: 0) {
                    ForEach(Array(vm.activeBindings.enumerated()), id: \.element.id) { idx, binding in
                        bindingRow(binding)
                        if idx < vm.activeBindings.count - 1 {
                            HairlineDivider(inset: 10)
                        }
                    }
                }
                .padding(.vertical, 4)
                .transition(.opacity)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(cardBorder, lineWidth: 0.5)
                .allowsHitTesting(false)
        )
    }

    private func bindingRow(_ binding: SheetBindingItem) -> some View {
        let isHovered = hoveredBindingID == binding.id
        return HStack(spacing: 8) {
            Text(binding.isFunction ? "fn" : "var")
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(binding.isFunction ? Color.indigo : Color.accentColor)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill((binding.isFunction ? Color.indigo : Color.accentColor).opacity(0.13))
                )

            Text(binding.name)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(.primary.opacity(0.92))
                .lineLimit(1)

            Spacer(minLength: 4)

            Text(binding.displayValue)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.secondary)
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
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isHovered ? Color.primary.opacity(0.055) : Color.clear)
                .padding(.horizontal, 4)
        )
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

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 4) {
                Text(item.label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()

                HStack(spacing: 2) {
                    if !isStability {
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
                .opacity(isHovered ? 1.0 : 0.0)
                .allowsHitTesting(isHovered)
            }

            if isStability {
                stabilityBadge(for: item.exact)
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
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHovered ? Color.primary.opacity(colorScheme == .dark ? 0.062 : 0.048) : cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(cardBorder, lineWidth: 0.5)
                .allowsHitTesting(false)
        )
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
            tint = .orange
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
            if hovering && !resizeCursorPushed {
                NSCursor.resizeUpDown.push()
                resizeCursorPushed = true
            } else if !hovering && resizeCursorPushed {
                NSCursor.pop()
                resizeCursorPushed = false
            }
        }
        .onDisappear {
            if resizeCursorPushed {
                NSCursor.pop()
                resizeCursorPushed = false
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
                }
        )
    }

    private var plotterPane: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                ScalarGlassContainer(spacing: 4) {
                    HStack(spacing: 2) {
                        plotModePill("2D", tab: .cartesian)
                        plotModePill("Bode", tab: .bode)
                        plotModePill("Pole-Zero", tab: .poleZero)
                    }
                    .padding(.horizontal, 3)
                    .frame(height: Self.toolbarIslandHeight)
                    .scalarGlassCapsule(interactive: true)
                }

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
                            .foregroundStyle(Color.accentColor)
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
                    .background(Capsule().fill(Color.accentColor.opacity(0.10)))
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
                        .foregroundStyle(vm.hasCustomPlotRange ? Color.accentColor : glassSecondaryInk)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                    }
                    .buttonStyle(.plain)
                    .scalarGlassCapsule(
                        interactive: true,
                        tint: vm.hasCustomPlotRange ? Color.accentColor.opacity(0.18) : nil
                    )
                    .help("Configure Plot Range")
                    .popover(isPresented: $showRangePopover, arrowEdge: .top) {
                        plotRangePopover
                    }
                }
            }
            .padding(.horizontal, Self.outerMargin)
            .padding(.top, 4)
            .padding(.bottom, 10)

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
                .padding(.bottom, 12)
            } else if let err = vm.activePlotError, !err.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.system(size: 18, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                    if vm.hasCustomPlotRange {
                        Button("Auto Reset Range") {
                            vm.resetPlotRange()
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                    }
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("Select an expression with a variable (such as x, t, or s) to plot.")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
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
        return VStack(alignment: .leading, spacing: 10) {
            Text(isBode ? "Frequency Range (Hz)" : "Domain Range (\(vm.activePlotVar.isEmpty ? "x" : vm.activePlotVar))")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(isBode ? "fMin" : "Min")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                    TextField(isBode ? "1" : "-10", text: $rangeMinText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 94)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(isBode ? "fMax" : "Max")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                    TextField(isBode ? "1e6" : "10", text: $rangeMaxText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 94)
                }
            }

            HStack {
                Button("Auto Reset") {
                    vm.resetPlotRange()
                    showRangePopover = false
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)

                Spacer()

                Button("Apply") {
                    if let lo = Double(rangeMinText.trimmingCharacters(in: .whitespaces)),
                       let hi = Double(rangeMaxText.trimmingCharacters(in: .whitespaces)) {
                        vm.applyCustomPlotRange(minVal: lo, maxVal: hi)
                        showRangePopover = false
                    } else {
                        vm.showToast("Enter valid numeric bounds")
                    }
                }
                .font(.system(size: 11.5, weight: .semibold))
                .keyboardShortcut(.return, modifiers: [])
            }
        }
        .padding(12)
    }

    private func plotModePill(_ title: String, tab: ScalarViewModel.PlotTab) -> some View {
        let isSelected = vm.selectedPlotTab == tab
        return Button {
            withAnimation(.snappy(duration: 0.18, extraBounce: 0.0)) {
                vm.selectPlotTab(tab)
            }
        } label: {
            Text(title)
                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Color.accentColor : glassSecondaryInk)
                .padding(.horizontal, 12)
                .frame(height: 24)
                .background(
                    Capsule()
                        .fill(isSelected ? Color.accentColor.opacity(colorScheme == .dark ? 0.26 : 0.16) : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Collapsible Searchable History Drawer (Uniform 44pt Header)

    private var sortedHistoryItems: [HistoryEntry] {
        vm.historyStore.search(historyQuery, pinnedFirst: true)
    }

    private var historyDrawer: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text("History")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !vm.historyStore.entries.isEmpty {
                    Text("\(vm.historyStore.entries.count)")
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .contentTransition(.numericText())
                }
            }
            .padding(.horizontal, 14)
            .frame(height: Self.sidebarHeaderHeight)

            HairlineDivider()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                TextField("Search history", text: $historyQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !historyQuery.isEmpty {
                    Button {
                        historyQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.065 : 0.05))
            )
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)

            let items = sortedHistoryItems
            if items.isEmpty {
                Text(historyQuery.isEmpty ? "No history yet" : "No matches")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(items) { entry in
                            historyRow(entry)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    .padding(.bottom, 16)
                }
            }

            if !vm.historyStore.entries.isEmpty {
                HairlineDivider()
                HStack {
                    Text("\(vm.historyStore.entries.count) items")
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .contentTransition(.numericText())
                    Spacer()
                    Button("Clear Unpinned") {
                        vm.historyStore.clearUnpinned()
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 2)
                .frame(height: Self.statusBarHeight)
            }
        }
        .background(sidebarSurface)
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
                                .foregroundStyle(.orange)
                        }
                        Text(entry.input)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(.primary.opacity(0.92))
                            .lineLimit(1)
                    }
                    Text(entry.numeric ?? entry.exact)
                        .font(.system(size: 11.5, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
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
                    .foregroundStyle(entry.isPinned ? .orange : .secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(ScalarHoverButtonStyle(cornerRadius: 6))
            .opacity(isHovered ? 1.0 : 0.0)
            .allowsHitTesting(isHovered)
            .help(entry.isPinned ? "Unpin" : "Pin to Top")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    isHovered
                        ? Color.primary.opacity(0.06)
                        : (entry.isPinned ? Color.orange.opacity(colorScheme == .dark ? 0.06 : 0.045) : Color.clear)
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
                vm.historyStore.delete(id: entry.id)
            }
        }
    }

    // MARK: - Floating Toast Pill & Silent Keyboard Shortcuts

    private func floatingToastPill(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.green)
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
            Button("") {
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
    }
}
