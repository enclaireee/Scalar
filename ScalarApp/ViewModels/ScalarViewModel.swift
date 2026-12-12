import AppKit
import Foundation
import Observation
import ScalarCore
import SwiftUI

/// Display model for Quick Mode evaluation results.
struct EvalDisplayState: Equatable {
    var exact: String = ""
    var latex: String = ""
    var formattedNumeric: String? = nil
    /// The Quick Bar's decimal line for solutions: "≈ 2.366, 0.634" or "x ≈ 1.667, y ≈ 0.6667".
    var decimalReadout: String? = nil
    var rawDecimal: String? = nil
    var polarDisplay: String? = nil
    var dbDisplay: String? = nil
    var bases: BaseRepresentations? = nil
    var kind: ResultKind = .unknown
    var plotHint: String = "none"
    var elapsedMs: Double? = nil
    var errorMessage: String? = nil
    var isLoading: Bool = false
}

struct InspectorDisplayItem: Identifiable, Equatable {
    let id: String
    let label: String
    let exact: String
    let latex: String
}

/// Live sheet variable or user-defined function displayed in the Inspector's Variables & Functions section.
struct SheetBindingItem: Identifiable, Equatable {
    let id: String
    let name: String
    let displayValue: String
    let rawCopyValue: String
    let isFunction: Bool
}

/// Metadata for an opt-in interactive parameter scrubber on a numeric scalar assignment line.
struct ParameterScrubSpec: Equatable {
    let varName: String
    let value: Double
    let isLogScale: Bool
    let defaultMin: Double
    let defaultMax: Double
}

/// Main `@Observable` state coordinator for Scalar's Quick Mode and shared services
/// (`settings`, `scratchpadStore`, `historyStore`, `engine`).
/// Each Workbench window creates its own independent `WorkbenchViewModel` via `makeWorkbenchViewModel()`.
@Observable
@MainActor
final class ScalarViewModel {
    enum PlotTab: String, Hashable {
        case cartesian
        case bode
        case poleZero
    }

    let settings: ScalarSettings
    let scratchpadStore: ScratchpadStore
    let historyStore: HistoryStore
    /// Interactive evaluation (Quick Mode and sheet lines).
    let engine: EngineClient
    /// Heavier analysis (inspector, plots, Bode, pole-zero) runs in its own worker process so a
    /// slow factorization or dense plot never delays the next keystroke's evaluation.
    let analysisEngine: EngineClient

    // Shared Lifecycle & Callbacks
    var focusTrigger: Int = 0
    var engineStatusText: String = "Idle (auto-starts on eval)"
    var toastMessage: String? = nil
    var onOpenWorkbench: ((String?, PlotTab?) -> Void)? = nil

    // Quick Mode State
    var quickInput: String = ""
    var parsedQuery: ParsedQuery? = nil
    var quickResult = EvalDisplayState()
    var quickActions: [QuickAction] = []
    var showInlineMiniPlot: Bool = false
    var inlinePlotPayload: PlotPayload? = nil
    var isLoadingPlot: Bool = false

    /// Bumped each time Enter keeps an answer (copied + saved), so the Quick Bar can close.
    var quickCommitToken: Int = 0

    // History recall (↑ / ↓ in the Quick Bar)
    private var historyRecallIndex: Int? = nil
    private var historyRecallText: String? = nil
    private var historyRecallDraft: String = ""

    /// Enter was pressed while the answer was still being evaluated; keep it once it arrives.
    private var pendingQuickCommit: Bool = false

    // Debounce / Async Tasks
    private var quickEvalTask: Task<Void, Never>?
    private var plotTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    init(
        settings: ScalarSettings? = nil,
        scratchpadStore: ScratchpadStore? = nil,
        historyStore: HistoryStore? = nil
    ) {
        let resolvedSettings = settings ?? .shared
        self.settings = resolvedSettings
        self.scratchpadStore = scratchpadStore ?? .shared
        self.historyStore = historyStore ?? .shared
        self.engine = EngineClient(
            timeoutSeconds: resolvedSettings.evalTimeoutSeconds,
            idleSleepMinutes: resolvedSettings.idleSleepMinutes
        )
        self.analysisEngine = EngineClient(
            timeoutSeconds: resolvedSettings.evalTimeoutSeconds,
            idleSleepMinutes: resolvedSettings.idleSleepMinutes
        )
    }

    /// Creates an independent per-window `WorkbenchViewModel` sharing core services and stores
    /// so multiple Workbench `NSWindow`s operate with zero state collisions.
    func makeWorkbenchViewModel(initialSheetID: UUID? = nil) -> WorkbenchViewModel {
        WorkbenchViewModel(
            settings: settings,
            scratchpadStore: scratchpadStore,
            historyStore: historyStore,
            engine: engine,
            analysisEngine: analysisEngine,
            initialSheetID: initialSheetID,
            onEngineRunning: { [weak self] in
                self?.engineStatusText = "Running"
            }
        )
    }

    var settingsObservationKey: String {
        "\(settings.angleMode.rawValue)|\(settings.imagUnit.rawValue)|\(settings.numberFormat.rawValue)|\(settings.decimalPrecision)|\(settings.enableSIPrefixes)|\(settings.enableParallelOp)|\(settings.allowDoubleSlashParallel)|\(settings.autoNumericFallback)|\(settings.evalTimeoutSeconds)"
    }

    // MARK: - Quick Mode Live Evaluation

    func onQuickInputChanged() {
        quickEvalTask?.cancel()
        pendingQuickCommit = false
        // Typing over a recalled entry ends history browsing.
        if historyRecallIndex != nil && quickInput != historyRecallText {
            historyRecallIndex = nil
            historyRecallText = nil
        }

        let trimmed = quickInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            parsedQuery = nil
            quickResult = EvalDisplayState()
            quickActions = []
            showInlineMiniPlot = false
            inlinePlotPayload = nil
            return
        }

        // Instant (<0.1ms) parse & live "Interpreted As" LaTeX echo
        let parsed = MathParser.parse(trimmed, options: settings.parserOptions)
        parsedQuery = parsed
        quickActions = parsed.suggestedActions

        if parsed.intent == .empty || parsed.intent == .comment || parsed.canonicalExpr.isEmpty {
            quickResult = EvalDisplayState()
            return
        }

        quickResult.isLoading = true
        quickResult.errorMessage = nil

        let canonical = parsed.canonicalExpr
        let angleMode = settings.angleMode
        let imagUnit = settings.imagUnit
        let precision = settings.decimalPrecision
        let autoNumeric = settings.autoNumericFallback
        let numberFormat = settings.numberFormat

