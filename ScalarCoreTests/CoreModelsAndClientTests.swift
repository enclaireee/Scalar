import Foundation
import Testing
@testable import ScalarCore

@Suite("Number Formatting, Settings, Scratchpad, History & EngineClient")
struct CoreModelsAndClientTests {

    // MARK: - Number Formatting

    @Test("Engineering, Scientific, and Standard number formatting")
    func testNumberFormatting() {
        #expect(ScalarNumberFormatter.format(4700, style: .engineering, precision: 4) == "4.7 k")
        #expect(ScalarNumberFormatter.format(4700, style: .engineering, precision: 3, trimTrailingZeros: false) == "4.70 k")
        #expect(ScalarNumberFormatter.format(1e-7, style: .engineering, precision: 4) == "100 n")
        #expect(ScalarNumberFormatter.format(2.2e-11, style: .engineering, precision: 4) == "22 p")
        #expect(ScalarNumberFormatter.format(0.00001, style: .engineering, precision: 4) == "10 µ")
        #expect(ScalarNumberFormatter.format(2.4e9, style: .engineering, precision: 4) == "2.4 G")

        #expect(ScalarNumberFormatter.format(4700, style: .scientific, precision: 3, trimTrailingZeros: false) == "4.70e3")
        #expect(ScalarNumberFormatter.format(3.14159265, style: .standard, precision: 5) == "3.1416")
        #expect(ScalarNumberFormatter.format(0.0, style: .engineering) == "0")
    }

