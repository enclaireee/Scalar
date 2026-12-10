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
}
