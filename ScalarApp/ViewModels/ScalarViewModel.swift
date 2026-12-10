import AppKit
import Foundation
import Observation
import ScalarCore

/// Display model for Quick Mode evaluation results.
struct EvalDisplayState: Equatable {
    var exact: String = ""
    var latex: String = ""
    var formattedNumeric: String? = nil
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

/// Main `@Observable` state coordinator for Scalar's Quick Mode, Comprehensive Workbench,
/// Result Inspector, 120fps Plotter, History, and Settings.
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
    private let engine: EngineClient

    // Panel & Navigation State
    var isComprehensiveMode: Bool = false
    var focusTrigger: Int = 0
    var engineStatusText: String = "Idle (auto-starts on eval)"
    var toastMessage: String? = nil

    // Quick Mode State
    var quickInput: String = ""
    var parsedQuery: ParsedQuery? = nil
    var quickResult = EvalDisplayState()
    var quickActions: [QuickAction] = []
    var showInlineMiniPlot: Bool = false
    var inlinePlotPayload: PlotPayload? = nil
    var isLoadingPlot: Bool = false

    // Comprehensive Mode State
    var selectedScratchpadLineID: UUID? = nil
    var showInspector: Bool = false
    var showHistoryDrawer: Bool = false
    var showPlotPane: Bool = false
    var inspectorItems: [InspectorDisplayItem] = []
    var isLoadingInspector: Bool = false
    var selectedPlotTab: PlotTab = .cartesian
    var activePlotExpr: String = ""
    var activePlotVars: [String: String] = [:]
    var activePlotPayload: PlotPayload? = nil