        quickEvalTask = Task { [weak self] in
            // Subtle 45ms debounce so fast typing stays silky smooth
            try? await Task.sleep(for: .milliseconds(45))
            guard !Task.isCancelled, let self else { return }

            await self.syncEngineConfig()
            do {
                let res = try await self.engine.eval(
                    expr: canonical,
                    vars: [:],
                    angleMode: angleMode,
                    imagUnit: imagUnit,
                    precision: max(precision, 8),
                    autoNumericFallback: autoNumeric,
                    cancelInFlight: true
                )
                guard !Task.isCancelled else { return }
                self.engineStatusText = "Running"
                self.applyQuickEvalResult(
                    res,
                    canonicalExpr: canonical,
                    numberFormat: numberFormat,
                    precision: precision,
                    imagUnit: imagUnit
                )
            } catch EngineError.cancelled {
                // Superseded by newer keystroke
            } catch {
                guard !Task.isCancelled else { return }
                self.quickResult.isLoading = false
                self.quickResult.errorMessage = error.localizedDescription
                self.pendingQuickCommit = false
            }
        }
    }

    private func applyQuickEvalResult(
        _ res: EvalResult,
        canonicalExpr: String,
        numberFormat: NumberFormatStyle,
        precision: Int,
        imagUnit: ImagUnit
    ) {
        var display = EvalDisplayState()
        display.isLoading = false
        display.elapsedMs = res.elapsedMs
        display.kind = res.kind ?? .unknown
        display.plotHint = (res.plotHint ?? .none).rawValue

        if !res.ok {
            display.errorMessage = res.error ?? "Evaluation error"
            quickResult = display
            pendingQuickCommit = false
            return
        }

        display.exact = res.exact ?? ""
        display.latex = res.latex ?? display.exact
        display.rawDecimal = res.numeric
        display.bases = res.bases

        if let isComplex = res.isComplex, isComplex, let re = res.numericValue, let im = res.imagValue {
            display.formattedNumeric = ScalarNumberFormatter.formatComplex(
                real: re,
                imag: im,
                imagUnit: imagUnit,
                style: numberFormat,
                precision: precision
            )
        } else if let val = res.numericValue, val.isFinite {
            display.formattedNumeric = ScalarNumberFormatter.format(
                val,
                style: numberFormat,
                precision: precision
            )
        } else if let items = res.numericItems,
                  let formatted = ScalarNumberFormatter.formatNumericItems(
                      items, imagUnit: imagUnit, style: numberFormat, precision: precision
                  ) {
            // Solutions and systems (`[2/3, 1]`, `x = 5/3, y = 2/3`) in the user's number style.
            display.formattedNumeric = formatted
            if items.contains(where: { ($0.name ?? "").isEmpty == false }) {
                display.decimalReadout = ScalarNumberFormatter.formatNumericItems(
                    items, imagUnit: imagUnit, style: numberFormat, precision: precision, relation: "≈"
                )
            } else {
                display.decimalReadout = "≈ \(formatted)"
            }
        } else if let numStr = res.numeric, !numStr.isEmpty {
            // Matrices and expressions with variables, with their constants as decimals.
            display.formattedNumeric = numStr
        }

        // If `exact` is just an unevaluated transcendental echo (e.g. `ln(10)` -> `ln(10)`),
        // promote the formatted numeric value to the primary displayed result so it never looks "stuck".
        if let formatted = display.formattedNumeric,
           !formatted.isEmpty,
           Self.shouldPromoteNumericDisplay(exact: display.exact, inputExpr: canonicalExpr, res: res) {
            display.exact = formatted
            display.latex = Self.numericDisplayLatex(formatted)
        }

        if let polar = res.polar {
            display.polarDisplay = ScalarNumberFormatter.formatPolar(
                mag: polar.mag,
                angleDeg: polar.angleDeg,
                style: numberFormat,
                precision: min(precision, 5)
            )
            if let db = polar.db, db.isFinite {
                display.dbDisplay = ScalarNumberFormatter.formatDB(db, precision: 4)
            }
        }

        quickResult = display

        if pendingQuickCommit {
            commitQuickEvaluation()
        }

        if showInlineMiniPlot {
            if display.plotHint == "2d" || display.plotHint == "bode" {
                fetchInlineMiniPlot(hint: display.plotHint)
            } else {
                showInlineMiniPlot = false
                inlinePlotPayload = nil
            }
        }
    }

    /// Returns `true` when the engine returned a finite numeric value AND `exact` is still an
    /// unevaluated transcendental expression (such as `ln(10)`, `log(5)`, `sin(2)`, `ln(-1)`),
    /// while preserving genuinely simplified exact forms (`1/3`, `sqrt(2)/2`, `pi/4`, `2`, `1`).
    static func shouldPromoteNumericDisplay(exact: String, inputExpr: String, res: EvalResult) -> Bool {
        guard res.ok else { return false }

        let hasFiniteNumeric: Bool
        if res.isComplex == true {
            hasFiniteNumeric = (res.numericValue?.isFinite == true) && (res.imagValue?.isFinite == true)
        } else {
            hasFiniteNumeric = res.numericValue?.isFinite == true
        }
        guard hasFiniteNumeric else { return false }

        let trimmedExact = exact.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedExact.isEmpty else { return true }

        // Preserve closed-form results from calculus / symbolic commands (e.g. `int_0^1 sin(x) dx` -> `1 - cos(1)`)
        let normInput = normalizeExpressionForComparison(inputExpr)
        let symbolicCommands = [
            "diff(", "integrate(", "int(", "limit(", "lim(",
            "sum(", "prod(", "solve(", "laplace(", "ilaplace(", "taylor(", "series("
        ]
        if symbolicCommands.contains(where: { normInput.hasPrefix($0) }) {
            return false
        }

        let normExact = normalizeExpressionForComparison(trimmedExact)
        let transcendentals = [
            "ln(", "log(", "log10(", "log2(", "exp(",
            "sin(", "cos(", "tan(", "csc(", "sec(", "cot(",
            "asin(", "acos(", "atan(", "atan2(",
            "sinh(", "cosh(", "tanh(", "asinh(", "acosh(", "atanh("
        ]

        return transcendentals.contains { normExact.contains($0) }
    }

    /// Converts a formatted numeric string (such as `"2.30259"`, `"4.7 k"`, `"1.23e-5"`, `"3.14159j"`)
    /// into crisp LaTeX for `MathFormulaView` so SI prefixes render upright and scientific exponents render cleanly.
    static func numericDisplayLatex(_ formatted: String) -> String {
        let trimmed = formatted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }

        // Pure scientific notation (e.g. `-1.23e-5` -> `-1.23 \times 10^{-5}`)
        if let eIdx = trimmed.firstIndex(where: { $0 == "e" || $0 == "E" }),
           !trimmed.contains(" "), !trimmed.contains("i"), !trimmed.contains("j") {
            let mantissa = String(trimmed[..<eIdx])
            let expPart = String(trimmed[trimmed.index(after: eIdx)...])
            if Double(mantissa) != nil, Int(expPart) != nil {
                return "\(mantissa) \\times 10^{\(expPart)}"
            }
        }

        // Upright SI prefixes after space (e.g. `"4.7 k"` -> `"4.7\,\text{k}"`, `"100 µ"` -> `"100\,\text{µ}"`)
        let siSymbols = ["f", "p", "n", "µ", "m", "k", "M", "G", "T", "P"]
        for sym in siSymbols {
            if trimmed.hasSuffix(" \(sym)") {
                let prefix = String(trimmed.dropLast(sym.count + 1))
                return "\(prefix)\\,\\text{\(sym)}"
            }
        }

        return trimmed
    }

    private static func normalizeExpressionForComparison(_ expr: String) -> String {
        expr.lowercased().filter { !$0.isWhitespace }
    }

    /// Enter in the Quick Bar: copy the answer, save it to History and close, like Spotlight.
    /// If the answer for the latest keystroke is still being evaluated, this happens once it arrives,
    /// so a fast Enter never keeps the previous keystroke's answer.
    func commitQuickEvaluation() {
        if quickResult.isLoading {
            pendingQuickCommit = true
            return
        }
        pendingQuickCommit = false
        guard recordQuickResultToHistory() else { return }
        copyPlain()
        quickCommitToken &+= 1
    }

    /// Called when the Quick Bar closes for any reason (Esc, click away, hotkey), so an answer
    /// that was read but never "entered" still lands in History.
    func quickPanelDidHide() {
        pendingQuickCommit = false
        historyRecallIndex = nil
        historyRecallText = nil
        recordQuickResultToHistory()
    }

    /// Records the current answer, if it is complete and current. Returns false otherwise.
    @discardableResult
    private func recordQuickResultToHistory() -> Bool {
        let trimmed = quickInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !quickResult.isLoading,
              (quickResult.errorMessage ?? "").isEmpty,
              !quickResult.exact.isEmpty
        else { return false }
        historyStore.record(
            input: trimmed,
            canonicalExpr: parsedQuery?.canonicalExpr ?? trimmed,
            exact: quickResult.exact,
            latex: quickResult.latex,
            numeric: quickResult.formattedNumeric ?? quickResult.rawDecimal
        )
        return true
    }

    /// Steps through History from the Quick Bar, like a shell: ↑ from an empty bar shows the most
    /// recent entry, further ↑ goes older, ↓ goes newer and finally back to what was typed.
    /// Returns false when the key should go to the text field instead.
    func recallHistory(older: Bool) -> Bool {
        let entries = historyStore.entries
        let isBrowsing = historyRecallIndex != nil && quickInput == historyRecallText
        if !isBrowsing {
            guard older,
                  quickInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !entries.isEmpty
            else { return false }
            historyRecallDraft = quickInput
            historyRecallIndex = -1
        }

        let next = (historyRecallIndex ?? -1) + (older ? 1 : -1)
        if next >= entries.count {
            return true // already at the oldest entry
        }
        if next < 0 {
            historyRecallIndex = nil
            historyRecallText = nil
            quickInput = historyRecallDraft
            onQuickInputChanged()
            return true
        }

        let text = entries[next].input
        historyRecallIndex = next
        historyRecallText = text
        quickInput = text
        onQuickInputChanged()
        return true
    }

    func applyQuickAction(_ action: QuickAction) {
        switch action.kind {
        case .plot2d:
            showInlineMiniPlot = true
            fetchInlineMiniPlot(hint: "2d")
        case .bode:
            showInlineMiniPlot = true
            fetchInlineMiniPlot(hint: "bode")
        case .poleZero:
            onOpenWorkbench?(quickInput, .poleZero)
        default:
            quickInput = action.commandExpr
            onQuickInputChanged()
        }
    }

    func toggleInlinePlot() {
        showInlineMiniPlot.toggle()
        if showInlineMiniPlot {
            fetchInlineMiniPlot(hint: quickResult.plotHint == "bode" ? "bode" : "2d")
        }
    }

    private func fetchInlineMiniPlot(hint: String) {
        guard let expr = parsedQuery?.canonicalExpr, !expr.isEmpty else { return }
        plotTask?.cancel()
        isLoadingPlot = true
        let angleMode = settings.angleMode
        let detectedVars = parsedQuery?.detectedVariables ?? []

        plotTask = Task { [weak self] in
            guard let self else { return }
            do {
                if hint == "bode" {
                    let freqPreferred = ["s", "w", "omega", "f", "p", "x"]
                    let variable = freqPreferred.first(where: { detectedVars.contains($0) })
                        ?? detectedVars.first
                        ?? "s"
                    let res = try await self.analysisEngine.bode(expr: expr, variable: variable, vars: [:])
                    guard !Task.isCancelled else { return }
                    self.isLoadingPlot = false
                    if res.ok, let freqs = res.freqs, let mag = res.magDb, let phase = res.phaseDeg {
                        self.inlinePlotPayload = .bode(BodePlotData(
                            freqs: freqs,
                            magDb: mag,
                            phaseDeg: phase,
                            cutoffHz: res.cutoffHz,
                            gainMarginDb: res.gainMarginDb,
                            phaseMarginDeg: res.phaseMarginDeg,
                            label: expr
                        ))
                    }
                } else {
                    let variable = detectedVars.first ?? "x"
                    let res = try await self.analysisEngine.plot2d(expr: expr, variable: variable, vars: [:], angleMode: angleMode)
                    guard !Task.isCancelled else { return }
                    self.isLoadingPlot = false
                    if res.ok, res.xs != nil {
                        self.inlinePlotPayload = .cartesian(Plot2DData(
                            points: res.pointPairs,
                            roots: (res.roots ?? []).compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil },
                            extrema: (res.extrema ?? []).compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil },
                            label: expr
                        ))
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.isLoadingPlot = false
            }
        }
    }

    // MARK: - Quick Toggles, Clipboard & Engine Lifecycle

    func toggleAngleMode() {
        settings.angleMode = settings.angleMode == .rad ? .deg : .rad
        onQuickInputChanged()
    }

    func toggleImagUnit() {
        settings.imagUnit = settings.imagUnit == .j ? .i : .j
        onQuickInputChanged()
    }

    func copyPlain() {
        let text = quickResult.exact.isEmpty ? (quickResult.formattedNumeric ?? "") : quickResult.exact
        copyText(text, label: "Plain result")
    }

    func copyLaTeX() {
        let text = quickResult.latex.isEmpty ? quickResult.exact : quickResult.latex
        copyText(text, label: "LaTeX")
    }

    func copyDecimal() {
        let text = quickResult.formattedNumeric ?? quickResult.rawDecimal ?? quickResult.exact
        copyText(text, label: "Decimal")
    }

    func copyText(_ text: String, label: String) {
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast("Copied \(label)")
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    private func syncEngineConfig() async {
        await engine.updateConfiguration(
            timeoutSeconds: settings.evalTimeoutSeconds,
            idleSleepMinutes: settings.idleSleepMinutes
        )
        await analysisEngine.updateConfiguration(
            timeoutSeconds: settings.evalTimeoutSeconds,
            idleSleepMinutes: settings.idleSleepMinutes
        )
    }

    func restartEngine() {
        Task { [weak self] in
            guard let self else { return }
            await self.engine.terminate()
            await self.analysisEngine.terminate()
            self.engineStatusText = "Restarted (idle)"
        }
    }

    func shutdownEngine() {
        scratchpadStore.flush()
        engine.terminateSync()
        analysisEngine.terminateSync()
    }
}

