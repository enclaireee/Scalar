import SwiftUI
import ScalarCore

/// Serene, high-legibility native Apple Workbench (~980x640 resizable).
/// Styled like Safari / Notes / Music on macOS 26/27: calm, effortlessly readable native
/// editing canvas paired with floating Apple Liquid Glass toolbar islands and plot overlays.
struct ComprehensiveModeView: View {
    @Bindable var vm: ScalarViewModel
    var onCollapse: () -> Void
    var onOpenSettings: () -> Void

    @State private var historyQuery: String = ""
    @State private var editingTabID: UUID? = nil
    @State private var editingTabTitle: String = ""
    @State private var hoveredTabID: UUID? = nil
    @State private var hoveredRowID: UUID? = nil
    @State private var hoveredInspectorID: String? = nil
    @State private var hoveredHistoryID: UUID? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let outerMargin: CGFloat = 16
    private static let toolbarIslandHeight: CGFloat = 30
    private static let sidebarHeaderHeight: CGFloat = 48

    private var paneAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.14) : .smooth(duration: 0.22)
    }

    private var canvasBackground: Color {
        colorScheme == .dark
            ? Color(red: 0.115, green: 0.12, blue: 0.135).opacity(0.90)
            : Color(red: 0.975, green: 0.978, blue: 0.985).opacity(0.93)
    }

    private var sidebarTint: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.035)
            : Color.black.opacity(0.025)
    }

    private var glassInk: Color {
        colorScheme == .dark ? Color.white.opacity(0.92) : Color.black.opacity(0.84)
    }

    private var glassSecondaryInk: Color {
        colorScheme == .dark ? Color.white.opacity(0.68) : Color.black.opacity(0.58)
    }

    var body: some View {
        VStack(spacing: 0) {
            workbenchToolbar
            HairlineDivider()

            HStack(spacing: 0) {
                if vm.showHistoryDrawer {
                    HStack(spacing: 0) {
                        historyDrawer
                            .frame(width: 240)
                        HairlineDivider(axis: .vertical)
                    }
                    .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
                }

                // Center: Spacious Soulver-meets-Apple-Notes Scratchpad + Optional Plotter
                VStack(spacing: 0) {
                    scratchpadArea
                    if vm.showPlotPane {
                        VStack(spacing: 0) {
                            HairlineDivider()
                            plotterPane
                                .frame(height: 248)
                        }
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .clipped()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if vm.showInspector {
                    HStack(spacing: 0) {
                        HairlineDivider(axis: .vertical)
                        inspectorSidebar
                            .frame(width: 268)
                    }
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }
            }
            .clipped()
        }
        .background(canvasBackground)
        .clipShape(RoundedRectangle(cornerRadius: FloatingPanelController.expandedCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FloatingPanelController.expandedCornerRadius, style: .continuous)
                .strokeBorder(
                    colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.09),
                    lineWidth: 0.5
                )
                .allowsHitTesting(false)
        )
        .background(
            Group {
                Button("") { onCollapse() }
                    .keyboardShortcut(.return, modifiers: .command)
                Button("") { onOpenSettings() }
                    .keyboardShortcut(",", modifiers: .command)
                Button("") {
                    _ = vm.scratchpadStore.addSheet()
                    vm.evaluateActiveSheet()
                }
                .keyboardShortcut("t", modifiers: .command)
            }
            .opacity(0)
            .frame(width: 0, height: 0)
        )
    }

    // MARK: - Floating Apple Liquid Glass Workbench Toolbar Islands

    private var workbenchToolbar: some View {
        ScalarGlassContainer(spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                // Left Liquid Glass island: Quick Mode collapse pill + History drawer toggle
                HStack(spacing: 8) {
                    Button {
                        onCollapse()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("Quick")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(glassInk)
                        .padding(.horizontal, 12)
                        .frame(height: Self.toolbarIslandHeight)
                    }
                    .buttonStyle(.plain)
                    .scalarGlassCapsule(interactive: true)
                    .help("Collapse to Quick Mode (⌘↩)")

                    Button {
                        withAnimation(paneAnimation) {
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
                }

                // Center Liquid Glass sheet tab pill cluster
                HStack(spacing: 6) {
                    ForEach(vm.scratchpadStore.sheets) { sheet in
                        sheetTabItem(sheet)
                    }

                    Button {
                        _ = vm.scratchpadStore.addSheet()
                        vm.evaluateActiveSheet()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(glassInk)
                            .frame(width: Self.toolbarIslandHeight, height: Self.toolbarIslandHeight)
                    }
                    .buttonStyle(.plain)
                    .scalarGlassCircle(interactive: true)
                    .help("New Sheet (⌘T)")
                }

                Spacer(minLength: 8)

                // Right Liquid Glass island: RAD/j pill + Plotter / Inspector / Settings cluster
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
                            withAnimation(paneAnimation) {
                                vm.showPlotPane.toggle()
                                if vm.showPlotPane {
                                    vm.refreshActivePlot()
                                }
                            }
                        }

                        glassToolbarIconButton(
                            systemImage: "sidebar.right",
                            isActive: vm.showInspector,
                            help: "Toggle Inspector"
                        ) {
                            withAnimation(paneAnimation) {
                                vm.showInspector.toggle()
                            }
                        }

                        HairlineDivider(axis: .vertical)
                            .frame(height: 12)
                            .padding(.horizontal, 2)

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
            }
        }
        .padding(.horizontal, Self.outerMargin)
        .padding(.vertical, 12)
    }

    private func sheetTabItem(_ sheet: ScratchpadSheet) -> some View {
        let isActive = vm.scratchpadStore.activeSheet?.id == sheet.id
        let isHovered = hoveredTabID == sheet.id
        let showClose = vm.scratchpadStore.sheets.count > 1 && (isActive || isHovered)

        return HStack(spacing: 6) {
            if editingTabID == sheet.id {
                TextField("Title", text: $editingTabTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(glassInk)
                    .frame(width: 84)
                    .onSubmit {
                        vm.scratchpadStore.renameSheet(id: sheet.id, title: editingTabTitle)
                        editingTabID = nil
                    }
            } else {
                Text(sheet.title)
                    .font(.system(size: 11.5, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? glassInk : glassSecondaryInk)
                    .lineLimit(1)
                    .onTapGesture(count: 2) {
                        editingTabID = sheet.id
                        editingTabTitle = sheet.title
                    }
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.14)) {
                            vm.scratchpadStore.activeSheetID = sheet.id
                        }
                        vm.evaluateActiveSheet()
                    }
            }

            if showClose {
                Button {
                    vm.scratchpadStore.deleteSheet(id: sheet.id)
                    vm.evaluateActiveSheet()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(glassSecondaryInk)
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.plain)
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

    // MARK: - Spacious Soulver-Meets-Apple-Notes Scratchpad

    private var scratchpadArea: some View {
        Group {
            if let sheet = vm.scratchpadStore.activeSheet {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(Array(sheet.lines.enumerated()), id: \.element.id) { index, line in
                            scratchpadRow(index: index, line: line)
                        }

                        // Quiet "New Line" affordance aligned directly to the row columns
                        Button {
                            vm.appendScratchpadLine()
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "plus")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .frame(width: 22, alignment: .trailing)
                                Text("New Line")
                                    .font(.system(size: 12.5, weight: .regular))
                                Spacer()
                            }
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, Self.outerMargin)
                    .padding(.top, 14)
                    .padding(.bottom, 24)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func scratchpadRow(index: Int, line: ScratchpadLine) -> some View {
        let isSelected = vm.selectedScratchpadLineID == line.id
        let isHovered = hoveredRowID == line.id
        let trimmed = line.input.trimmingCharacters(in: .whitespaces)
        let isComment = trimmed.hasPrefix("#")
        let hasResult = (line.lastLatex?.isEmpty == false) || (line.lastExact?.isEmpty == false)
        let showActions = !trimmed.isEmpty && !isComment && (isHovered || isSelected)

        return HStack(alignment: .center, spacing: 14) {
            // Whisper-quiet line number aligned optically to the expression baseline
            Text("\(index + 1)")
                .font(.system(size: 11, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(isSelected ? Color.accentColor.opacity(0.85) : Color.secondary.opacity(0.35))
                .frame(width: 22, alignment: .trailing)
                .offset(y: 0.5)

            // Expression input
            TextField(
                index == 0 ? "R = 4.7k   or   f(x) = sin(x)/x" : "",
                text: Binding(
                    get: { line.input },
                    set: { newVal in
                        vm.updateScratchpadLine(id: line.id, text: newVal)
                    }
                )
            )
            .textFieldStyle(.plain)
            .font(
                isComment
                    ? .system(size: 13.5, weight: .regular).italic()
                    : .system(size: 15, weight: .regular, design: .monospaced)
            )
            .foregroundStyle(isComment ? Color.secondary.opacity(0.65) : Color.primary)
            .onSubmit {
                vm.insertScratchpadLineAfter(id: line.id)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 8)

            // Airy right-aligned live answer + fixed-width hover action slot (prevents horizontal jump)
            HStack(alignment: .center, spacing: 10) {
                if let err = line.lastError, !err.isEmpty {
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(.orange.opacity(0.9))
                        .lineLimit(1)
                        .frame(maxWidth: 280, alignment: .trailing)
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
                    }

                    ViewThatFits(in: .horizontal) {
                        answerContent
                            .fixedSize()
                        ScrollView(.horizontal, showsIndicators: false) {
                            answerContent
                        }
                    }
                    .frame(maxWidth: 300, alignment: .trailing)
                } else if let exact = line.lastExact, !exact.isEmpty {
                    Text(exact)
                        .font(.system(size: 14.5, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(.primary.opacity(0.94))
                        .lineLimit(1)
                        .contentTransition(.numericText())
                }

                HStack(spacing: 4) {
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
                        withAnimation(paneAnimation) {
                            vm.showInspector = true
                        }
                        vm.selectLineForInspection(line)
                    } label: {
                        Image(systemName: "sparkle.magnifyingglass")
                            .font(.system(size: 11))
                            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(ScalarHoverButtonStyle(cornerRadius: 7))
                    .help("Inspect Alternate Forms & Plot")
                }
                .frame(width: 52, alignment: .trailing)
                .opacity(showActions ? 1.0 : 0.0)
                .allowsHitTesting(showActions)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 42)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(
                    isSelected
                        ? Color.accentColor.opacity(colorScheme == .dark ? 0.12 : 0.08)
                        : (isHovered ? Color.primary.opacity(0.045) : Color.clear)
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.11)) {
                hoveredRowID = hovering ? line.id : (hoveredRowID == line.id ? nil : hoveredRowID)
            }
        }
        .onTapGesture {
            if !isComment && !trimmed.isEmpty {
                vm.selectLineForInspection(line)
            }
        }
    }

    // MARK: - Collapsible Result Inspector Sidebar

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
            .padding(.horizontal, 16)
            .frame(height: Self.sidebarHeaderHeight)

            HairlineDivider(inset: 12)

            if vm.inspectorItems.isEmpty && !vm.isLoadingInspector {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 18, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("Select a line to inspect alternate forms, derivatives, and roots.")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(vm.inspectorItems) { item in
                            inspectorRow(item)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                    .padding(.bottom, 20)
                }
            }
        }
        .background(sidebarTint)
    }

    private func inspectorRow(_ item: InspectorDisplayItem) -> some View {
        let isHovered = hoveredInspectorID == item.id

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 6) {
                Text(item.label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                CopyFeedbackButton(
                    helpText: "Copy \(item.label)",
                    iconSize: 10.5,
                    buttonSize: 24,
                    cornerRadius: 7
                ) {
                    vm.copyText(item.exact, label: item.label)
                }
                .opacity(isHovered ? 1.0 : 0.0)
                .allowsHitTesting(isHovered)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                MathFormulaView(
                    latex: item.latex.isEmpty ? item.exact : item.latex,
                    fontSize: CGFloat(max(13, vm.settings.mathFontSize - 2)),
                    color: .primary
                )
                .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered ? Color.primary.opacity(0.055) : Color.clear)
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.11)) {
                hoveredInspectorID = hovering ? item.id : (hoveredInspectorID == item.id ? nil : hoveredInspectorID)
            }
        }
    }

    // MARK: - Native Plotter Pane with Floating Liquid Glass Controls

    private var plotterPane: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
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

                if !vm.activePlotExpr.isEmpty {
                    Text(vm.activePlotExpr)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if vm.isLoadingPlot {
                    ProgressView().controlSize(.mini)
                }
            }
            .padding(.horizontal, Self.outerMargin)
            .padding(.top, 12)
            .padding(.bottom, 10)

            if let payload = vm.activePlotPayload {
                PlotCanvasView(payload: payload, compact: false)
                    .padding(.horizontal, Self.outerMargin)
                    .padding(.bottom, 16)
            } else {
                Text("Select an expression with x or s to plot.")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func plotModePill(_ title: String, tab: ScalarViewModel.PlotTab) -> some View {
        let isSelected = vm.selectedPlotTab == tab
        return Button {
            withAnimation(.snappy(duration: 0.18, extraBounce: 0.0)) {
                vm.selectedPlotTab = tab
            }
            vm.refreshActivePlot()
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

    // MARK: - Collapsible Searchable History Drawer

    private var historyDrawer: some View {
        VStack(spacing: 0) {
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
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.055))
            )
            .padding(.horizontal, 12)
            .frame(height: Self.sidebarHeaderHeight)

            HairlineDivider(inset: 12)

            let items = vm.historyStore.search(historyQuery)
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
                    .padding(.top, 12)
                    .padding(.bottom, 20)
                }
            }

            if !vm.historyStore.entries.isEmpty {
                HairlineDivider(inset: 12)
                HStack {
                    Text("\(vm.historyStore.entries.count) items")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .contentTransition(.numericText())
                    Spacer()
                    Button("Clear") {
                        vm.historyStore.clearUnpinned()
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .frame(height: 36)
            }
        }
        .background(sidebarTint)
    }

    private func historyRow(_ entry: HistoryEntry) -> some View {
        let isHovered = hoveredHistoryID == entry.id

        return Button {
            vm.insertHistoryIntoScratchpad(entry)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.input)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.92))
                    .lineLimit(1)
                Text(entry.numeric ?? entry.exact)
                    .font(.system(size: 11.5, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.06) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.11)) {
                hoveredHistoryID = hovering ? entry.id : (hoveredHistoryID == entry.id ? nil : hoveredHistoryID)
            }
        }
        .contextMenu {
            Button("Insert into Scratchpad") {
                vm.insertHistoryIntoScratchpad(entry)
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
}