    @Test("Solutions and systems get decimals in the user's number style")
    func testNumericItemsFormatting() throws {
        let json = #"""
        {"id": 7, "ok": true, "exact": "[x = 5/3, y = 2/3]", "latex": "", "numeric": "[x = 1.66667, y = 0.666667]",
         "numericValue": null, "imagValue": 0.0, "isComplex": false, "polar": null, "bases": null,
         "numericItems": [{"name": "x", "re": 1.6666666666666667, "im": 0.0}, {"name": "y", "re": 0.6666666666666666, "im": 0.0}],
         "kind": "expression", "plotHint": "none", "elapsedMs": 0.1, "error": null}
        """#
        let res = try JSONDecoder().decode(EvalResult.self, from: Data(json.utf8))
        let items = try #require(res.numericItems)
        #expect(ScalarNumberFormatter.formatNumericItems(items, style: .standard, precision: 4) == "x = 1.667, y = 0.6667")
        #expect(ScalarNumberFormatter.formatNumericItems(items, style: .standard, precision: 4, relation: "≈") == "x ≈ 1.667, y ≈ 0.6667")

        let roots = [NumericItem(re: 2.3660254037844384), NumericItem(re: 0.6339745962155614)]
        #expect(ScalarNumberFormatter.formatNumericItems(roots, style: .standard, precision: 4) == "2.366, 0.634")

        let complexRoots = [NumericItem(re: -0.5, im: 0.8660254037844386), NumericItem(re: -0.5, im: -0.8660254037844386)]
        #expect(ScalarNumberFormatter.formatNumericItems(complexRoots, imagUnit: .j, style: .standard, precision: 3) == "-0.5 + 0.866j, -0.5 - 0.866j")

        #expect(ScalarNumberFormatter.formatNumericItems([]) == nil)

        // Older engines send no `numericItems` at all.
        let legacy = #"{"id": 8, "ok": true, "exact": "[3, 2]", "kind": "expression"}"#
        #expect(try JSONDecoder().decode(EvalResult.self, from: Data(legacy.utf8)).numericItems == nil)
    }

    @Test("Complex, Polar, dB, and Integer base formatting")
    func testEEFormatting() {
        #expect(ScalarNumberFormatter.formatComplex(real: 3, imag: 4, imagUnit: .j, style: .standard, precision: 4) == "3 + 4j")
        #expect(ScalarNumberFormatter.formatComplex(real: 3, imag: -4, imagUnit: .i, style: .standard, precision: 4) == "3 - 4i")
        #expect(ScalarNumberFormatter.formatPolar(mag: 5, angleDeg: 53.13, style: .standard, precision: 4) == "5 ∠ 53.13°")
        #expect(ScalarNumberFormatter.formatDB(13.98, precision: 4) == "13.98 dB")

        let bases = ScalarNumberFormatter.formatBases(255)
        #expect(bases.dec == "255")
        #expect(bases.hex == "0xFF")
        #expect(bases.bin == "0b11111111")
        #expect(bases.oct == "0o377")
    }

    // MARK: - Settings Persistence

    @Test("ScalarSettings persists to and restores from UserDefaults")
    @MainActor
    func testSettingsPersistence() {
        let suiteName = "com.scalar.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let s1 = ScalarSettings(userDefaults: defaults)
        #expect(s1.angleMode == .rad)
        #expect(s1.imagUnit == .j)
        #expect(s1.decimalPrecision == 6)
        #expect(s1.enableSIPrefixes == true)
        #expect(s1.enableParallelOp == true)
        #expect(s1.allowDoubleSlashParallel == false)
        #expect(s1.evalTimeoutSeconds == 3.0)
        #expect(s1.idleSleepMinutes == 5)
        #expect(s1.glassIntensity == 0.85)
        #expect(s1.mathFontSize == 16.0)

        s1.angleMode = .deg
        s1.imagUnit = .i
        s1.numberFormat = .scientific
        s1.decimalPrecision = 8
        s1.allowDoubleSlashParallel = true
        s1.theme = .dark
        s1.glassIntensity = 0.6

        let s2 = ScalarSettings(userDefaults: defaults)
        #expect(s2.angleMode == .deg)
        #expect(s2.imagUnit == .i)
        #expect(s2.numberFormat == .scientific)
        #expect(s2.decimalPrecision == 8)
        #expect(s2.allowDoubleSlashParallel == true)
        #expect(s2.theme == .dark)
        #expect(s2.glassIntensity == 0.6)
    }

    @Test("Onboarding completion persists and survives Reset Defaults")
    @MainActor
    func testOnboardingCompletionPersistence() {
        let suiteName = "com.scalar.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let fresh = ScalarSettings(userDefaults: defaults)
        #expect(fresh.completedOnboardingVersion == 0)
        #expect(fresh.needsOnboarding == true)

        fresh.markOnboardingCompleted()
        #expect(fresh.completedOnboardingVersion == ScalarSettings.currentOnboardingVersion)
        #expect(fresh.needsOnboarding == false)

        let restored = ScalarSettings(userDefaults: defaults)
        #expect(restored.needsOnboarding == false)

        restored.resetToDefaults()
        #expect(restored.needsOnboarding == false)
        #expect(ScalarSettings(userDefaults: defaults).needsOnboarding == false)

        // A user who finished an older onboarding revision sees the new one again.
        defaults.set(ScalarSettings.currentOnboardingVersion - 1, forKey: "scalar.completedOnboardingVersion")
        #expect(ScalarSettings(userDefaults: defaults).needsOnboarding == true)
    }

    // MARK: - Scratchpad & History Persistence

    @Test("ScratchpadStore and HistoryStore persist JSON cleanly")
    @MainActor
    func testScratchpadAndHistoryPersistence() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("ScalarTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let scratchURL = tmpDir.appendingPathComponent("scratchpads.json")
        let store1 = ScratchpadStore(storageURL: scratchURL)
        let added = store1.addSheet(title: "OpAmp")
        store1.updateRawText(sheetID: added.id, text: "R1 = 10k\nR2 = 20k\n-R2/R1")

        let store2 = ScratchpadStore(storageURL: scratchURL)
        #expect(store2.sheets.contains(where: { $0.title == "OpAmp" && $0.lines.count == 3 }))

        let historyURL = tmpDir.appendingPathComponent("history.json")
        let h1 = HistoryStore(storageURL: historyURL)
        let entry = h1.record(input: "10k || 10k", canonicalExpr: "(10000 || 10000)", exact: "5000", latex: "5000", numeric: "5 k")
        h1.togglePin(id: entry.id)

        let h2 = HistoryStore(storageURL: historyURL)
        #expect(h2.entries.count == 1)
        #expect(h2.entries.first?.isPinned == true)
        #expect(h2.search("10k").count == 1)
        #expect(h2.search("nonexistent").isEmpty)
    }

    // MARK: - EngineClient Protocol & Lifecycle Tests

    @Test("EngineClient communicates over JSON-RPC with mock worker and handles timeout")
    func testEngineClientMockWorker() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("ScalarEngineMock-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let scriptURL = tmpDir.appendingPathComponent("mock-engine")
        let script = """
        #!/usr/bin/env python3
        import sys, json, time
        for line in sys.stdin:
            req = json.loads(line)
            rid = req["id"]
            op = req["op"]
            if req.get("expr") == "SLEEP":
                time.sleep(2.0)
            if op == "eval":
                resp = {"id": rid, "ok": True, "exact": "5000", "latex": "5000", "numeric": "5000", "numericValue": 5000.0, "isComplex": False, "kind": "integer", "plotHint": "none", "elapsedMs": 0.4, "error": None}
            elif op == "inspect":
                resp = {"id": rid, "ok": True, "items": [{"label": "Factored", "exact": "(x-1)*(x+1)", "latex": "(x-1)(x+1)"}], "error": None}
            elif op == "plot2d":
                resp = {"id": rid, "ok": True, "points": [[0.0, 0.0], [1.0, 1.0]], "roots": [[0.0, 0.0]], "extrema": [], "error": None}
            elif op == "bode":
                resp = {"id": rid, "ok": True, "freqs": [10.0, 100.0], "magDb": [0.0, -3.0], "phaseDeg": [0.0, -45.0], "cutoffHz": 100.0, "gainMarginDb": None, "phaseMarginDeg": None, "error": None}
            elif op == "polezero":
                resp = {"id": rid, "ok": True, "poles": [[-100.0, 0.0]], "zeros": [], "error": None}
            else:
                resp = {"id": rid, "ok": False, "error": "unknown op"}
            sys.stdout.write(json.dumps(resp) + "\\n")
            sys.stdout.flush()
        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let client = EngineClient(executableURL: scriptURL, timeoutSeconds: 0.6, idleSleepMinutes: 5)
        defer { Task { await client.terminate() } }

        let evalRes = try await client.eval(expr: "10000 || 10000")
        #expect(evalRes.ok == true)
        #expect(evalRes.exact == "5000")
        #expect(evalRes.kind == .integer)

        let inspectRes = try await client.inspect(expr: "x^2 - 1")
        #expect(inspectRes.ok == true)
        #expect(inspectRes.items?.first?.label == "Factored")

        let plotRes = try await client.plot2d(expr: "x")
        #expect(plotRes.ok == true)
        #expect(plotRes.points?.count == 2)

        let bodeRes = try await client.bode(expr: "1/(s+100)")
        #expect(bodeRes.ok == true)
        #expect(bodeRes.cutoffHz == 100.0)

        let pzRes = try await client.poleZero(expr: "1/(s+100)")
        #expect(pzRes.ok == true)
        #expect(pzRes.poles == [[-100.0, 0.0]])

        // Verify timeout kills hung worker and subsequent request auto-respawns cleanly
        do {
            _ = try await client.eval(expr: "SLEEP")
            Issue.record("Expected timeout error")
        } catch let err as EngineError {
            if case .timeout = err {
                // Expected!
            } else {
                Issue.record("Unexpected error: \(err)")
            }
        }

        // Subsequent request after timeout should transparently respawn and succeed
        let recovered = try await client.eval(expr: "2+2")
        #expect(recovered.ok == true)
        #expect(recovered.exact == "5000")
    }