// MARK: - Independent Per-Window WorkbenchViewModel

@Observable
@MainActor
final class WorkbenchViewModel {
    let settings: ScalarSettings
    let scratchpadStore: ScratchpadStore
    let historyStore: HistoryStore
    private let engine: EngineClient
    private let analysisEngine: EngineClient
    private let onEngineRunning: (() -> Void)?

    // Per-window Sheet & Focus State
    var activeSheetID: UUID?
    var selectedLineID: UUID? = nil
    var requestedFocusLineID: UUID? = nil

    /// The window's undo manager (set by `WorkbenchWindowController`). Deleting a line, closing or
    /// clearing a sheet, and removing History entries register here, so ⌘Z and Edit ▸ Undo bring
    /// them back alongside ordinary text undo.
    @ObservationIgnored weak var undoManager: UndoManager?

    // Per-window Pane Visibility & Feedback
    var showInspector: Bool = false
    var showHistoryDrawer: Bool = false
    var showPlotPane: Bool = false
    var toastMessage: String? = nil

    /// The command palette (⌘K) is showing.
    var isCommandPaletteOpen: Bool = false
    /// Bumped to ask the view to start renaming the active sheet's tab (from a menu or ⌘K).
    var renameSheetRequest: Int = 0

    // Per-window Inspector State
    var inspectorItems: [InspectorDisplayItem] = []
    var isLoadingInspector: Bool = false
    var activeBindings: [SheetBindingItem] = []

    // Per-window Plotter State
    var selectedPlotTab: ScalarViewModel.PlotTab = .cartesian
    var activePlotExpr: String = ""
    var activePlotLabel: String = ""
    var activePlotVar: String = "x"
    var activePlotVars: [String: String] = [:]
    var activePlotFuncs: [String: UserFunctionDef] = [:]
    var activePlotLineID: UUID? = nil
    var activePlotPayload: PlotPayload? = nil
    var activePlotError: String? = nil
    var activePlotKey: String = ""
    var isLoadingPlot: Bool = false

    // Plotter Range & Multi-Curve Overlay State
    var customXMin: Double? = nil
    var customXMax: Double? = nil
    var customFMin: Double? = nil
    var customFMax: Double? = nil
    var currentXRange: (Double, Double) = (-10, 10)
    var currentFRange: (Double, Double) = (1, 1e6)
    var pinnedPlotLineIDs: [UUID] = []

    // Opt-in Parameter Scrubbing State
    var openScrubberLineIDs: Set<UUID> = []
    var scrubberBounds: [UUID: (min: Double, max: Double, isLog: Bool)] = [:]
    private var lineNumericValues: [UUID: Double] = [:]

    // Async Tasks
    private var sheetEvalTask: Task<Void, Never>?
    private var selectionSyncTask: Task<Void, Never>?
    private var inspectorTask: Task<Void, Never>?
    private var plotTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var evalGeneration: UInt64 = 0

    /// Results of previous sheet-line evaluations. A keystroke re-runs the whole sheet, but every
    /// line whose expression, upstream bindings and settings are unchanged gets the same answer, so
    /// those lines skip the engine round trip entirely.
    private struct SheetEvalKey: Hashable {
        let expr: String
        let vars: [String: String]
        let funcs: [String: UserFunctionDef]
        let angleMode: AngleMode
        let imagUnit: ImagUnit
        let precision: Int
        let autoNumericFallback: Bool
    }
    @ObservationIgnored private var sheetEvalCache: [SheetEvalKey: EvalResult] = [:]
    private static let sheetEvalCacheCapacity = 1024

    init(
        settings: ScalarSettings,
        scratchpadStore: ScratchpadStore,
        historyStore: HistoryStore,
        engine: EngineClient,
        analysisEngine: EngineClient? = nil,
        initialSheetID: UUID? = nil,
        onEngineRunning: (() -> Void)? = nil
    ) {
        self.settings = settings
        self.scratchpadStore = scratchpadStore
        self.historyStore = historyStore
        self.engine = engine
        self.analysisEngine = analysisEngine ?? engine
        self.onEngineRunning = onEngineRunning
        self.activeSheetID = initialSheetID ?? scratchpadStore.activeSheetID ?? scratchpadStore.sheets.first?.id
    }

    // MARK: - Derived Properties

    var activeSheet: ScratchpadSheet? {
        if let id = activeSheetID, let found = scratchpadStore.sheets.first(where: { $0.id == id }) {
            return found
        }
        return scratchpadStore.sheets.first
    }

    var windowTitle: String {
        activeSheet?.title ?? "Scalar"
    }

    /// Composite key observed by `ComprehensiveModeView` to automatically re-evaluate whenever
    /// math/formatting/parser settings change (even from the Settings window or another window).
    var settingsObservationKey: String {
        "\(settings.angleMode.rawValue)|\(settings.imagUnit.rawValue)|\(settings.numberFormat.rawValue)|\(settings.decimalPrecision)|\(settings.enableSIPrefixes)|\(settings.enableParallelOp)|\(settings.allowDoubleSlashParallel)|\(settings.autoNumericFallback)"
    }

    var hasCustomPlotRange: Bool {
        switch selectedPlotTab {
        case .cartesian:
            return customXMin != nil || customXMax != nil
        case .bode:
            return customFMin != nil || customFMax != nil
        case .poleZero:
            return false
        }
    }

    // MARK: - Quick Mode Handoff

    func acceptFromQuickMode(expr: String, openPlotTab: ScalarViewModel.PlotTab? = nil) {
        let trimmed = expr.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            if let tab = openPlotTab {
                selectedPlotTab = tab
                showPlotPane = true
            }
            evaluateActiveSheet()
            return
        }

