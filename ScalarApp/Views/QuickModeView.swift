import AppKit
import SwiftUI
import ScalarCore

private extension View {
    @ViewBuilder
    func onMeasuredHeightChange(_ action: @escaping (CGFloat) -> Void) -> some View {
        if #available(macOS 15.0, *) {
            self.onGeometryChange(for: CGFloat.self) { proxy in
                ceil(proxy.size.height)
            } action: { newHeight in
                action(newHeight)
            }
        } else {
            self.background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { action(ceil(proxy.size.height)) }
                        .onChange(of: proxy.size.height) { _, newHeight in
                            action(ceil(newHeight))
                        }
                }
            )
        }
    }
}

/// Bridges Scalar's own keyboard shortcuts with the text field being edited, so a shortcut that
/// means something in a text field (⌘C with a selection, ⌘⌫ with text) keeps its macOS meaning.
@MainActor
enum FieldEditorBridge {
    /// The field editor of the text field being edited in the key window, if any.
    static var activeEditor: NSTextView? {
        NSApp.keyWindow?.firstResponder as? NSTextView
    }

    /// True when the user has selected text in the field being edited.
    static var hasSelection: Bool {
        (activeEditor?.selectedRange().length ?? 0) > 0
    }

    /// True when a text field is being edited and holds text.
    static var hasText: Bool {
        !(activeEditor?.string.isEmpty ?? true)
    }

    /// Sends a standard editing action (copy:, deleteToBeginningOfLine:, …) to the field being edited.
    @discardableResult
    static func send(_ action: Selector) -> Bool {
        guard let editor = activeEditor else { return false }
        return NSApp.sendAction(action, to: editor, from: nil)
    }

    /// Replaces everything in the field being edited with `text`, as typing would (so ⌘Z undoes
    /// it), and leaves the caret at the end. Returns false when no field is being edited.
    @discardableResult
    static func replaceText(with text: String) -> Bool {
        guard let editor = activeEditor else { return false }
        let all = NSRange(location: 0, length: (editor.string as NSString).length)
        editor.insertText(text, replacementRange: all)
        return true
    }

    /// Puts the caret at the end of the field being edited.
    static func moveCaretToEnd() {
        guard let editor = activeEditor else { return }
        let end = (editor.string as NSString).length
        editor.setSelectedRange(NSRange(location: end, length: 0))
    }

    /// A field that takes focus from the keyboard or from code selects all of its text; put the
    /// caret at the end instead, so the next key typed doesn't replace the line. A selection the
    /// user made (part of the text) is left alone.
    static func collapseSelectAllToEnd() {
        guard let editor = activeEditor else { return }
        let length = (editor.string as NSString).length
        let selected = editor.selectedRange()
        guard length > 0, selected.location == 0, selected.length == length else { return }
        editor.setSelectedRange(NSRange(location: length, length: 0))
    }
}

/// Pure Apple Liquid Glass Spotlight bar (~600pt wide).
/// When empty: a single iconic 62pt floating glass bar.
/// When evaluating: smoothly morphs open with one spacious hero result and airy interactive glass pills.
struct QuickModeView: View {
    @Bindable var vm: ScalarViewModel
    var onExpand: (String, ScalarViewModel.PlotTab?) -> Void
    var onUpdateHeight: (CGFloat) -> Void
    var onOpenSettings: () -> Void
    var onDismiss: () -> Void

    @FocusState private var isInputFocused: Bool
    @State private var isResultHovered: Bool = false
    @State private var measuredContentHeight: CGFloat = FloatingPanelController.quickEmptyHeight
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Unified 4pt/8pt spatial rhythm tokens
    private static let horizontalMargin: CGFloat = 20
    private static let stripControlHeight: CGFloat = 28

    private var heroInk: Color {
        colorScheme == .dark ? Color.white : Color.black
    }

    private var pillInk: Color {
        colorScheme == .dark ? Color.white.opacity(0.90) : Color.black.opacity(0.84)
    }