    @Test("Response ids are read from the line prefix; other shapes fall back to JSON decoding")
    func testLeadingResponseId() {
        #expect(EngineClient.leadingResponseId(Data(#"{"id":42,"ok":true}"#.utf8)) == 42)
        #expect(EngineClient.leadingResponseId(Data(#"{"id":7}"#.utf8)) == 7)
        #expect(EngineClient.leadingResponseId(Data(#"{"id":-3,"ok":false}"#.utf8)) == -3)
        #expect(EngineClient.leadingResponseId(Data(#"{"id": 42, "ok": true}"#.utf8)) == nil)
        #expect(EngineClient.leadingResponseId(Data(#"{"ok":true,"id":42}"#.utf8)) == nil)
        #expect(EngineClient.leadingResponseId(Data(#"{"id":"42"}"#.utf8)) == nil)
        #expect(EngineClient.leadingResponseId(Data(#"{"id":"#.utf8)) == nil)
        #expect(EngineClient.leadingResponseId(Data(#"{"id":12"#.utf8)) == nil)
    }

    @Test("Plot2DResult decodes flat xs/ys and legacy [[x, y]] points")
    func testPlot2DResultDecoding() throws {
        let decoder = JSONDecoder()
        let flat = try decoder.decode(Plot2DResult.self, from: Data(#"""
        {"id":1,"ok":true,"xs":[0,0.5,1],"ys":[1,2,3],"roots":[[0.5,0]],"extrema":[]}
        """#.utf8))
        #expect(flat.xs == [0, 0.5, 1])
        #expect(flat.ys == [1, 2, 3])
        #expect(flat.points == [[0, 1], [0.5, 2], [1, 3]])
        #expect(flat.pointPairs.map { $0.y } == [1, 2, 3])
        #expect(flat.roots == [[0.5, 0]])

        let legacy = try decoder.decode(Plot2DResult.self, from: Data(#"""
        {"id":2,"ok":true,"points":[[0,1],[2,3]],"roots":[],"extrema":[],"error":null}
        """#.utf8))
        #expect(legacy.xs == [0, 2])
        #expect(legacy.ys == [1, 3])

        let failed = try decoder.decode(Plot2DResult.self, from: Data(#"{"id":3,"ok":false,"error":"bad"}"#.utf8))
        #expect(failed.points == nil)
        #expect(failed.pointPairs.isEmpty)
        #expect(failed.error == "bad")
    }

    // MARK: - User-Defined Functions & Transfer Function Inspection (Real Engine)

    @Test("EngineClient supports user-defined functions across eval, inspect, plot2d, bode, and poleZero")
    func testUserDefinedFunctionsEndToEnd() async throws {
        let client = EngineClient(timeoutSeconds: 3.0, idleSleepMinutes: 5)
        defer { Task { await client.terminate() } }

        let sinc = UserFunctionDef(name: "f", params: ["x"], body: "sin(x)/x")
        let funcs = ["f": sinc]

        // 1. eval f(2)
        let evalRes = try await client.eval(expr: "f(2)", funcs: funcs)
        #expect(evalRes.ok == true)
        #expect(evalRes.numericValue != nil)
        #expect(abs((evalRes.numericValue ?? 0) - sin(2.0) / 2.0) < 1e-9)

        // 2. symbolic diff(f(x), x)
        let diffRes = try await client.eval(expr: "diff(f(x), x)", funcs: funcs)
        #expect(diffRes.ok == true)
        #expect(diffRes.exact?.contains("cos(x)") == true)
        #expect(diffRes.exact?.contains("sin(x)") == true)

        // 3. plot2d f(x)
        let plotRes = try await client.plot2d(expr: "f(x)", variable: "x", funcs: funcs, xMin: -5, xMax: 5, samples: 100)
        #expect(plotRes.ok == true)
        #expect((plotRes.points?.count ?? 0) >= 90)

        // 4. Transfer function H(s) = 1/(1+s*R*C) across eval, inspect, bode, poleZero
        let hFunc = UserFunctionDef(name: "H", params: ["s"], body: "1/(1 + s*R*C)")
        let tfVars = ["R": "4700", "C": "1e-7"]
        let tfFuncs = ["H": hFunc]

        let tfEval = try await client.eval(expr: "H(s)", vars: tfVars, funcs: tfFuncs)
        #expect(tfEval.ok == true)
        #expect(tfEval.kind == .transferFunction)
        #expect(tfEval.plotHint == .bode)

        let tfInspect = try await client.inspect(expr: "H(s)", vars: tfVars, funcs: tfFuncs)
        #expect(tfInspect.ok == true)
        let itemsMap = Dictionary(uniqueKeysWithValues: (tfInspect.items ?? []).map { ($0.label, $0.exact) })
        #expect(itemsMap["Stability"] == "BIBO Stable")
        #expect(itemsMap["DC Gain"] == "1")
        #expect(itemsMap["Poles"] != nil)
        #expect(itemsMap["Zeros"] != nil)

        let bodeRes = try await client.bode(expr: "H(s)", variable: "s", vars: tfVars, funcs: tfFuncs, fMin: 1, fMax: 1e6, samples: 300)
        #expect(bodeRes.ok == true)
        let expectedFc = 1.0 / (2.0 * Double.pi * 4700.0 * 1e-7)
        #expect(bodeRes.cutoffHz != nil)
        #expect(abs((bodeRes.cutoffHz ?? 0) - expectedFc) / expectedFc < 0.02)

        let pzRes = try await client.poleZero(expr: "H(s)", variable: "s", vars: tfVars, funcs: tfFuncs)
        #expect(pzRes.ok == true)
        #expect(pzRes.poles?.count == 1)
        let expectedPole = -1.0 / (4700.0 * 1e-7)
        #expect(abs((pzRes.poles?[0][0] ?? 0) - expectedPole) / abs(expectedPole) < 1e-6)

        // 5. Unstable & marginally stable inspection
        let unstable = try await client.inspect(expr: "1/(s - 2)")
        #expect(unstable.items?.first(where: { $0.label == "Stability" })?.exact == "Unstable")

        let marginal = try await client.inspect(expr: "1/(s^2 + 1)")
        #expect(marginal.items?.first(where: { $0.label == "Stability" })?.exact == "Marginally Stable")

        // 6. Infinite recursion guard
        let rec = UserFunctionDef(name: "loop", params: ["x"], body: "loop(x) + 1")
        let recRes = try await client.eval(expr: "loop(1)", funcs: ["loop": rec])
        #expect(recRes.ok == false)
        #expect(recRes.error?.lowercased().contains("depth") == true)
    }

    @Test("End-to-end ln, log, log2, log_2(8), log(8, 2), and symbolic log/exp equation solving")
    func testLogarithmsAndLogEquationsEndToEnd() async throws {
        let client = EngineClient(timeoutSeconds: 3.0, idleSleepMinutes: 5)
        defer { Task { await client.terminate() } }

        // Parse through MathParser -> evaluate in real C++ engine
        let pLog2Sub = MathParser.parse("log_2(8)")
        #expect(pLog2Sub.canonicalExpr == "log2(8)")
        let rLog2Sub = try await client.eval(expr: pLog2Sub.canonicalExpr)
        #expect(rLog2Sub.ok == true)
        #expect(rLog2Sub.exact == "3")

        let rLog100 = try await client.eval(expr: MathParser.parse("log(100)").canonicalExpr)
        #expect(rLog100.ok == true)
        #expect(rLog100.exact == "2")

        let rLog001 = try await client.eval(expr: MathParser.parse("log(0.01)").canonicalExpr)
        #expect(rLog001.ok == true)
        #expect(rLog001.exact == "-2")

        let rLog8Base2 = try await client.eval(expr: MathParser.parse("log(8, 2)").canonicalExpr)
        #expect(rLog8Base2.ok == true)
        #expect(rLog8Base2.exact == "3")

        let rLog3Sub = try await client.eval(expr: MathParser.parse("log_3(27)").canonicalExpr)
        #expect(rLog3Sub.ok == true)
        #expect(rLog3Sub.exact == "3")

        let rLn10 = try await client.eval(expr: MathParser.parse("ln(10)").canonicalExpr)
        #expect(rLn10.ok == true)
        #expect(abs((rLn10.numericValue ?? 0) - log(10.0)) < 1e-9)

        let rLnInvE = try await client.eval(expr: MathParser.parse("ln(1/e)").canonicalExpr)
        #expect(rLnInvE.ok == true)
        #expect(rLnInvE.exact == "-1")

        let rLog2Five = try await client.eval(expr: "log2(5)")
        #expect(rLog2Five.ok == true)
        #expect(rLog2Five.latex == #"\log_{2}\left(5\right)"#)
        #expect(abs((rLog2Five.numericValue ?? 0) - log2(5.0)) < 1e-9)

        // Symbolic log & exp equation solving
        let rSolveLog = try await client.eval(expr: "solve(log(x) = 3, x)")
        #expect(rSolveLog.ok == true)
        #expect(rSolveLog.exact == "[1000]")

        let rSolveLn = try await client.eval(expr: "solve(ln(x) = 2, x)")
        #expect(rSolveLn.ok == true)
        #expect(rSolveLn.exact == "[e^2]")

        let rSolveLnLin = try await client.eval(expr: "solve(ln(2*x - 1) = 0, x)")
        #expect(rSolveLnLin.ok == true)
        #expect(rSolveLnLin.exact == "[1]")

        let rSolveExp = try await client.eval(expr: "solve(exp(x) = 5, x)")
        #expect(rSolveExp.ok == true)
        #expect(rSolveExp.exact == "[ln(5)]")
    }

    @Test("Universal 1-variable transfer functions (x, w, f) work across bode, poleZero, and inspect")
    func testUniversalTransferFunctionVariablesEndToEnd() async throws {
        let client = EngineClient(timeoutSeconds: 3.0, idleSleepMinutes: 5)
        defer { Task { await client.terminate() } }

        // x-variable rational transfer function
        let xExpr = "(x + 5)/(x^2 + 75*x + 7)"
        let xEval = try await client.eval(expr: xExpr)
        #expect(xEval.ok == true)
        #expect(xEval.latex?.contains(#"\frac{\left("#) == false)

        let xBode = try await client.bode(expr: xExpr, variable: "x", fMin: 0.001, fMax: 1e3, samples: 100)
        #expect(xBode.ok == true)
        #expect(xBode.freqs?.count == 100)

        let xPZ = try await client.poleZero(expr: xExpr, variable: "x")
        #expect(xPZ.ok == true)
        #expect(xPZ.poles?.count == 2)
        #expect(xPZ.zeros?.count == 1)
        #expect(abs((xPZ.zeros?[0][0] ?? 0) + 5.0) < 1e-6)

        let xInspect = try await client.inspect(expr: xExpr)
        let xLabels = Set((xInspect.items ?? []).map(\.label))
        #expect(xLabels.contains("Stability"))
        #expect(xLabels.contains("Poles"))
        #expect(xLabels.contains("Zeros"))
        #expect(xLabels.contains("Derivative"))

        // w-variable transfer function: 1/(1 + j*w*0.001)
        let expectedFc = 1.0 / (2.0 * Double.pi * 0.001)
        let wBode = try await client.bode(expr: "1/(1 + j*w*0.001)", variable: "w", fMin: 1, fMax: 1e5, samples: 200)
        #expect(wBode.ok == true)
        #expect(abs((wBode.cutoffHz ?? 0) - expectedFc) / expectedFc < 0.03)

        let wPZ = try await client.poleZero(expr: "1/(1 + j*w*0.001)", variable: "w")
        #expect(wPZ.ok == true)
        #expect(wPZ.poles?.count == 1)
        #expect(abs((wPZ.poles?[0][0] ?? 0) + 1000.0) < 1e-5)

        // f-variable transfer function: 1/(1 + j*2*pi*f*0.001)
        let fBode = try await client.bode(expr: "1/(1 + j*2*pi*f*0.001)", variable: "f", fMin: 1, fMax: 1e5, samples: 200)
        #expect(fBode.ok == true)
        #expect(abs((fBode.cutoffHz ?? 0) - expectedFc) / expectedFc < 0.03)

        let fPZ = try await client.poleZero(expr: "1/(1 + j*2*pi*f*0.001)", variable: "f")
        #expect(fPZ.ok == true)
        #expect(fPZ.poles?.count == 1)
        #expect(abs((fPZ.poles?[0][0] ?? 0) + 1000.0) < 1e-5)
    }

    // MARK: - ScratchpadStore CRUD, Safe Eval Output & Export Tests

    @Test("ScratchpadStore deleteLine, duplicateLine, moveLine, and applyEvalResults preserve concurrent input")
    @MainActor
    func testScratchpadStoreLineCRUDAndEvalOutputs() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("ScalarScratchCRUD-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let scratchURL = tmpDir.appendingPathComponent("scratchpads.json")
        let store = ScratchpadStore(storageURL: scratchURL)
        let sheet = store.addSheet(title: "Workbench Test")
        let l1 = ScratchpadLine(input: "R = 4.7k")
        let l2 = ScratchpadLine(input: "C = 100n")
        let l3 = ScratchpadLine(input: "1/(2*pi*R*C)")
        store.updateLines(sheetID: sheet.id, lines: [l1, l2, l3])

        // Simulate user typing into l3 while async eval completes for l1..l3
        store.updateLineInput(sheetID: sheet.id, lineID: l3.id, input: "1/(2*pi*R*C) * 2")
        store.applyEvalResults(sheetID: sheet.id, outputs: [
            l1.id: ScratchpadLineEvalOutput(
                exact: "4700",
                latex: "4700",
                numeric: "4.7 k",
                rawValue: "4700",
                kind: .integer,
                plotHint: PlotHint.none
            ),
            l3.id: ScratchpadLineEvalOutput(
                exact: "338.6275",
                latex: "338.6275",
                numeric: "338.63",
                rawValue: "338.6275",
                kind: .number,
                plotHint: PlotHint.none
            )
        ])

        let updatedSheet = try #require(store.sheets.first(where: { $0.id == sheet.id }))
        // Input edited concurrently MUST NOT be overwritten!
        #expect(updatedSheet.lines[2].input == "1/(2*pi*R*C) * 2")
        #expect(updatedSheet.lines[0].lastRawValue == "4700")
        #expect(updatedSheet.lines[0].lastNumeric == "4.7 k")
        #expect(updatedSheet.lines[0].lastKind == .integer)

        // Duplicate line
        let dup = try #require(store.duplicateLine(sheetID: sheet.id, lineID: l2.id))
        #expect(dup.id != l2.id)
        #expect(dup.input == "C = 100n")
        #expect(store.sheets.first(where: { $0.id == sheet.id })?.lines.count == 4)

        // Move line: move index 3 (l3) to index 0
        store.moveLine(sheetID: sheet.id, fromIndex: 3, toIndex: 0)
        #expect(store.sheets.first(where: { $0.id == sheet.id })?.lines[0].id == l3.id)

        // Delete line: delete index 1 (l1)
        let focusAfterDelete = store.deleteLine(sheetID: sheet.id, lineID: l1.id)
        #expect(focusAfterDelete == l3.id)
        #expect(store.sheets.first(where: { $0.id == sheet.id })?.lines.count == 3)

        // Delete down to last remaining line -> clears input instead of leaving 0 lines
        let singleSheet = store.addSheet(title: "Single")
        let onlyLineID = singleSheet.lines[0].id
        store.updateLineInput(sheetID: singleSheet.id, lineID: onlyLineID, input: "42")
        let remainingID = store.deleteLine(sheetID: singleSheet.id, lineID: onlyLineID)
        #expect(remainingID == onlyLineID)
        let clearedSheet = try #require(store.sheets.first(where: { $0.id == singleSheet.id }))
        #expect(clearedSheet.lines.count == 1)
        #expect(clearedSheet.lines[0].input.isEmpty)

        // Explicit save() persists all new fields cleanly
        store.save()
        let reloaded = ScratchpadStore(storageURL: scratchURL)
        let reloadedSheet = try #require(reloaded.sheets.first(where: { $0.id == sheet.id }))
        #expect(reloadedSheet.lines.first(where: { $0.id == l3.id })?.lastRawValue == "338.6275")
    }

    @Test("Deleted lines, closed sheets and removed history entries can be restored for undo")
    @MainActor
    func testRestoreForUndo() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("ScalarUndo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        // Lines: a middle line goes back where it was.
        let store = ScratchpadStore(storageURL: tmpDir.appendingPathComponent("scratchpads.json"))
        let sheet = store.addSheet(title: "Undo")
        let l1 = ScratchpadLine(input: "R = 4.7k")
        let l2 = ScratchpadLine(input: "C = 100n")
        let l3 = ScratchpadLine(input: "1/(2*pi*R*C)")
        store.updateLines(sheetID: sheet.id, lines: [l1, l2, l3])
        store.deleteLine(sheetID: sheet.id, lineID: l2.id)
        #expect(store.restoreLine(l2, at: 1, sheetID: sheet.id))
        #expect(store.sheets.first(where: { $0.id == sheet.id })?.lines.map(\.id) == [l1.id, l2.id, l3.id])

        // Lines: the last line is cleared in place, and restoring puts its text back.
        let solo = store.addSheet(title: "Solo")
        let only = ScratchpadLine(input: "10k || 10k")
        store.updateLines(sheetID: solo.id, lines: [only])
        store.deleteLine(sheetID: solo.id, lineID: only.id)
        #expect(store.sheets.first(where: { $0.id == solo.id })?.lines.first?.input == "")
        store.restoreLine(only, at: 0, sheetID: solo.id)
        let soloLines = try #require(store.sheets.first(where: { $0.id == solo.id })?.lines)
        #expect(soloLines.count == 1)
        #expect(soloLines.first?.input == "10k || 10k")

        // Sheets: a closed sheet returns to its tab position and becomes active.
        let closed = try #require(store.sheets.first(where: { $0.id == sheet.id }))
        let closedIdx = try #require(store.sheets.firstIndex(where: { $0.id == sheet.id }))
        store.deleteSheet(id: sheet.id)
        store.restoreSheet(closed, at: closedIdx)
        #expect(store.sheets.firstIndex(where: { $0.id == sheet.id }) == closedIdx)
        #expect(store.activeSheetID == sheet.id)

        // Sheets: closing the only sheet leaves a placeholder, which restoring removes.
        let lone = ScratchpadStore(storageURL: tmpDir.appendingPathComponent("lone.json"))
        let loneSheet = try #require(lone.sheets.first)
        lone.deleteSheet(id: loneSheet.id)
        let placeholderID = try #require(lone.sheets.first?.id)
        lone.restoreSheet(loneSheet, at: 0, replacingPlaceholder: placeholderID)
        #expect(lone.sheets.map(\.id) == [loneSheet.id])

        // History: deleted and cleared entries come back in order, pins intact.
        let history = HistoryStore(storageURL: tmpDir.appendingPathComponent("history.json"))
        let e1 = history.record(input: "1+1", canonicalExpr: "1+1", exact: "2", latex: "2")
        let e2 = history.record(input: "2+2", canonicalExpr: "2+2", exact: "4", latex: "4")
        let e3 = history.record(input: "3+3", canonicalExpr: "3+3", exact: "6", latex: "6")
        history.togglePin(id: e1.id)
        let deleted = try #require(history.delete(id: e2.id))
        history.restore([deleted])
        #expect(history.entries.map(\.id) == [e3.id, e2.id, e1.id])
        let cleared = history.clearUnpinned()
        #expect(history.entries.map(\.id) == [e1.id])
        history.restore(cleared)
        #expect(history.entries.map(\.id) == [e3.id, e2.id, e1.id])
        #expect(history.entries.last?.isPinned == true)
    }

    @Test("ScratchpadLine decodes legacy JSON without optional fields and exports Markdown & LaTeX")
    func testScratchpadBackwardsCompatAndExports() throws {
        // Legacy JSON missing lastRawValue, lastPolar, lastDB, lastBases, lastKind, lastPlotHint
        let legacyJSON = """
        {
            "id": "11111111-1111-1111-1111-111111111111",
            "input": "R = 4.7k",
            "lastExact": "4700",
            "lastLatex": "4700",
            "lastNumeric": "4.7 k"
        }
        """
        let decoded = try JSONDecoder().decode(ScratchpadLine.self, from: Data(legacyJSON.utf8))
        #expect(decoded.input == "R = 4.7k")
        #expect(decoded.lastExact == "4700")
        #expect(decoded.lastRawValue == nil)
        #expect(decoded.lastPolar == nil)
        #expect(decoded.lastBases == nil)
        #expect(decoded.lastKind == nil)
        #expect(decoded.lastPlotHint == nil)

        let sheet = ScratchpadSheet(
            title: "RC Filter",
            lines: [
                ScratchpadLine(input: "# Low-pass Filter"),
                ScratchpadLine(input: "R = 4.7k", lastExact: "4700", lastLatex: "4700", lastNumeric: "4.7 k", lastRawValue: "4700"),
                ScratchpadLine(input: "3 + 4j", lastExact: "3 + 4*j", lastLatex: "3 + 4j", lastNumeric: "3 + 4j", lastPolar: "5 ∠ 53.13°", lastDB: "13.98 dB"),
                ScratchpadLine(input: "1/0", lastError: "Division by zero")
            ]
        )

        let md = sheet.exportMarkdown()
        #expect(md.contains("# RC Filter"))
        #expect(md.contains("## Low-pass Filter"))
        #expect(md.contains("`R = 4.7k` = `4700` ≈ `4.7 k`"))
        #expect(md.contains("5 ∠ 53.13°"))
        #expect(md.contains("Division by zero"))

        let tex = sheet.exportLatex()
        #expect(tex.contains("\\section*{RC Filter}"))
        #expect(tex.contains("\\subsection*{Low-pass Filter}"))
        #expect(tex.contains("4700"))
        #expect(tex.contains("% 1/0 -> Error: Division by zero"))
    }

    @Test("Corrupt JSON backup, LaTeX note export, NaN settings safety, and formatter boundary regressions")
    @MainActor
    func testHardeningModelsAndFormattingRegressions() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScalarCorruptBackup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        // Corrupt scratchpads.json is backed up instead of silently destroyed
        let scratchURL = tmpDir.appendingPathComponent("scratchpads.json")
        try Data("{corrupt json".utf8).write(to: scratchURL)
        let store = ScratchpadStore(storageURL: scratchURL)
        #expect(!store.sheets.isEmpty)
        let dirContents = try FileManager.default.contentsOfDirectory(atPath: tmpDir.path)
        #expect(dirContents.contains(where: { $0.hasPrefix("scratchpads.corrupt-") }))

        // Corrupt history.json is backed up too
        let historyURL = tmpDir.appendingPathComponent("history.json")
        try Data("{bad history".utf8).write(to: historyURL)
        let history = HistoryStore(storageURL: historyURL)
        #expect(history.entries.isEmpty)
        let dirContents2 = try FileManager.default.contentsOfDirectory(atPath: tmpDir.path)
        #expect(dirContents2.contains(where: { $0.hasPrefix("history.corrupt-") }))

        // exportLatex strips inline # notes and escapes ^ / ~
        let noteSheet = ScratchpadSheet(
            title: "Filter ~1^2",
            lines: [
                ScratchpadLine(input: "fc = 1/(2*pi*R*C)  # Hz", lastExact: "338.6", lastLatex: "338.6")
            ]
        )
        let latexOut = noteSheet.exportLatex()
        #expect(latexOut.contains("\\textasciitilde{}"))
        #expect(latexOut.contains("\\textasciicircum{}"))
        #expect(latexOut.contains("\\text{Hz}"))
        #expect(!latexOut.contains("# Hz"))

        // ScalarSettings NaN values clamp cleanly instead of recursing infinitely
        let suiteName = "com.scalar.tests.nan.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = ScalarSettings(userDefaults: defaults)
        settings.evalTimeoutSeconds = .nan
        settings.glassIntensity = .nan
        settings.mathFontSize = .nan
        #expect(settings.evalTimeoutSeconds == 3.0)
        #expect(settings.glassIntensity == 0.72)
        #expect(settings.mathFontSize == 18.0)

        // NumberFormatting femto complex, NaN complex, SI separation, and rounding boundary sig figs
        let femto = ScalarNumberFormatter.formatComplex(real: 1e-13, imag: 2e-13, imagUnit: .j, style: .engineering, precision: 3)
        #expect(femto != "0")
        #expect(femto.contains("100 f"))
        #expect(femto.contains("200 f j"))
        #expect(ScalarNumberFormatter.formatComplex(real: .nan, imag: 0) == "NaN")
        #expect(ScalarNumberFormatter.format(999.999, style: .engineering, precision: 3, trimTrailingZeros: false) == "1.00 k")
        #expect(ScalarNumberFormatter.format(9.9999, style: .scientific, precision: 3, trimTrailingZeros: false) == "1.00e1")
    }
}