    // Debounce / Async Tasks
    private var quickEvalTask: Task<Void, Never>?
    private var sheetEvalTask: Task<Void, Never>?
    private var inspectorTask: Task<Void, Never>?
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
    }

    // MARK: - Quick Mode Live Evaluation

    func onQuickInputChanged() {
        quickEvalTask?.cancel()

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
                self.applyQuickEvalResult(res, numberFormat: numberFormat, precision: precision, imagUnit: imagUnit)
            } catch EngineError.cancelled {
                // Superseded by newer keystroke
            } catch {
                guard !Task.isCancelled else { return }
                self.quickResult.isLoading = false
                self.quickResult.errorMessage = error.localizedDescription
            }
        }
    }

    private func applyQuickEvalResult(
        _ res: EvalResult,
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
            return
        }

        display.exact = res.exact ?? ""
        display.latex = res.latex ?? display.exact
        display.rawDecimal = res.numeric
        display.bases = res.bases

        // Format numeric output according to user's Engineering / Scientific / Standard preference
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
        } else if let numStr = res.numeric, !numStr.isEmpty {
            display.formattedNumeric = numStr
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

        if showInlineMiniPlot {
            if display.plotHint == "2d" || display.plotHint == "bode" {
                fetchInlineMiniPlot(hint: display.plotHint)
            } else {
                showInlineMiniPlot = false
                inlinePlotPayload = nil
            }
        }
    }

    func commitQuickEvaluation() {
        let trimmed = quickInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !quickResult.exact.isEmpty else { return }
        historyStore.record(
            input: trimmed,
            canonicalExpr: parsedQuery?.canonicalExpr ?? trimmed,
            exact: quickResult.exact,
            latex: quickResult.latex,
            numeric: quickResult.formattedNumeric ?? quickResult.rawDecimal
        )
        showToast("Saved to History")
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
            isComprehensiveMode = true
            showPlotPane = true
            selectedPlotTab = .poleZero
            activePlotExpr = parsedQuery?.canonicalExpr ?? quickInput
            activePlotVars = [:]
            refreshActivePlot()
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

        plotTask = Task { [weak self] in
            guard let self else { return }
            do {
                if hint == "bode" {
                    let res = try await self.engine.bode(expr: expr, variable: "s", vars: [:])
                    guard !Task.isCancelled else { return }
                    self.isLoadingPlot = false
                    if res.ok, let freqs = res.freqs, let mag = res.magDb, let phase = res.phaseDeg {
                        self.inlinePlotPayload = .bode(BodePlotData(
                            freqs: freqs,
                            magDb: mag,
                            phaseDeg: phase,
                            cutoffHz: res.cutoffHz,
                            gainMarginDb: res.gainMarginDb,
                            phaseMarginDeg: res.phaseMarginDeg
                        ))
                    }
                } else {
                    let variable = self.parsedQuery?.detectedVariables.first ?? "x"
                    let res = try await self.engine.plot2d(expr: expr, variable: variable, vars: [:], angleMode: angleMode)
                    guard !Task.isCancelled else { return }
                    self.isLoadingPlot = false
                    if res.ok, let pts = res.points {
                        self.inlinePlotPayload = .cartesian(Plot2DData(
                            points: pts.compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil },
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

    // MARK: - Comprehensive Mode Scratchpad Evaluation

    func updateScratchpadLine(id: UUID, text: String) {
        guard var sheet = scratchpadStore.activeSheet,
              let idx = sheet.lines.firstIndex(where: { $0.id == id })
        else { return }
        sheet.lines[idx].input = text
        scratchpadStore.updateLines(sheetID: sheet.id, lines: sheet.lines)
        scheduleSheetEvaluation()
    }

    func appendScratchpadLine() {
        guard var sheet = scratchpadStore.activeSheet else { return }
        let newLine = ScratchpadLine()
        sheet.lines.append(newLine)
        scratchpadStore.updateLines(sheetID: sheet.id, lines: sheet.lines)
    }

    func insertScratchpadLineAfter(id: UUID) {
        guard var sheet = scratchpadStore.activeSheet,
              let idx = sheet.lines.firstIndex(where: { $0.id == id })
        else { return }
        let newLine = ScratchpadLine()
        sheet.lines.insert(newLine, at: idx + 1)
        scratchpadStore.updateLines(sheetID: sheet.id, lines: sheet.lines)
    }

    func insertHistoryIntoScratchpad(_ entry: HistoryEntry) {
        guard var sheet = scratchpadStore.activeSheet else { return }
        let newLine = ScratchpadLine(
            input: entry.input,
            lastExact: entry.exact,
            lastLatex: entry.latex,
            lastNumeric: entry.numeric
        )
        sheet.lines.append(newLine)
        scratchpadStore.updateLines(sheetID: sheet.id, lines: sheet.lines)
        evaluateActiveSheet()
    }

    private func scheduleSheetEvaluation() {
        sheetEvalTask?.cancel()
        sheetEvalTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled, let self else { return }
            await self.runActiveSheetEvaluation()
        }
    }

    func evaluateActiveSheet() {
        sheetEvalTask?.cancel()
        sheetEvalTask = Task { [weak self] in
            await self?.runActiveSheetEvaluation()
        }
    }

    private func runActiveSheetEvaluation() async {
        guard let sheet = scratchpadStore.activeSheet else { return }
        let sheetID = sheet.id
        var updatedLines = sheet.lines
        var varsEnv: [String: String] = [:]
        var knownVars: Set<String> = []

        let angleMode = settings.angleMode
        let imagUnit = settings.imagUnit
        let precision = settings.decimalPrecision
        let autoNumeric = settings.autoNumericFallback
        let numberFormat = settings.numberFormat

        await syncEngineConfig()

        for i in updatedLines.indices {
            guard !Task.isCancelled else { return }
            let raw = updatedLines[i].input.trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.isEmpty || raw.hasPrefix("#") {
                updatedLines[i].lastExact = nil
                updatedLines[i].lastLatex = nil
                updatedLines[i].lastNumeric = nil
                updatedLines[i].lastError = nil
                continue
            }

            let opts = settings.parserOptions(scratchpadMode: true, knownVariables: knownVars)
            let parsed = MathParser.parse(raw, options: opts)

            if let fn = parsed.functionAssignment, let params = fn.params, !params.isEmpty {
                // Record function definition for downstream lines
                varsEnv[fn.name] = fn.rhs
                knownVars.insert(fn.name)
                updatedLines[i].lastExact = "\(fn.name)(\(params.joined(separator: ","))) = \(fn.rhs)"
                updatedLines[i].lastLatex = parsed.interpretedLatex
                updatedLines[i].lastNumeric = nil
                updatedLines[i].lastError = nil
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

            guard !evalExpr.isEmpty else { continue }

            do {
                let res = try await engine.eval(
                    expr: evalExpr,
                    vars: varsEnv,
                    angleMode: angleMode,
                    imagUnit: imagUnit,
                    precision: max(precision, 8),
                    autoNumericFallback: autoNumeric,
                    cancelInFlight: false
                )
                guard !Task.isCancelled else { return }
                engineStatusText = "Running"

                if res.ok {
                    updatedLines[i].lastExact = res.exact
                    updatedLines[i].lastLatex = res.latex ?? res.exact
                    updatedLines[i].lastError = nil

                    if let isComplex = res.isComplex, isComplex, let re = res.numericValue, let im = res.imagValue {
                        updatedLines[i].lastNumeric = ScalarNumberFormatter.formatComplex(
                            real: re,
                            imag: im,
                            imagUnit: imagUnit,
                            style: numberFormat,
                            precision: precision
                        )
                    } else if let val = res.numericValue, val.isFinite {
                        updatedLines[i].lastNumeric = ScalarNumberFormatter.format(
                            val,
                            style: numberFormat,
                            precision: precision
                        )
                    } else {
                        updatedLines[i].lastNumeric = res.numeric
                    }

                    if let name = assignName {
                        let storedVal = res.numeric ?? res.exact ?? evalExpr
                        varsEnv[name] = storedVal
                        knownVars.insert(name)
                    }
                } else {
                    updatedLines[i].lastError = res.error ?? "Error"
                    updatedLines[i].lastExact = nil
                    updatedLines[i].lastLatex = nil
                    updatedLines[i].lastNumeric = nil
                }
            } catch {
                guard !Task.isCancelled else { return }
                updatedLines[i].lastError = error.localizedDescription
            }
        }

        if !Task.isCancelled {
            scratchpadStore.updateLines(sheetID: sheetID, lines: updatedLines)
        }
    }

    // MARK: - Wolfram-Style Inspector & Workbench Plotter

    func selectLineForInspection(_ line: ScratchpadLine) {
        selectedScratchpadLineID = line.id
        let env = collectVarsBefore(lineID: line.id)
        let opts = settings.parserOptions(scratchpadMode: true, knownVariables: Set(env.keys))
        let parsed = MathParser.parse(line.input, options: opts)
        let expr = parsed.isAssignment?.rhs ?? parsed.canonicalExpr
        guard !expr.isEmpty else { return }

        loadInspector(for: expr, vars: env)

        // Update active plot expression and auto-select Bode for s-domain expressions
        activePlotExpr = expr
        activePlotVars = env
        if parsed.detectedVariables.contains("s") {
            selectedPlotTab = .bode
        } else {
            selectedPlotTab = .cartesian
        }
        if showPlotPane {
            refreshActivePlot()
        }
    }

    private func collectVarsBefore(lineID: UUID) -> [String: String] {
        guard let sheet = scratchpadStore.activeSheet else { return [:] }
        var env: [String: String] = [:]
        for line in sheet.lines {
            if line.id == lineID { break }
            let opts = settings.parserOptions(scratchpadMode: true, knownVariables: Set(env.keys))
            let parsed = MathParser.parse(line.input, options: opts)
            if let assign = parsed.isAssignment {
                env[assign.name] = line.lastNumeric ?? line.lastExact ?? assign.rhs
            }
        }
        return env
    }

    func loadInspector(for expr: String, vars: [String: String]) {
        inspectorTask?.cancel()
        isLoadingInspector = true
        let angleMode = settings.angleMode
        let imagUnit = settings.imagUnit

        inspectorTask = Task { [weak self] in
            guard let self else { return }
            do {
                let res = try await self.engine.inspect(
                    expr: expr,
                    vars: vars,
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

    func refreshActivePlot() {
        let expr = activePlotExpr.isEmpty ? (parsedQuery?.canonicalExpr ?? "") : activePlotExpr
        guard !expr.isEmpty else { return }
        plotTask?.cancel()
        isLoadingPlot = true
        let tab = selectedPlotTab
        let vars = activePlotVars
        let angleMode = settings.angleMode

        plotTask = Task { [weak self] in
            guard let self else { return }
            do {
                switch tab {
                case .cartesian:
                    let res = try await self.engine.plot2d(expr: expr, variable: "x", vars: vars, angleMode: angleMode)
                    guard !Task.isCancelled else { return }
                    self.isLoadingPlot = false
                    if res.ok, let pts = res.points {
                        self.activePlotPayload = .cartesian(Plot2DData(
                            points: pts.compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil },
                            roots: (res.roots ?? []).compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil },
                            extrema: (res.extrema ?? []).compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil },
                            label: expr
                        ))
                    }
                case .bode:
                    let res = try await self.engine.bode(expr: expr, variable: "s", vars: vars)
                    guard !Task.isCancelled else { return }
                    self.isLoadingPlot = false
                    if res.ok, let freqs = res.freqs, let mag = res.magDb, let phase = res.phaseDeg {
                        self.activePlotPayload = .bode(BodePlotData(
                            freqs: freqs,
                            magDb: mag,
                            phaseDeg: phase,
                            cutoffHz: res.cutoffHz,
                            gainMarginDb: res.gainMarginDb,
                            phaseMarginDeg: res.phaseMarginDeg
                        ))
                    }
                case .poleZero:
                    let res = try await self.engine.poleZero(expr: expr, variable: "s", vars: vars)
                    guard !Task.isCancelled else { return }
                    self.isLoadingPlot = false
                    if res.ok {
                        self.activePlotPayload = .poleZero(PoleZeroData(
                            poles: (res.poles ?? []).compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil },
                            zeros: (res.zeros ?? []).compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil }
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
        if isComprehensiveMode { evaluateActiveSheet() }
    }

    func toggleImagUnit() {
        settings.imagUnit = settings.imagUnit == .j ? .i : .j
        onQuickInputChanged()
        if isComprehensiveMode { evaluateActiveSheet() }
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
    }

    func restartEngine() {
        Task { [weak self] in
            guard let self else { return }
            await self.engine.terminate()
            self.engineStatusText = "Restarted (idle)"
        }
    }

    func shutdownEngine() {
        Task { [engine] in
            await engine.terminate()
        }
    }
}