        guard var sheet = activeSheet else { return }
        let targetLineID: UUID
        if sheet.lines.count == 1, sheet.lines[0].input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sheet.lines[0].input = trimmed
            targetLineID = sheet.lines[0].id
        } else {
            let newLine = ScratchpadLine(input: trimmed)
            sheet.lines.append(newLine)
            targetLineID = newLine.id
        }

        scratchpadStore.updateLines(sheetID: sheet.id, lines: sheet.lines)
        selectedLineID = targetLineID
        requestedFocusLineID = targetLineID

        if let tab = openPlotTab {
            selectedPlotTab = tab
            showPlotPane = true
        }

        sheetEvalTask?.cancel()
        sheetEvalTask = Task { [weak self] in
            guard let self else { return }
            await self.runActiveSheetEvaluation()
            guard !Task.isCancelled else { return }
            self.syncInspectorAndPlotForSelectedLine(
                explicitPlotRequest: openPlotTab != nil,
                preservePlotTab: openPlotTab != nil
            )
        }
    }

    // MARK: - Sheet Management (Per-Window Active Tab)

    func selectSheet(id: UUID) {
        guard activeSheetID != id else { return }
        activeSheetID = id
        selectedLineID = nil
        pinnedPlotLineIDs = []
        openScrubberLineIDs = []
        scrubberBounds = [:]
        lineNumericValues = [:]
        inspectorItems = []
        activeBindings = []
        activePlotExpr = ""
        activePlotLabel = ""
        activePlotLineID = nil
        activePlotPayload = nil
        activePlotError = nil
        resetCustomRanges()
        evaluateActiveSheet()
    }

    @discardableResult
    func addSheet(title: String? = nil) -> ScratchpadSheet {
        let sheet = scratchpadStore.addSheet(title: title)
        activeSheetID = sheet.id
        selectedLineID = sheet.lines.first?.id
        requestedFocusLineID = sheet.lines.first?.id
        pinnedPlotLineIDs = []
        openScrubberLineIDs = []
        scrubberBounds = [:]
        lineNumericValues = [:]
        inspectorItems = []
        activeBindings = []
        activePlotExpr = ""
        activePlotLabel = ""
        activePlotLineID = nil
        activePlotPayload = nil
        activePlotError = nil
        resetCustomRanges()
        evaluateActiveSheet()
        return sheet
    }

    func deleteSheet(id: UUID, announce: Bool = true) {
        guard let closedIndex = scratchpadStore.sheets.firstIndex(where: { $0.id == id }) else { return }
        let closedSheet = scratchpadStore.sheets[closedIndex]
        let wasOnlySheet = scratchpadStore.sheets.count == 1
        let wasActive = activeSheet?.id == id
        scratchpadStore.deleteSheet(id: id)
        let placeholderID = wasOnlySheet ? scratchpadStore.sheets.first?.id : nil
        registerUndo("Close Sheet") { vm in
            vm.restoreClosedSheet(closedSheet, at: closedIndex, placeholderID: placeholderID)
        }
        if announce {
            showToast("Closed “\(closedSheet.title)” · ⌘Z to Undo", seconds: 3)
        }
        if wasActive {
            activeSheetID = scratchpadStore.sheets.first?.id
            selectedLineID = nil
            pinnedPlotLineIDs = []
            openScrubberLineIDs = []
            scrubberBounds = [:]
            lineNumericValues = [:]
            inspectorItems = []
            activeBindings = []
            activePlotExpr = ""
            activePlotLabel = ""
            activePlotLineID = nil
            activePlotPayload = nil
            activePlotError = nil
            resetCustomRanges()
            evaluateActiveSheet()
        }
    }

    private func restoreClosedSheet(_ sheet: ScratchpadSheet, at index: Int, placeholderID: UUID?) {
        scratchpadStore.restoreSheet(sheet, at: index, replacingPlaceholder: placeholderID)
        if activeSheetID == sheet.id {
            evaluateActiveSheet()
        } else {
            selectSheet(id: sheet.id)
        }
        registerUndo("Close Sheet") { vm in
            vm.deleteSheet(id: sheet.id, announce: false)
        }
    }

    func renameSheet(id: UUID, title: String) {
        scratchpadStore.renameSheet(id: id, title: title)
    }

    func clearActiveSheet(announce: Bool = true) {
        guard let sheet = activeSheet else { return }
        let previousLines = sheet.lines
        registerUndo("Clear Sheet") { vm in
            vm.restoreClearedSheet(sheetID: sheet.id, lines: previousLines)
        }
        let fresh = ScratchpadLine()
        scratchpadStore.updateLines(sheetID: sheet.id, lines: [fresh])
        selectedLineID = fresh.id
        requestedFocusLineID = fresh.id
        pinnedPlotLineIDs = []
        openScrubberLineIDs = []
        scrubberBounds = [:]
        lineNumericValues = [:]
        inspectorItems = []
        activeBindings = []
        activePlotExpr = ""
        activePlotLabel = ""
        activePlotLineID = nil
        activePlotPayload = nil
        activePlotError = nil
        resetCustomRanges()
        if announce {
            showToast("Cleared Sheet · ⌘Z to Undo", seconds: 3)
        }
    }

    private func restoreClearedSheet(sheetID: UUID, lines: [ScratchpadLine]) {
        guard scratchpadStore.sheets.contains(where: { $0.id == sheetID }) else { return }
        selectSheet(id: sheetID)
        scratchpadStore.updateLines(sheetID: sheetID, lines: lines)
        selectedLineID = lines.first?.id
        evaluateActiveSheet()
        registerUndo("Clear Sheet") { vm in
            vm.clearActiveSheet(announce: false)
        }
    }

    // MARK: - Scratchpad Line CRUD & Keyboard Flow

    func updateLineInput(id: UUID, text: String, delayMs: Int = 90) {
        guard let sheet = activeSheet,
              let line = sheet.lines.first(where: { $0.id == id })
        else { return }
        guard line.input != text else { return }
        scratchpadStore.updateLineInput(sheetID: sheet.id, lineID: id, input: text)
        selectedLineID = id
        scheduleSheetEvaluation(delayMs: delayMs)
    }

    @discardableResult
    func appendLine(text: String = "") -> UUID? {
        guard var sheet = activeSheet else { return nil }
        let newLine = ScratchpadLine(input: text)
        sheet.lines.append(newLine)
        scratchpadStore.updateLines(sheetID: sheet.id, lines: sheet.lines)
        selectedLineID = newLine.id
        requestedFocusLineID = newLine.id
        if !text.isEmpty {
            evaluateActiveSheet()
        }
        return newLine.id
    }

    @discardableResult
    func insertLineAfter(id: UUID, text: String = "", recordCurrentToHistory: Bool = true) -> UUID? {
        guard var sheet = activeSheet,
              let idx = sheet.lines.firstIndex(where: { $0.id == id })
        else { return nil }

        if recordCurrentToHistory {
            recordLineToHistoryIfEvaluated(sheet.lines[idx])
        }

        let newLine = ScratchpadLine(input: text)
        sheet.lines.insert(newLine, at: idx + 1)
        scratchpadStore.updateLines(sheetID: sheet.id, lines: sheet.lines)
        selectedLineID = newLine.id
        requestedFocusLineID = newLine.id
        if !text.isEmpty {
            evaluateActiveSheet()
        }
        return newLine.id
    }

    @discardableResult
    func deleteLine(id: UUID, announce: Bool = true) -> UUID? {
        guard let sheet = activeSheet,
              let deletedIndex = sheet.lines.firstIndex(where: { $0.id == id })
        else { return nil }
        let deletedLine = sheet.lines[deletedIndex]
        registerUndo("Delete Line") { vm in
            vm.restoreDeletedLine(deletedLine, at: deletedIndex, sheetID: sheet.id)
        }
        if announce && !deletedLine.input.trimmingCharacters(in: .whitespaces).isEmpty {
            showToast("Deleted Line · ⌘Z to Undo", seconds: 3)
        }

        pinnedPlotLineIDs.removeAll { $0 == id }
        openScrubberLineIDs.remove(id)
        scrubberBounds.removeValue(forKey: id)
        lineNumericValues.removeValue(forKey: id)

        let nextFocusID = scratchpadStore.deleteLine(sheetID: sheet.id, lineID: id)
        selectedLineID = nextFocusID
        requestedFocusLineID = nextFocusID
        if activePlotLineID == id {
            activePlotLineID = nil
            activePlotExpr = ""
            activePlotLabel = ""
            activePlotPayload = nil
            activePlotError = nil
        }
        if sheet.lines.count <= 1 {
            inspectorItems = []
        }
        evaluateActiveSheet()
        return nextFocusID
    }

    private func restoreDeletedLine(_ line: ScratchpadLine, at index: Int, sheetID: UUID) {
        guard scratchpadStore.sheets.contains(where: { $0.id == sheetID }) else { return }
        selectSheet(id: sheetID)
        guard scratchpadStore.restoreLine(line, at: index, sheetID: sheetID) else { return }
        selectedLineID = line.id
        requestedFocusLineID = line.id
        evaluateActiveSheet()
        registerUndo("Delete Line") { vm in
            _ = vm.deleteLine(id: line.id, announce: false)
        }
    }

    // MARK: - History Removal (Undoable)

    func deleteHistoryEntry(id: UUID) {
        guard let removed = historyStore.delete(id: id) else { return }
        registerHistoryUndo("Delete History Entry", removed: [removed])
    }

    func clearUnpinnedHistory() {
        let removed = historyStore.clearUnpinned()
        guard !removed.isEmpty else { return }
        registerHistoryUndo("Clear History", removed: removed)
        let noun = removed.count == 1 ? "entry" : "entries"
        showToast("Cleared \(removed.count) \(noun) · ⌘Z to Undo", seconds: 3)
    }

    private func registerHistoryUndo(_ name: String, removed: [HistoryEntry]) {
        registerUndo(name) { vm in
            vm.historyStore.restore(removed)
            // Redo removes the same entries again.
            vm.registerUndo(name) { vm in
                for entry in removed {
                    _ = vm.historyStore.delete(id: entry.id)
                }
                vm.registerHistoryUndo(name, removed: removed)
            }
        }
    }

    /// Registers an undo action on the window's undo manager. Undo runs on the main thread;
    /// an action registered while undoing becomes the redo, as usual for `UndoManager`.
    private func registerUndo(_ name: String, _ action: @escaping @MainActor (WorkbenchViewModel) -> Void) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                action(target)
            }
        }
        undoManager.setActionName(name)
    }

    @discardableResult
    func duplicateLine(id: UUID) -> UUID? {
        guard let sheet = activeSheet else { return nil }
        if let duplicated = scratchpadStore.duplicateLine(sheetID: sheet.id, lineID: id) {
            selectedLineID = duplicated.id
            requestedFocusLineID = duplicated.id
            evaluateActiveSheet()
            let copyID = duplicated.id
            registerUndo("Duplicate Line") { vm in
                _ = vm.deleteLine(id: copyID, announce: false)
            }
            return duplicated.id
        }
        return nil
    }

    func moveLine(id: UUID, direction: Int) {
        guard let sheet = activeSheet,
              let idx = sheet.lines.firstIndex(where: { $0.id == id })
        else { return }
        let targetIdx = idx + direction
        guard targetIdx >= 0 && targetIdx < sheet.lines.count else { return }
        scratchpadStore.moveLine(sheetID: sheet.id, fromIndex: idx, toIndex: targetIdx)
        selectedLineID = id
        requestedFocusLineID = id
        evaluateActiveSheet()
        // Undo moves it back; that move registers the redo.
        registerUndo(direction < 0 ? "Move Line Up" : "Move Line Down") { vm in
            vm.moveLine(id: id, direction: -direction)
        }
    }

    @discardableResult
    func focusAdjacentLine(from id: UUID, offset: Int) -> UUID? {
        guard let sheet = activeSheet,
              let idx = sheet.lines.firstIndex(where: { $0.id == id })
        else { return nil }
        let targetIdx = min(max(idx + offset, 0), sheet.lines.count - 1)
        let targetID = sheet.lines[targetIdx].id
        selectedLineID = targetID
        requestedFocusLineID = targetID
        scheduleSelectionSync(for: targetID)
        return targetID
    }

    func insertHistoryEntry(_ entry: HistoryEntry) {
        guard var sheet = activeSheet else { return }
        let targetID: UUID
        if sheet.lines.count == 1, sheet.lines[0].input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sheet.lines[0].input = entry.input
            sheet.lines[0].lastExact = entry.exact
            sheet.lines[0].lastLatex = entry.latex
            sheet.lines[0].lastNumeric = entry.numeric
            targetID = sheet.lines[0].id
        } else {
            let newLine = ScratchpadLine(
                input: entry.input,
                lastExact: entry.exact,
                lastLatex: entry.latex,
                lastNumeric: entry.numeric
            )
            sheet.lines.append(newLine)
            targetID = newLine.id
        }
        scratchpadStore.updateLines(sheetID: sheet.id, lines: sheet.lines)
        selectedLineID = targetID
        requestedFocusLineID = targetID
        evaluateActiveSheet()
        registerUndo("Insert from History") { vm in
            _ = vm.deleteLine(id: targetID, announce: false)
        }
    }

    func insertInspectorItem(_ item: InspectorDisplayItem) {
        let expr = item.exact.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expr.isEmpty else { return }
        if let selected = selectedLineID {
            insertLineAfter(id: selected, text: expr, recordCurrentToHistory: false)
        } else {
            appendLine(text: expr)
        }
        showToast("Inserted \(item.label)")
    }

    private func recordLineToHistoryIfEvaluated(_ line: ScratchpadLine) {
        let trimmed = expressionText(of: line).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !isCommentInput(trimmed),
              line.lastError == nil,
              let exact = line.lastExact,
              !exact.isEmpty
        else { return }

        let env = collectEnvBefore(lineID: line.id)
        let opts = settings.parserOptions(
            scratchpadMode: true,
            knownVariables: env.knownVars,
            knownFunctions: env.knownFuncs
        )
        let parsed = MathParser.parse(trimmed, options: opts)
        let canonical = parsed.isAssignment?.rhs ?? parsed.canonicalExpr
        historyStore.record(
            input: trimmed,
            canonicalExpr: canonical.isEmpty ? trimmed : canonical,
            exact: exact,
            latex: line.lastLatex ?? exact,
            numeric: line.lastNumeric
        )
    }

    // MARK: - Sheet Evaluation (Non-Clobbering, Raw Values + User Functions)

    func scheduleSheetEvaluation(delayMs: Int = 90) {
        sheetEvalTask?.cancel()
        sheetEvalTask = Task { [weak self] in
            if delayMs > 0 {
                try? await Task.sleep(for: .milliseconds(delayMs))
            }
            guard !Task.isCancelled, let self else { return }
            await self.runActiveSheetEvaluation()
            guard !Task.isCancelled else { return }
            if self.showInspector || self.showPlotPane {
                self.syncInspectorAndPlotForSelectedLine(explicitPlotRequest: false, preservePlotTab: true)
            }
        }
    }

    func evaluateActiveSheet() {
        sheetEvalTask?.cancel()
        sheetEvalTask = Task { [weak self] in
            guard let self else { return }
            await self.runActiveSheetEvaluation()
            guard !Task.isCancelled else { return }
            if self.showInspector || self.showPlotPane {
                self.syncInspectorAndPlotForSelectedLine(explicitPlotRequest: false, preservePlotTab: true)
            }
        }
    }

    private func runActiveSheetEvaluation() async {
        guard let sheet = activeSheet else { return }
        let sheetID = sheet.id
        let linesSnapshot = sheet.lines
        evalGeneration &+= 1
        let gen = evalGeneration

        var varsEnv: [String: String] = [:]
        var funcsEnv: [String: UserFunctionDef] = [:]
        var knownVars: Set<String> = []
        var knownFuncs: Set<String> = []
        var outputs: [UUID: ScratchpadLineEvalOutput] = [:]
        var bindings: [SheetBindingItem] = []
        var numericCache: [UUID: Double] = [:]

        let angleMode = settings.angleMode
        let imagUnit = settings.imagUnit
        let precision = settings.decimalPrecision
        let autoNumeric = settings.autoNumericFallback
        let numberFormat = settings.numberFormat

        await syncEngineConfig()

        for line in linesSnapshot {
            guard !Task.isCancelled, gen == evalGeneration else { return }
            let raw = expressionText(of: line).trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.isEmpty || isCommentInput(raw) {
                outputs[line.id] = ScratchpadLineEvalOutput()
                continue
            }

            let opts = settings.parserOptions(
                scratchpadMode: true,
                knownVariables: knownVars,
                knownFunctions: knownFuncs
            )
            let parsed = MathParser.parse(raw, options: opts)

            if parsed.intent == .empty || parsed.intent == .comment {
                outputs[line.id] = ScratchpadLineEvalOutput()
                continue
            }

            // User-defined function: e.g. f(x) = sin(x)/x, H(s) = 1/(1+s*R*C)
            if let fn = parsed.functionAssignment, let params = fn.params, !params.isEmpty {
                let def = UserFunctionDef(name: fn.name, params: params, body: fn.rhs)
                funcsEnv[fn.name] = def
                knownFuncs.insert(fn.name)
                let sig = "\(fn.name)(\(params.joined(separator: ", ")))"
                let exactStr = "\(sig) = \(fn.rhs)"
                let isFreqParam = params.contains("s") || params.contains("w") || params.contains("omega")
                outputs[line.id] = ScratchpadLineEvalOutput(
                    exact: exactStr,
                    latex: parsed.interpretedLatex,
                    numeric: nil,
                    rawValue: fn.rhs,
                    polar: nil,
                    db: nil,
                    bases: nil,
                    kind: .expression,
                    plotHint: isFreqParam ? .bode : .plot2d,
                    error: nil
                )
                bindings.removeAll { $0.id == "fn:\(fn.name)" }
                bindings.append(SheetBindingItem(
                    id: "fn:\(fn.name)",
                    name: sig,
                    displayValue: fn.rhs,
                    rawCopyValue: exactStr,
                    isFunction: true
                ))
                continue
            }

            let evalExpr: String
            let assignName: String?
            if let assign = parsed.isAssignment {
                assignName = assign.name
                evalExpr = assign.rhs
            } else {
                assignName = nil
                evalExpr = parsed.canonicalExpr
            }

            guard !evalExpr.isEmpty else {
                outputs[line.id] = ScratchpadLineEvalOutput()
                continue
            }

            do {
                let cacheKey = SheetEvalKey(
                    expr: evalExpr,
                    vars: varsEnv,
                    funcs: funcsEnv,
                    angleMode: angleMode,
                    imagUnit: imagUnit,
                    precision: max(precision, 10),
                    autoNumericFallback: autoNumeric
                )
                let res: EvalResult
                if let cached = sheetEvalCache[cacheKey] {
                    res = cached
                } else {
                    res = try await engine.eval(
                        expr: evalExpr,
                        vars: varsEnv,
                        funcs: funcsEnv,
                        angleMode: angleMode,
                        imagUnit: imagUnit,
                        precision: max(precision, 10),
                        autoNumericFallback: autoNumeric,
                        cancelInFlight: false
                    )
                    guard !Task.isCancelled, gen == evalGeneration else { return }
                    onEngineRunning?()
                    if res.error != "cancelled" {
                        if sheetEvalCache.count >= Self.sheetEvalCacheCapacity {
                            sheetEvalCache.removeAll(keepingCapacity: true)
                        }
                        sheetEvalCache[cacheKey] = res
                    }
                }
                guard !Task.isCancelled, gen == evalGeneration else { return }

                if res.ok {
                    let formattedNumeric: String?
                    if let isComplex = res.isComplex, isComplex, let re = res.numericValue, let im = res.imagValue {
                        formattedNumeric = ScalarNumberFormatter.formatComplex(
                            real: re,
                            imag: im,
                            imagUnit: imagUnit,
                            style: numberFormat,
                            precision: precision
                        )
                    } else if let val = res.numericValue, val.isFinite {
                        formattedNumeric = ScalarNumberFormatter.format(
                            val,
                            style: numberFormat,
                            precision: precision
                        )
                        numericCache[line.id] = val
                    } else if let items = res.numericItems,
                              let formatted = ScalarNumberFormatter.formatNumericItems(
                                  items, imagUnit: imagUnit, style: numberFormat, precision: precision
                              ) {
                        // Solutions and systems in the user's number style.
                        formattedNumeric = formatted
                    } else {
                        formattedNumeric = res.numeric
                    }

                    var polarStr: String? = nil
                    var dbStr: String? = nil
                    if let polar = res.polar {
                        polarStr = ScalarNumberFormatter.formatPolar(
                            mag: polar.mag,
                            angleDeg: polar.angleDeg,
                            style: numberFormat,
                            precision: min(precision, 4)
                        )
                        if let db = polar.db, db.isFinite {
                            dbStr = ScalarNumberFormatter.formatDB(db, precision: 3)
                        }
                    }

                    // Store RAW engine value (preferring exact rational/symbolic over rounded decimal;
                    // NEVER UI-formatted strings like "4.7 k"!).
                    let rawVal = Self.pickRawEngineValue(res: res, fallbackExpr: evalExpr)

                    // Promote formatted numeric display when `exact` is just an unevaluated transcendental echo
                    // (e.g. `ln(10)` -> `2.30259`), while preserving `rawVal` for downstream chaining & Inspector.
                    let displayExact: String?
                    let displayLatex: String?
                    if let formatted = formattedNumeric,
                       !formatted.isEmpty,
                       ScalarViewModel.shouldPromoteNumericDisplay(exact: res.exact ?? "", inputExpr: evalExpr, res: res) {
                        displayExact = formatted
                        displayLatex = ScalarViewModel.numericDisplayLatex(formatted)
                    } else {
                        displayExact = res.exact
                        displayLatex = res.latex ?? res.exact
                    }

                    outputs[line.id] = ScratchpadLineEvalOutput(
                        exact: displayExact,
                        latex: displayLatex,
                        numeric: formattedNumeric,
                        rawValue: rawVal,
                        polar: polarStr,
                        db: dbStr,
                        bases: res.bases,
                        kind: res.kind,
                        plotHint: res.plotHint,
                        error: nil
                    )

                    if let name = assignName {
                        varsEnv[name] = rawVal
                        knownVars.insert(name)
                        let displayVal = formattedNumeric ?? res.exact ?? rawVal
                        bindings.removeAll { $0.id == "var:\(name)" }
                        bindings.append(SheetBindingItem(
                            id: "var:\(name)",
                            name: name,
                            displayValue: displayVal,
                            rawCopyValue: res.exact ?? rawVal,
                            isFunction: false
                        ))
                    }
                } else {
                    outputs[line.id] = ScratchpadLineEvalOutput(error: res.error ?? "Error")
                }
            } catch EngineError.cancelled {
                // Ignore superseded evaluations
            } catch {
                guard !Task.isCancelled, gen == evalGeneration else { return }
                outputs[line.id] = ScratchpadLineEvalOutput(error: error.localizedDescription)
            }
        }

        guard !Task.isCancelled, gen == evalGeneration else { return }
        lineNumericValues = numericCache
        activeBindings = bindings
        // Apply ONLY output fields — never clobbers `line.input` if the user kept typing!
        scratchpadStore.applyEvalResults(sheetID: sheetID, outputs: outputs)
    }

    private static func pickRawEngineValue(res: EvalResult, fallbackExpr: String) -> String {
        if let exact = res.exact?.trimmingCharacters(in: .whitespacesAndNewlines), !exact.isEmpty {
            return exact
        }
        if let numeric = res.numeric?.trimmingCharacters(in: .whitespacesAndNewlines), !numeric.isEmpty {
            return numeric
        }
        return fallbackExpr
    }

    // MARK: - Selection, Environment Collection & Live Inspector/Plotter Sync

    private struct SheetEnvironment {
        var vars: [String: String] = [:]
        var funcs: [String: UserFunctionDef] = [:]
        var knownVars: Set<String> = []
        var knownFuncs: Set<String> = []
    }

    private func collectEnvBefore(lineID: UUID) -> SheetEnvironment {
        guard let sheet = activeSheet else { return SheetEnvironment() }
        var env = SheetEnvironment()
        for line in sheet.lines {
            if line.id == lineID { break }
            let trimmed = expressionText(of: line).trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || isCommentInput(trimmed) { continue }

            let opts = settings.parserOptions(
                scratchpadMode: true,
                knownVariables: env.knownVars,
                knownFunctions: env.knownFuncs
            )
            let parsed = MathParser.parse(trimmed, options: opts)

            if let fn = parsed.functionAssignment, let params = fn.params, !params.isEmpty {
                env.funcs[fn.name] = UserFunctionDef(name: fn.name, params: params, body: fn.rhs)
                env.knownFuncs.insert(fn.name)
            } else if let assign = parsed.isAssignment {
                // CRITICAL: Always use raw engine value (`lastRawValue` / `lastExact` / `assign.rhs`),
                // NEVER UI-formatted `lastNumeric` ("4.7 k")!
                let rawVal = line.lastRawValue ?? line.lastExact ?? assign.rhs
                env.vars[assign.name] = rawVal
                env.knownVars.insert(assign.name)
            }
        }
        return env
    }

    func onLineFocused(_ lineID: UUID) {
        selectedLineID = lineID
        scheduleSelectionSync(for: lineID)
    }

    func selectLineForInspection(_ line: ScratchpadLine, openInspector: Bool = false) {
        selectedLineID = line.id
        if openInspector {
            showInspector = true
        }
        syncInspectorAndPlot(for: line, explicitPlotRequest: false, preservePlotTab: false)
    }

    func plotLine(_ line: ScratchpadLine) {
        selectedLineID = line.id
        showPlotPane = true
        syncInspectorAndPlot(for: line, explicitPlotRequest: true, preservePlotTab: false)
    }

    private func scheduleSelectionSync(for lineID: UUID) {
        selectionSyncTask?.cancel()
        selectionSyncTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled, let self else { return }
            guard self.selectedLineID == lineID else { return }
            if let line = self.activeSheet?.lines.first(where: { $0.id == lineID }) {
                self.syncInspectorAndPlot(for: line, explicitPlotRequest: false, preservePlotTab: false)
            }
        }
    }

    private func syncInspectorAndPlotForSelectedLine(explicitPlotRequest: Bool, preservePlotTab: Bool) {
        guard let sheet = activeSheet else { return }
        if let selID = selectedLineID, let line = sheet.lines.first(where: { $0.id == selID }) {
            syncInspectorAndPlot(for: line, explicitPlotRequest: explicitPlotRequest, preservePlotTab: preservePlotTab)
        } else if showPlotPane, !activePlotExpr.isEmpty {
            refreshActivePlot(resetKey: false)
        }
    }

    private struct ResolvedLinePlotTarget {
        let lineID: UUID
        let expr: String
        let label: String
        let freeVars: [String]
        let plotVar: String?
        let preferBode: Bool
        let vars: [String: String]
        let funcs: [String: UserFunctionDef]
    }

    private func resolveLineTarget(_ line: ScratchpadLine) -> ResolvedLinePlotTarget? {
        let trimmed = expressionText(of: line).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isCommentInput(trimmed) else { return nil }

        let env = collectEnvBefore(lineID: line.id)
        let opts = settings.parserOptions(
            scratchpadMode: true,
            knownVariables: env.knownVars,
            knownFunctions: env.knownFuncs
        )
        let parsed = MathParser.parse(trimmed, options: opts)
        guard parsed.intent != .empty, parsed.intent != .comment else { return nil }

        let expr: String
        let label: String
        var freeVars: [String]

        if let fn = parsed.functionAssignment, let params = fn.params, !params.isEmpty {
            expr = fn.rhs
            label = "\(fn.name)(\(params.joined(separator: ",")))"
            let extraVars = parsed.detectedVariables.filter { !env.vars.keys.contains($0) && !env.funcs.keys.contains($0) && !params.contains($0) }
            freeVars = params + extraVars
        } else if let assign = parsed.isAssignment {
            expr = assign.rhs
            label = "\(assign.name) = \(assign.rhs)"
            freeVars = parsed.detectedVariables.filter { !env.vars.keys.contains($0) && !env.funcs.keys.contains($0) }
        } else {
            expr = parsed.canonicalExpr
            label = trimmed
            freeVars = parsed.detectedVariables.filter { !env.vars.keys.contains($0) && !env.funcs.keys.contains($0) }
        }

        // If the expression references a sheet variable that itself holds a symbolic/s-domain expression
        // (e.g. line 1: `H = 1/(1+s*R*C)`, line 2: `H`), inspect the evaluated raw expression for free vars.
        if freeVars.isEmpty, let rawEvaluated = line.lastRawValue ?? line.lastExact, !rawEvaluated.isEmpty {
            let evalParsed = MathParser.parse(rawEvaluated, options: settings.parserOptions(scratchpadMode: false))
            let inferredVars = evalParsed.detectedVariables.filter { !env.funcs.keys.contains($0) }
            if !inferredVars.isEmpty {
                freeVars = inferredVars
            }
        }

        guard !expr.isEmpty else { return nil }

        let plotVar = Self.resolvePlotVariable(from: freeVars)
        let isFreqDomainVar = plotVar == "s" || plotVar == "w" || plotVar == "omega"
        let preferBode = isFreqDomainVar || line.lastPlotHint == .bode || line.lastKind == .transferFunction

        return ResolvedLinePlotTarget(
            lineID: line.id,
            expr: expr,
            label: label,
            freeVars: freeVars,
            plotVar: plotVar,
            preferBode: preferBode,
            vars: env.vars,
            funcs: env.funcs
        )
    }

    private func syncInspectorAndPlot(
        for line: ScratchpadLine,
        explicitPlotRequest: Bool,
        preservePlotTab: Bool
    ) {
        guard let target = resolveLineTarget(line) else {
            inspectorItems = []
            if explicitPlotRequest {
                activePlotPayload = nil
                activePlotError = "Enter an expression with a variable (such as x, t, s, w, or f) to plot."
            }
            return
        }

        // Load Inspector only when the Inspector pane is visible so hidden analysis never contends with plotting
        if showInspector {
            loadInspector(for: target.expr, vars: target.vars, funcs: target.funcs)
        }

        // A line with nothing to plot (`R = 4.7k`) keeps the plot of the last line that had one,
        // redrawn with the sheet's current values, so editing a component updates its curve
        // instead of blanking the plot.
        if target.plotVar == nil, !explicitPlotRequest, refreshPlotOfPlottedLine(excluding: line.id) {
            return
        }

        // Update active plot target
        let expressionChanged = (activePlotExpr != target.expr) || (activePlotLineID != target.lineID)
        activePlotLineID = target.lineID
        activePlotExpr = target.expr
        activePlotLabel = target.label
        activePlotVars = target.vars
        activePlotFuncs = target.funcs

        if let pVar = target.plotVar {
            activePlotVar = pVar
            if !preservePlotTab {
                if target.preferBode {
                    if selectedPlotTab == .cartesian {
                        selectedPlotTab = .bode
                    }
                } else {
                    selectedPlotTab = .cartesian
                }
            }
            if expressionChanged {
                resetCustomRanges()
            }
            if showPlotPane {
                refreshActivePlot(resetKey: expressionChanged)
            }
        } else {
            activePlotVar = ""
            if showPlotPane || explicitPlotRequest {
                activePlotPayload = nil
                activePlotError = "No free variable in “\(target.label)” to plot. Try an expression with x, t, s, w, or f."
            }
        }
    }

    /// Re-resolves the line currently on the plot (its variables may have changed) and redraws it.
    /// Returns false when there is no such line any more.
    private func refreshPlotOfPlottedLine(excluding lineID: UUID) -> Bool {
        guard let plottedID = activePlotLineID,
              plottedID != lineID,
              let plotted = activeSheet?.lines.first(where: { $0.id == plottedID }),
              let target = resolveLineTarget(plotted),
              target.plotVar != nil
        else { return false }

        activePlotExpr = target.expr
        activePlotLabel = target.label
        activePlotVars = target.vars
        activePlotFuncs = target.funcs
        if showPlotPane {
            refreshActivePlot(resetKey: false)
        }
        return true
    }

    private static func resolvePlotVariable(from freeVars: [String]) -> String? {
        guard !freeVars.isEmpty else { return nil }
        let preferred = ["s", "w", "omega", "f", "x", "t", "p", "z", "u", "y", "theta"]
        for candidate in preferred where freeVars.contains(candidate) {
            return candidate
        }
        return freeVars.first
    }

    // MARK: - Inspector RPC

    func loadInspector(for expr: String, vars: [String: String], funcs: [String: UserFunctionDef]) {
        inspectorTask?.cancel()
        isLoadingInspector = true
        let angleMode = settings.angleMode
        let imagUnit = settings.imagUnit

        inspectorTask = Task { [weak self] in
            guard let self else { return }
            do {
                let res = try await self.analysisEngine.inspect(
                    expr: expr,
                    vars: vars,
                    funcs: funcs,
                    angleMode: angleMode,
                    imagUnit: imagUnit
                )
                guard !Task.isCancelled else { return }
                self.isLoadingInspector = false
                if res.ok, let items = res.items {
                    self.inspectorItems = items.map {
                        InspectorDisplayItem(id: $0.id, label: $0.label, exact: $0.exact, latex: $0.latex)
                    }
                } else {
                    self.inspectorItems = []
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.isLoadingInspector = false
            }
        }
    }

    // MARK: - Plotter RPC, Live Resampling, Range Controls & Multi-Curve Overlays

    func selectPlotTab(_ tab: ScalarViewModel.PlotTab) {
        guard selectedPlotTab != tab else { return }
        selectedPlotTab = tab
        resetCustomRanges()
        refreshActivePlot(resetKey: true)
    }

    func togglePinLineForPlot(_ lineID: UUID) {
        if let idx = pinnedPlotLineIDs.firstIndex(of: lineID) {
            pinnedPlotLineIDs.remove(at: idx)
            showToast("Unpinned Overlay")
        } else {
            if pinnedPlotLineIDs.count >= 5 {
                pinnedPlotLineIDs.removeFirst()
            }
            pinnedPlotLineIDs.append(lineID)
            showPlotPane = true
            if activePlotExpr.isEmpty, let line = activeSheet?.lines.first(where: { $0.id == lineID }) {
                syncInspectorAndPlot(for: line, explicitPlotRequest: true, preservePlotTab: false)
                showToast("Pinned to Plot Overlay")
                return
            }
            showToast("Pinned to Plot Overlay")
        }
        if showPlotPane {
            refreshActivePlot(resetKey: false)
        }
    }

    func isLinePinnedForPlot(_ lineID: UUID) -> Bool {
        pinnedPlotLineIDs.contains(lineID)
    }

    func clearPinnedPlotLines() {
        pinnedPlotLineIDs.removeAll()
        if showPlotPane {
            refreshActivePlot(resetKey: false)
        }
    }

    func handlePlotRangeChange(minVal: Double, maxVal: Double) {
        guard minVal.isFinite, maxVal.isFinite, maxVal > minVal else { return }
        switch selectedPlotTab {
        case .cartesian:
            customXMin = minVal
            customXMax = maxVal
            currentXRange = (minVal, maxVal)
            refreshActivePlot(resetKey: false)
        case .bode:
            let safeMin = max(minVal, 1e-6)
            let safeMax = max(maxVal, safeMin * 1.1)
            customFMin = safeMin
            customFMax = safeMax
            currentFRange = (safeMin, safeMax)
            refreshActivePlot(resetKey: false)
        case .poleZero:
            break
        }
    }

    func applyCustomPlotRange(minVal: Double, maxVal: Double) {
        guard minVal.isFinite, maxVal.isFinite, maxVal > minVal else {
            showToast("Max must be greater than Min")
            return
        }
        switch selectedPlotTab {
        case .cartesian:
            customXMin = minVal
            customXMax = maxVal
            currentXRange = (minVal, maxVal)
        case .bode:
            guard minVal > 0 else {
                showToast("Frequency must be > 0 Hz")
                return
            }
            customFMin = minVal
            customFMax = maxVal
            currentFRange = (minVal, maxVal)
        case .poleZero:
            return
        }
        refreshActivePlot(resetKey: true)
    }

    func resetPlotRange() {
        resetCustomRanges()
        refreshActivePlot(resetKey: true)
    }

    private func resetCustomRanges() {
        customXMin = nil
        customXMax = nil
        customFMin = nil
        customFMax = nil
        currentXRange = (-10, 10)
        currentFRange = (1, 1e6)
    }

    func refreshActivePlot(resetKey: Bool = false) {
        // If nothing is selected yet, try the first plottable line in the sheet automatically
        if activePlotExpr.isEmpty, let sheet = activeSheet {
            if let selID = selectedLineID,
               let line = sheet.lines.first(where: { $0.id == selID }),
               let target = resolveLineTarget(line) {
                syncInspectorAndPlot(for: line, explicitPlotRequest: false, preservePlotTab: true)
                _ = target
                return
            }
            if let firstPlottable = sheet.lines.reversed().first(where: { resolveLineTarget($0)?.plotVar != nil }) {
                syncInspectorAndPlot(for: firstPlottable, explicitPlotRequest: false, preservePlotTab: false)
                return
            }
        }

        guard !activePlotExpr.isEmpty else {
            activePlotPayload = nil
            activePlotError = nil
            return
        }

        let tab = selectedPlotTab
        let expr = activePlotExpr
        let label = activePlotLabel.isEmpty ? expr : activePlotLabel
        let vars = activePlotVars
        let funcs = activePlotFuncs
        let angleMode = settings.angleMode
        let plotVariable: String
        guard !activePlotVar.isEmpty else {
            activePlotPayload = nil
            activePlotError = tab == .cartesian
                ? "No free variable in “\(label)” to plot. Try an expression with x, t, s, w, or f."
                : "No free variable in “\(label)” (requires a 1-variable transfer function)."
            return
        }
        plotVariable = activePlotVar

        let xMin = customXMin ?? -10.0
        let xMax = customXMax ?? 10.0
        let fMin = customFMin ?? 1.0
        let fMax = customFMax ?? 1e6

        if resetKey || activePlotKey.isEmpty {
            activePlotKey = "\(tab.rawValue)|\(expr)|\(plotVariable)|\(UUID().uuidString.prefix(6))"
        }

        // Snapshot pinned overlay targets from current sheet (excluding active primary line)
        let overlayTargets: [ResolvedLinePlotTarget] = {
            guard let sheet = activeSheet else { return [] }
            return pinnedPlotLineIDs.compactMap { pid in
                guard pid != activePlotLineID,
                      let line = sheet.lines.first(where: { $0.id == pid }),
                      let target = resolveLineTarget(line),
                      target.plotVar != nil
                else { return nil }
                return target
            }
        }()

        plotTask?.cancel()
        isLoadingPlot = true
        activePlotError = nil

        plotTask = Task { [weak self] in
            guard let self else { return }
            do {
                switch tab {
                case .cartesian:
                    let res = try await self.analysisEngine.plot2d(
                        expr: expr,
                        variable: plotVariable,
                        vars: vars,
                        funcs: funcs,
                        xMin: xMin,
                        xMax: xMax,
                        samples: 420,
                        angleMode: angleMode
                    )
                    guard !Task.isCancelled else { return }

                    let pts = res.pointPairs
                    guard res.ok, !pts.isEmpty else {
                        self.isLoadingPlot = false
                        self.activePlotPayload = nil
                        self.activePlotError = res.error ?? "Unable to sample 2D curve for “\(label)”."
                        return
                    }

                    // Sample any pinned overlay curves over the same (xMin, xMax) range
                    var overlays: [Plot2DSeries] = []
                    for (idx, ov) in overlayTargets.enumerated() {
                        guard !Task.isCancelled else { return }
                        let ovVar = ov.plotVar ?? plotVariable
                        if let ovRes = try? await self.analysisEngine.plot2d(
                            expr: ov.expr,
                            variable: ovVar,
                            vars: ov.vars,
                            funcs: ov.funcs,
                            xMin: xMin,
                            xMax: xMax,
                            samples: 360,
                            angleMode: angleMode
                        ), ovRes.ok, ovRes.xs?.isEmpty == false {
                            overlays.append(Plot2DSeries(
                                id: ov.lineID.uuidString,
                                label: ov.label,
                                points: ovRes.pointPairs,
                                colorIndex: idx
                            ))
                        }
                    }

                    guard !Task.isCancelled else { return }
                    self.isLoadingPlot = false
                    self.currentXRange = (xMin, xMax)
                    self.activePlotError = nil
                    self.activePlotPayload = .cartesian(Plot2DData(
                        points: pts,
                        roots: (res.roots ?? []).compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil },
                        extrema: (res.extrema ?? []).compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil },
                        label: label,
                        overlays: overlays,
                        xRange: (xMin, xMax)
                    ))

                case .bode:
                    let res = try await self.analysisEngine.bode(
                        expr: expr,
                        variable: plotVariable,
                        vars: vars,
                        funcs: funcs,
                        fMin: fMin,
                        fMax: fMax,
                        samples: 320
                    )
                    guard !Task.isCancelled else { return }

                    guard res.ok, let freqs = res.freqs, let mag = res.magDb, let phase = res.phaseDeg, !freqs.isEmpty else {
                        self.isLoadingPlot = false
                        self.activePlotPayload = nil
                        self.activePlotError = res.error ?? "Unable to compute Bode response for “\(label)” (requires a 1-variable transfer function)."
                        return
                    }

                    var overlays: [BodeSeries] = []
                    for (idx, ov) in overlayTargets.enumerated() {
                        guard !Task.isCancelled else { return }
                        let ovVar = ov.plotVar ?? plotVariable
                        if let ovRes = try? await self.analysisEngine.bode(
                            expr: ov.expr,
                            variable: ovVar,
                            vars: ov.vars,
                            funcs: ov.funcs,
                            fMin: fMin,
                            fMax: fMax,
                            samples: 260
                        ), ovRes.ok, let f = ovRes.freqs, let m = ovRes.magDb, let p = ovRes.phaseDeg, !f.isEmpty {
                            overlays.append(BodeSeries(
                                id: ov.lineID.uuidString,
                                label: ov.label,
                                freqs: f,
                                magDb: m,
                                phaseDeg: p,
                                colorIndex: idx
                            ))
                        }
                    }

                    guard !Task.isCancelled else { return }
                    self.isLoadingPlot = false
                    self.currentFRange = (fMin, fMax)
                    self.activePlotError = nil
                    self.activePlotPayload = .bode(BodePlotData(
                        freqs: freqs,
                        magDb: mag,
                        phaseDeg: phase,
                        cutoffHz: res.cutoffHz,
                        gainMarginDb: res.gainMarginDb,
                        phaseMarginDeg: res.phaseMarginDeg,
                        overlays: overlays,
                        label: label
                    ))

                case .poleZero:
                    let res = try await self.analysisEngine.poleZero(
                        expr: expr,
                        variable: plotVariable,
                        vars: vars,
                        funcs: funcs
                    )
                    guard !Task.isCancelled else { return }

                    guard res.ok else {
                        self.isLoadingPlot = false
                        self.activePlotPayload = nil
                        self.activePlotError = res.error ?? "Unable to compute poles & zeros for “\(label)” (requires a 1-variable transfer function)."
                        return
                    }

                    self.isLoadingPlot = false
                    self.activePlotError = nil
                    self.activePlotPayload = .poleZero(PoleZeroData(
                        poles: (res.poles ?? []).compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil },
                        zeros: (res.zeros ?? []).compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil }
                    ))
                }
            } catch EngineError.cancelled {
                // Superseded by newer plot request
            } catch {
                guard !Task.isCancelled else { return }
                self.isLoadingPlot = false
                self.activePlotPayload = nil
                self.activePlotError = error.localizedDescription
            }
        }
    }

    // MARK: - Opt-in Interactive Parameter Scrubbing

    /// Returns a scrubber spec if `line` is a simple numeric scalar assignment (e.g. `R = 4.7k`, `C = 100n`, `k = 2.5`).
    func parameterScrubSpec(for line: ScratchpadLine) -> ParameterScrubSpec? {
        let trimmed = expressionText(of: line).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isCommentInput(trimmed) else { return nil }
        guard let eqIdx = trimmed.firstIndex(of: "=") else { return nil }

        let lhs = String(trimmed[..<eqIdx]).trimmingCharacters(in: .whitespaces)
        let rhs = String(trimmed[trimmed.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)
        guard !lhs.isEmpty, !rhs.isEmpty, !rhs.hasPrefix("="), !lhs.contains("(") else { return nil }
        guard lhs.first?.isLetter == true || lhs.first == "_",
              lhs.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" })
        else { return nil }

        guard let parsedVal = Self.parseNumericScalarLiteral(rhs) else { return nil }
        let val = lineNumericValues[line.id] ?? parsedVal
        guard val.isFinite else { return nil }

        if val > 0 {
            return ParameterScrubSpec(
                varName: lhs,
                value: val,
                isLogScale: true,
                defaultMin: val / 10.0,
                defaultMax: val * 10.0
            )
        } else if val == 0 {
            return ParameterScrubSpec(
                varName: lhs,
                value: 0,
                isLogScale: false,
                defaultMin: -10.0,
                defaultMax: 10.0
            )
        } else {
            let span = max(abs(val) * 2.0, 10.0)
            return ParameterScrubSpec(
                varName: lhs,
                value: val,
                isLogScale: false,
                defaultMin: val - span,
                defaultMax: val + span
            )
        }
    }

    func toggleScrubber(for line: ScratchpadLine) {
        if openScrubberLineIDs.contains(line.id) {
            openScrubberLineIDs.remove(line.id)
            scrubberBounds.removeValue(forKey: line.id)
        } else if let spec = parameterScrubSpec(for: line) {
            openScrubberLineIDs.insert(line.id)
            scrubberBounds[line.id] = (spec.defaultMin, spec.defaultMax, spec.isLogScale)
        }
    }

    func scrubberRange(for line: ScratchpadLine, spec: ParameterScrubSpec) -> (min: Double, max: Double, isLog: Bool) {
        if let existing = scrubberBounds[line.id] {
            return existing
        }
        return (spec.defaultMin, spec.defaultMax, spec.isLogScale)
    }

    func shiftScrubberDecade(for lineID: UUID, factor: Double) {
        guard let current = scrubberBounds[lineID], current.isLog else { return }
        let newMin = max(1e-15, current.min * factor)
        let newMax = min(1e15, current.max * factor)
        guard newMax > newMin else { return }
        scrubberBounds[lineID] = (newMin, newMax, true)
    }

    func applyScrubbedValue(lineID: UUID, varName: String, newValue: Double) {
        guard newValue.isFinite else { return }
        lineNumericValues[lineID] = newValue
        let formatted = Self.formatEngineeringInput(newValue)
        // Keep a trailing note such as `# Ω` while the value changes.
        let note = activeSheet?.lines.first(where: { $0.id == lineID }).flatMap { ScratchpadLineParts.split($0.input).note }
        let suffix = note.map { "  # \($0)" } ?? ""
        updateLineInput(id: lineID, text: "\(varName) = \(formatted)\(suffix)", delayMs: 32)
    }

    private static func parseNumericScalarLiteral(_ raw: String) -> Double? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return nil }

        let siMap: [Character: Double] = [
            "f": 1e-15, "p": 1e-12, "n": 1e-9, "u": 1e-6, "µ": 1e-6, "μ": 1e-6,
            "m": 1e-3, "k": 1e3, "M": 1e6, "G": 1e9, "T": 1e12
        ]

        var multiplier = 1.0
        if let last = s.last, let mult = siMap[last], s.count >= 2 {
            let beforeLast = s[s.index(before: s.endIndex) > s.startIndex ? s.index(s.endIndex, offsetBy: -2) : s.startIndex]
            if beforeLast.isNumber || beforeLast == "." {
                multiplier = mult
                s.removeLast()
            }
        }

        // Strict numeric check (no operators inside RHS)
        guard let base = Double(s), base.isFinite else { return nil }
        return base * multiplier
    }

    static func formatEngineeringInput(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        if value == 0 || abs(value) < 1e-18 { return "0" }

        let sign = value < 0 ? "-" : ""
        let absVal = abs(value)

        // Values near unity stay plain decimal (e.g. 2.5, 42.3, 0.25)
        if absVal >= 0.1 && absVal < 1000.0 {
            return "\(sign)\(formatSigDigits(absVal, sigFigs: 3))"
        }

        let log10Val = floor(log10(absVal))
        var engExp = Int(floor(log10Val / 3.0)) * 3
        var scaled = absVal / pow(10.0, Double(engExp))
        if scaled >= 999.5 {
            scaled /= 1000.0
            engExp += 3
        }

        let siTable: [Int: String] = [
            -15: "f", -12: "p", -9: "n", -6: "u", -3: "m",
            0: "", 3: "k", 6: "M", 9: "G", 12: "T"
        ]
        let mantissa = formatSigDigits(scaled, sigFigs: 3)
        if let suffix = siTable[engExp] {
            return "\(sign)\(mantissa)\(suffix)"
        }
        return "\(sign)\(mantissa)e\(engExp)"
    }

    private static func formatSigDigits(_ absVal: Double, sigFigs: Int) -> String {
        guard absVal > 0 else { return "0" }
        let intDigits = Int(floor(log10(absVal))) + 1
        let fracDigits = max(0, sigFigs - intDigits)
        let str = fracDigits == 0
            ? String(format: "%.0f", absVal)
            : String(format: "%.\(fracDigits)f", absVal)
        guard str.contains(".") else { return str }
        var out = str
        while out.last == "0" { out.removeLast() }
        if out.last == "." { out.removeLast() }
        return out
    }

    // MARK: - Commands on the Selected Line (menus and the command palette)

    /// What a line calculates: its input without a trailing `# note`.
    func expressionText(of line: ScratchpadLine) -> String {
        ScratchpadLineParts.split(line.input).expression
    }

    var selectedLine: ScratchpadLine? {
        guard let id = selectedLineID else { return nil }
        return activeSheet?.lines.first(where: { $0.id == id })
    }

    /// The selected line when it holds something to calculate; otherwise says why not and returns nil.
    private func selectedCalculableLine() -> ScratchpadLine? {
        guard let line = selectedLine else {
            showToast("Select a line first")
            return nil
        }
        let trimmed = expressionText(of: line).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isCommentInput(trimmed) else {
            showToast("This line has nothing to calculate")
            return nil
        }
        return line
    }

    func inspectSelectedLine() {
        guard let line = selectedCalculableLine() else { return }
        selectLineForInspection(line, openInspector: true)
    }

    func plotSelectedLine() {
        guard let line = selectedCalculableLine() else { return }
        plotLine(line)
    }

    func togglePinSelectedLine() {
        guard let line = selectedCalculableLine() else { return }
        togglePinLineForPlot(line.id)
    }

    func toggleScrubberForSelectedLine() {
        guard let line = selectedLine else {
            showToast("Select a line first")
            return
        }
        guard parameterScrubSpec(for: line) != nil else {
            showToast("Only a value like R = 4.7k can be scrubbed")
            return
        }
        toggleScrubber(for: line)
    }

    func copySelectedResult() {
        guard let line = selectedLine, let value = line.lastExact ?? line.lastNumeric, !value.isEmpty else {
            showToast("No result to copy")
            return
        }
        copyText(value, label: "Result")
    }

    func copySelectedDecimal() {
        guard let line = selectedLine, let value = line.lastNumeric ?? line.lastExact, !value.isEmpty else {
            showToast("No result to copy")
            return
        }
        copyText(value, label: "Decimal")
    }

    func copySelectedLatex() {
        guard let line = selectedLine, let latex = line.lastLatex ?? line.lastExact, !latex.isEmpty else {
            showToast("No result to copy")
            return
        }
        copyText(latex, label: "LaTeX")
    }

    func duplicateSelectedLine() {
        guard let id = selectedLineID else {
            showToast("Select a line first")
            return
        }
        _ = duplicateLine(id: id)
    }

    func moveSelectedLine(direction: Int) {
        guard let id = selectedLineID else { return }
        moveLine(id: id, direction: direction)
    }

    func closeActiveSheet() {
        guard let sheet = activeSheet else { return }
        deleteSheet(id: sheet.id)
    }

    func requestRenameActiveSheet() {
        renameSheetRequest &+= 1
    }

    func togglePlotPane() {
        showPlotPane.toggle()
        if showPlotPane {
            refreshActivePlot(resetKey: false)
        }
    }

    /// Puts `text` on the selected line when that line is empty, otherwise on a new line below it
    /// (the command palette's examples). Undo takes the new line out again.
    func insertLineText(_ text: String) {
        if let line = selectedLine, line.input.trimmingCharacters(in: .whitespaces).isEmpty {
            updateLineInput(id: line.id, text: text, delayMs: 0)
            requestedFocusLineID = line.id
            return
        }
        let newID: UUID?
        if let anchor = selectedLineID ?? activeSheet?.lines.last?.id {
            newID = insertLineAfter(id: anchor, text: text, recordCurrentToHistory: false)
        } else {
            newID = appendLine(text: text)
        }
        if let newID {
            registerUndo("Insert Line") { vm in
                _ = vm.deleteLine(id: newID, announce: false)
            }
        }
    }

    // MARK: - Settings Toggles, Export & Clipboard

    func toggleAngleMode() {
        settings.angleMode = settings.angleMode == .rad ? .deg : .rad
    }

    func toggleImagUnit() {
        settings.imagUnit = settings.imagUnit == .j ? .i : .j
    }

    func copyText(_ text: String, label: String) {
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast("Copied \(label)")
    }

    func copySheetAsMarkdown() {
        guard let sheet = activeSheet else { return }
        let md = sheet.exportMarkdown()
        copyText(md, label: "Markdown")
    }

    func copySheetAsLatex() {
        guard let sheet = activeSheet else { return }
        let tex = sheet.exportLatex()
        copyText(tex, label: "LaTeX")
    }

    func copyPlotAsPNG(colorScheme: ColorScheme) {
        guard let payload = activePlotPayload else {
            showToast("No active plot to copy")
            return
        }
        guard let pngData = PlotCanvasView.renderPNG(
            payload: payload,
            size: CGSize(width: 1200, height: 720),
            colorScheme: colorScheme
        ) else {
            showToast("Could not render plot PNG")
            return
        }

        let pb = NSPasteboard.general
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setData(pngData, forType: .png)
        if let image = NSImage(data: pngData), let tiff = image.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
        pb.writeObjects([item])
        showToast("Copied Plot PNG")
    }

    func showToast(_ message: String, seconds: Double = 1.6) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    // MARK: - Helpers

    func isCommentInput(_ trimmed: String) -> Bool {
        trimmed.hasPrefix("#") || (trimmed.hasPrefix("//") && !settings.allowDoubleSlashParallel)
    }

    private func syncEngineConfig() async {
        await engine.updateConfiguration(
            timeoutSeconds: settings.evalTimeoutSeconds,
            idleSleepMinutes: settings.idleSleepMinutes
        )
        if analysisEngine !== engine {
            await analysisEngine.updateConfiguration(
                timeoutSeconds: settings.evalTimeoutSeconds,
                idleSleepMinutes: settings.idleSleepMinutes
            )
        }
    }
}