    private var pillSecondaryInk: Color {
        colorScheme == .dark ? Color.white.opacity(0.68) : Color.black.opacity(0.60)
    }

    private var revealAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.14) : .snappy(duration: 0.18, extraBounce: 0.0)
    }

    private var revealTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -4))
    }

    private var hasInput: Bool {
        !vm.quickInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func triggerExpand(plotTab: ScalarViewModel.PlotTab? = nil) {
        let resolvedTab: ScalarViewModel.PlotTab?
        if let plotTab {
            resolvedTab = plotTab
        } else if vm.showInlineMiniPlot {
            resolvedTab = vm.quickResult.plotHint == "bode" ? .bode : .cartesian
        } else {
            resolvedTab = nil
        }
        onExpand(vm.quickInput, resolvedTab)
    }

    private var targetHeight: CGFloat {
        if !hasInput {
            return FloatingPanelController.quickEmptyHeight
        }
        let minH = vm.showInlineMiniPlot
            ? FloatingPanelController.quickPlotHeight - 44
            : FloatingPanelController.quickMinResultHeight
        let maxH = vm.showInlineMiniPlot
            ? FloatingPanelController.quickMaxPlotHeight
            : FloatingPanelController.quickMaxResultHeight
        let measured = measuredContentHeight > FloatingPanelController.quickEmptyHeight + 4
            ? measuredContentHeight
            : (vm.showInlineMiniPlot ? FloatingPanelController.quickPlotHeight : FloatingPanelController.quickResultHeight)
        return ceil(min(max(measured, minH), maxH))
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                inputBar

                if hasInput {
                    HairlineDivider(inset: Self.horizontalMargin)
                        .transition(.opacity)

                    resultStage
                        .transition(revealTransition)

                    if vm.showInlineMiniPlot {
                        inlinePlotSection
                            .transition(revealTransition)
                    }

                    airyBottomStrip
                        .transition(revealTransition)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .onMeasuredHeightChange { height in
                if abs(measuredContentHeight - height) > 1.0 {
                    measuredContentHeight = height
                }
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // The warm light the molten ƒ throws into the glass, from where it sits.
        .background(ScalarCastLight(source: UnitPoint(x: 0.03, y: 0)))
        .clipped()
        .animation(revealAnimation, value: hasInput)
        .animation(revealAnimation, value: vm.showInlineMiniPlot)
        .background(silentKeyboardShortcuts)
        .onAppear {
            onUpdateHeight(targetHeight)
            DispatchQueue.main.async {
                isInputFocused = true
            }
        }
        .onChange(of: targetHeight) { _, newHeight in
            onUpdateHeight(newHeight)
        }
        .onChange(of: vm.focusTrigger) { _, _ in
            DispatchQueue.main.async {
                isInputFocused = true
            }
        }
        .onChange(of: vm.settingsObservationKey) { _, _ in
            if hasInput {
                vm.onQuickInputChanged()
            }
        }
        .onKeyPress(.escape) {
            onDismiss()
            return .handled
        }
    }

    // MARK: - Iconic Liquid Glass Spotlight Input Bar (62pt)

    private var inputBar: some View {
        HStack(alignment: .center, spacing: 12) {
            ScalarMoltenMark(size: 20, weight: 1.1)
                .opacity(hasInput ? 1 : 0.7)
                .frame(width: 24, height: 24, alignment: .center)
                .animation(.easeOut(duration: 0.16), value: hasInput)

            TextField(
                "",
                text: $vm.quickInput,
                prompt: Text(vm.historyStore.entries.isEmpty
                    ? "Calculate, solve, or plot…"
                    : "Calculate, solve, or plot…   ↑ for history")
                    .foregroundStyle(Color.primary.opacity(0.48))
            )
            .textFieldStyle(.plain)
            .font(.system(size: 22, weight: .regular))
            .foregroundStyle(Color.primary)
            .monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .leading)
            .focused($isInputFocused)
            .onSubmit {
                // Copies the answer, saves it to History, then closes (see `quickCommitToken`).
                vm.commitQuickEvaluation()
            }
            .onChange(of: vm.quickInput) { _, _ in
                vm.onQuickInputChanged()
            }
            .onChange(of: vm.quickCommitToken) { _, _ in
                onDismiss()
            }
            // ↑ from an empty bar recalls History, like a shell; ↓ walks back toward what you typed.
            .onKeyPress(keys: [.upArrow, .downArrow], phases: .down) { press in
                guard press.modifiers.isEmpty else { return .ignored }
                return vm.recallHistory(older: press.key == .upArrow) ? .handled : .ignored
            }

            if hasInput {
                Button {
                    vm.quickInput = ""
                    vm.onQuickInputChanged()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(Color.primary.opacity(0.45))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help("Clear")
                .transition(.opacity)
            } else {
                Button {
                    triggerExpand()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.primary.opacity(0.58))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(ScalarHoverButtonStyle(cornerRadius: 14))
                .help("Open Workbench (⌘↩)")
                .transition(.opacity)
            }
        }
        .padding(.horizontal, Self.horizontalMargin)
        .frame(height: FloatingPanelController.quickEmptyHeight)
    }

    // MARK: - Spacious Hero Result Stage

    private var resultStage: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Only show "Interpreted As" LaTeX when it adds real mathematical clarity
            if let parsed = vm.parsedQuery,
               shouldShowInterpretedLatex(raw: vm.quickInput, latex: parsed.interpretedLatex, autoBalanced: parsed.wasAutoBalanced) {
                HStack(alignment: .center, spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        MathFormulaView(
                            latex: parsed.interpretedLatex,
                            fontSize: 13,
                            color: pillSecondaryInk
                        )
                        .padding(.vertical, 1)
                    }
                    if parsed.wasAutoBalanced {
                        Text("auto-closed")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(ScalarBrand.accentText)
                            .fixedSize()
                    }
                }
            }

            if vm.quickResult.isLoading && vm.quickResult.exact.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Evaluating…")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: 38, alignment: .leading)
            } else if let error = vm.quickResult.errorMessage, !error.isEmpty {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(ScalarBrand.accentText)
                    Text(error)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .frame(minHeight: 38, alignment: .leading)
            } else if !vm.quickResult.exact.isEmpty || !vm.quickResult.latex.isEmpty {
                HStack(alignment: .center, spacing: 12) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        MathFormulaView(
                            latex: vm.quickResult.latex.isEmpty ? vm.quickResult.exact : vm.quickResult.latex,
                            fontSize: CGFloat(vm.settings.mathFontSize + 10),
                            color: heroInk
                        )
                        .padding(.vertical, 2)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        vm.copyPlain()
                    }
                    .help("Click to Copy Result")

                    CopyFeedbackButton(
                        helpText: "Copy Result (⌘C)",
                        iconSize: 13,
                        buttonSize: Self.stripControlHeight,
                        cornerRadius: 8
                    ) {
                        vm.copyPlain()
                    }
                    .opacity(isResultHovered ? 1.0 : 0.0)
                    .allowsHitTesting(isResultHovered)
                }
                .frame(minHeight: 38, alignment: .leading)

                // At most ONE clean secondary readout line
                if let secondary = singleSecondaryReadout {
                    Text(secondary)
                        .font(.system(size: 13.5, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(Color.primary.opacity(0.70))
                        .lineLimit(1)
                        .textSelection(.enabled)
                        .contentTransition(.numericText())
                        .animation(.easeOut(duration: 0.14), value: secondary)
                }
            }
        }
        .padding(.horizontal, Self.horizontalMargin)
        .padding(.top, 16)
        .padding(.bottom, vm.showInlineMiniPlot ? 12 : 16)
        .frame(maxWidth: .infinity, minHeight: 70, alignment: .leading)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isResultHovered = hovering
            }
        }
    }

    /// Returns at most one clean secondary line (polar/gain, hex/bin, or decimal approximation).
    private var singleSecondaryReadout: String? {
        if let polar = vm.quickResult.polarDisplay, !polar.isEmpty {
            if let db = vm.quickResult.dbDisplay, !db.isEmpty {
                return "\(polar)   ·   \(db)"
            }
            return polar
        }
        if let readout = vm.quickResult.decimalReadout, !readout.isEmpty {
            return readout
        }
        if let bases = vm.quickResult.bases {
            return "HEX \(bases.hex)   ·   BIN \(bases.bin)"
        }
        if let numeric = vm.quickResult.formattedNumeric,
           !numeric.isEmpty,
           numeric != vm.quickResult.exact {
            return "≈ \(numeric)"
        }
        return nil
    }

    /// Hides redundant echoes like `2+2` and only shows LaTeX interpretation when it adds structural clarity.
    private func shouldShowInterpretedLatex(raw: String, latex: String, autoBalanced: Bool) -> Bool {
        let trimmedLatex = latex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedLatex.isEmpty else { return false }
        if autoBalanced { return true }

        let normRaw = raw.replacingOccurrences(of: " ", with: "").lowercased()
        let normLatex = trimmedLatex
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\\cdot", with: "*")
            .replacingOccurrences(of: "\\times", with: "*")
            .lowercased()

        if normRaw == normLatex { return false }

        // Show only if the LaTeX contains meaningful mathematical structure
        let meaningfulTokens = [
            "\\frac", "\\int", "\\sum", "\\prod", "\\sqrt", "\\lim",
            "\\left", "\\pi", "\\infty", "\\sin", "\\cos", "\\tan",
            "\\log", "\\ln", "\\parallel", "\\ohm", "\\angle", "\\to",
            "^", "_"
        ]
        return meaningfulTokens.contains { trimmedLatex.contains($0) }
    }

    // MARK: - Inline Collapsible Mini-Plot

    private var inlinePlotSection: some View {
        Group {
            if vm.isLoadingPlot {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Sampling plot…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(height: 172)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Self.horizontalMargin)
                .padding(.bottom, 12)
            } else if let payload = vm.inlinePlotPayload {
                PlotCanvasView(payload: payload, compact: true)
                    .frame(height: 172)
                    .padding(.horizontal, Self.horizontalMargin)
                    .padding(.bottom, 12)
            }
        }
    }

    // MARK: - Airy Liquid Glass Bottom Strip

    private enum StripPill: Identifiable {
        case quickAction(QuickAction, Int)
        case plotToggle(isBode: Bool)

        var id: String {
            switch self {
            case .quickAction(let a, _): return a.id
            case .plotToggle(let b): return b ? "plot-bode" : "plot-2d"
            }
        }
    }

    private var contextualPills: [StripPill] {
        var pills: [StripPill] = []
        let hasPlotHint = vm.quickResult.plotHint == "2d" || vm.quickResult.plotHint == "bode"

        if hasPlotHint {
            pills.append(.plotToggle(isBode: vm.quickResult.plotHint == "bode"))
        }

        for (idx, action) in vm.quickActions.enumerated() {
            if pills.count >= 3 { break }
            // Avoid duplicating plot pill when already added via plotHint
            if hasPlotHint && (action.kind == .plot2d || action.kind == .bode) {
                continue
            }
            pills.append(.quickAction(action, idx))
        }
        return pills
    }

    private var airyBottomStrip: some View {
        ScalarGlassContainer(spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                // Left: up to 3 contextual Liquid Glass pills (kept mounted so ⌘1–⌘3 stay active while toast is shown)
                ZStack(alignment: .leading) {
                    HStack(spacing: 8) {
                        // ⌘1–⌘3 follow the pills' positions on screen, left to right.
                        ForEach(Array(contextualPills.enumerated()), id: \.element.id) { position, pill in
                            let shortcutNumber = position + 1
                            switch pill {
                            case .plotToggle(let isBode):
                                Button {
                                    withAnimation(revealAnimation) {
                                        vm.toggleInlinePlot()
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: isBode ? "waveform.path.ecg" : "chart.xyaxis.line")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(ScalarBrand.accentText)
                                        Text(vm.showInlineMiniPlot ? "Hide Plot" : (isBode ? "Bode" : "Plot"))
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(vm.showInlineMiniPlot ? ScalarBrand.accentText : pillInk)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(height: Self.stripControlHeight)
                                }
                                .buttonStyle(.plain)
                                .scalarGlassCapsule(
                                    interactive: true,
                                    tint: vm.showInlineMiniPlot ? ScalarBrand.accentWash : nil
                                )
                                .keyboardShortcut(KeyEquivalent(Character("\(shortcutNumber)")), modifiers: .command)
                                .help("\(vm.showInlineMiniPlot ? "Hide Plot" : (isBode ? "Bode Plot" : "Plot")) (⌘\(shortcutNumber))")

                            case .quickAction(let action, _):
                                Button {
                                    if action.kind == .poleZero {
                                        triggerExpand(plotTab: .poleZero)
                                    } else {
                                        vm.applyQuickAction(action)
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: action.systemImage)
                                            .font(.system(size: 11, weight: .regular))
                                            .foregroundStyle(ScalarBrand.accentText)
                                        Text(action.title)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(pillInk)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(height: Self.stripControlHeight)
                                }
                                .buttonStyle(.plain)
                                .scalarGlassCapsule(interactive: true)
                                .keyboardShortcut(KeyEquivalent(Character("\(shortcutNumber)")), modifiers: .command)
                                .help("\(action.title) (⌘\(shortcutNumber))")
                            }
                        }
                    }
                    .opacity(vm.toastMessage == nil ? 1 : 0)
                    .allowsHitTesting(vm.toastMessage == nil)

                    if let toast = vm.toastMessage {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(ScalarBrand.accentText)
                            Text(toast)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.primary.opacity(0.9))
                        }
                        .padding(.horizontal, 12)
                        .frame(height: Self.stripControlHeight)
                        .scalarGlassCapsule(interactive: false)
                        .transition(.opacity)
                    }
                }

                Spacer(minLength: 8)

                // Right: Minimal RAD/j toggles + Expand to Workbench icon
                HStack(spacing: 8) {
                    ScalarModeToggle(
                        angleLabel: vm.settings.angleMode.displayName,
                        imaginaryLabel: vm.settings.imagUnit.displayName,
                        height: Self.stripControlHeight,
                        onToggleAngle: { vm.toggleAngleMode() },
                        onToggleImaginary: { vm.toggleImagUnit() }
                    )

                    Button {
                        triggerExpand()
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(pillInk)
                            .frame(width: Self.stripControlHeight, height: Self.stripControlHeight)
                    }
                    .buttonStyle(.plain)
                    .scalarGlassCircle(interactive: true)
                    .help("Open in Workbench (⌘↩)")
                }
            }
        }
        .padding(.horizontal, Self.horizontalMargin)
        .padding(.bottom, 16)
        .animation(.snappy(duration: 0.16, extraBounce: 0.0), value: vm.toastMessage)
    }

    // MARK: - Silent Keyboard Shortcuts (Zero Visual Clutter)

    private var silentKeyboardShortcuts: some View {
        Group {
            // ⌘C copies the answer, unless text is selected in the bar: then it copies the selection.
            Button("") {
                if FieldEditorBridge.hasSelection {
                    FieldEditorBridge.send(#selector(NSText.copy(_:)))
                } else {
                    vm.copyPlain()
                }
            }
            .keyboardShortcut("c", modifiers: .command)
            Button("") { vm.copyLaTeX() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Button("") { vm.copyDecimal() }
                .keyboardShortcut("c", modifiers: [.command, .option])
            Button("") { triggerExpand() }
                .keyboardShortcut(.return, modifiers: .command)
            Button("") { onOpenSettings() }
                .keyboardShortcut(",", modifiers: .command)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}
