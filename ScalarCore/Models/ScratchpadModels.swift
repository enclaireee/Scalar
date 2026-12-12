import Foundation
import Observation

public struct ScratchpadLine: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var input: String
    public var lastExact: String?
    public var lastLatex: String?
    public var lastNumeric: String?
    public var lastRawValue: String?
    public var lastPolar: String?
    public var lastDB: String?
    public var lastBases: BaseRepresentations?
    public var lastKind: ResultKind?
    public var lastPlotHint: PlotHint?
    public var lastError: String?

    public init(
        id: UUID = UUID(),
        input: String = "",
        lastExact: String? = nil,
        lastLatex: String? = nil,
        lastNumeric: String? = nil,
        lastRawValue: String? = nil,
        lastPolar: String? = nil,
        lastDB: String? = nil,
        lastBases: BaseRepresentations? = nil,
        lastKind: ResultKind? = nil,
        lastPlotHint: PlotHint? = nil,
        lastError: String? = nil
    ) {
        self.id = id
        self.input = input
        self.lastExact = lastExact
        self.lastLatex = lastLatex
        self.lastNumeric = lastNumeric
        self.lastRawValue = lastRawValue
        self.lastPolar = lastPolar
        self.lastDB = lastDB
        self.lastBases = lastBases
        self.lastKind = lastKind
        self.lastPlotHint = lastPlotHint
        self.lastError = lastError
    }
}

public struct ScratchpadLineEvalOutput: Sendable, Equatable {
    public var exact: String?
    public var latex: String?
    public var numeric: String?
    public var rawValue: String?
    public var polar: String?
    public var db: String?
    public var bases: BaseRepresentations?
    public var kind: ResultKind?
    public var plotHint: PlotHint?
    public var error: String?

    public init(
        exact: String? = nil,
        latex: String? = nil,
        numeric: String? = nil,
        rawValue: String? = nil,
        polar: String? = nil,
        db: String? = nil,
        bases: BaseRepresentations? = nil,
        kind: ResultKind? = nil,
        plotHint: PlotHint? = nil,
        error: String? = nil
    ) {
        self.exact = exact
        self.latex = latex
        self.numeric = numeric
        self.rawValue = rawValue
        self.polar = polar
        self.db = db
        self.bases = bases
        self.kind = kind
        self.plotHint = plotHint
        self.error = error
    }
}

public struct ScratchpadSheet: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var title: String
    public var lines: [ScratchpadLine]
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String = "Untitled",
        lines: [ScratchpadLine] = [ScratchpadLine()],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.lines = lines.isEmpty ? [ScratchpadLine()] : lines
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var rawText: String {
        lines.map(\.input).joined(separator: "\n")
    }

    public func exportMarkdown() -> String {
        var out: [String] = ["# \(title)", ""]
        for line in lines {
            let trimmed = line.input.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            if trimmed.hasPrefix("#") {
                let headingBody = trimmed.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                if !headingBody.isEmpty {
                    if out.last != "" { out.append("") }
                    out.append("## \(headingBody)")
                    out.append("")
                }
                continue
            }

            if trimmed.hasPrefix("//") {
                let commentBody = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !commentBody.isEmpty {
                    out.append("*\(commentBody)*")
                }
                continue
            }

            if let err = line.lastError, !err.isEmpty {
                out.append("- `\(trimmed)` — *Error: \(err)*")
                continue
            }

            let exact = line.lastExact?.trimmingCharacters(in: .whitespacesAndNewlines)
            let numeric = line.lastNumeric?.trimmingCharacters(in: .whitespacesAndNewlines)

            var entry = "- `\(trimmed)`"
            if let exact, !exact.isEmpty {
                if exact != trimmed {
                    entry += " = `\(exact)`"
                }
                if let numeric, !numeric.isEmpty, numeric != exact {
                    entry += " ≈ `\(numeric)`"
                }
            } else if let numeric, !numeric.isEmpty {
                entry += " ≈ `\(numeric)`"
            }

            var extras: [String] = []
            if let polar = line.lastPolar, !polar.isEmpty {
                extras.append(polar)
            }
            if let db = line.lastDB, !db.isEmpty {
                extras.append(db)
            }
            if let bases = line.lastBases {
                extras.append(bases.hex)
            }
            if !extras.isEmpty {
                entry += " (\(extras.joined(separator: ", ")))"
            }

            out.append(entry)
        }
        return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    public func exportLatex() -> String {
        var out: [String] = ["\\section*{\(Self.escapeLatexText(title))}", ""]
        let parserOpts = ParserOptions(scratchpadMode: true)

        for line in lines {
            let trimmed = line.input.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            if trimmed.hasPrefix("#") {
                let headingBody = trimmed.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                if !headingBody.isEmpty {
                    out.append("\\subsection*{\(Self.escapeLatexText(headingBody))}")
                }
                continue
            }

            if trimmed.hasPrefix("//") {
                let commentBody = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !commentBody.isEmpty {
                    out.append("% \(commentBody)")
                }
                continue
            }

            if let err = line.lastError, !err.isEmpty {
                out.append("% \(trimmed) -> Error: \(err)")
                continue
            }

            let parts = ScratchpadLineParts.split(trimmed)
            let exprText = parts.expression
            if exprText.isEmpty { continue }

            let parsed = MathParser.parse(exprText, options: parserOpts)
            let lhsLatex = parsed.interpretedLatex.isEmpty
                ? "\\texttt{\(Self.escapeLatexText(exprText))}"
                : parsed.interpretedLatex
            let noteSuffix: String
            if let note = parts.note, !note.isEmpty {
                noteSuffix = " \\quad \\text{\(Self.escapeLatexText(note))}"
            } else {
                noteSuffix = ""
            }

            if let resLatex = line.lastLatex?.trimmingCharacters(in: .whitespacesAndNewlines), !resLatex.isEmpty {
                if resLatex == lhsLatex || parsed.functionAssignment?.params != nil {
                    out.append("\\[ \(resLatex)\(noteSuffix) \\]")
                } else if let numeric = line.lastNumeric?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !numeric.isEmpty,
                          let exact = line.lastExact?.trimmingCharacters(in: .whitespacesAndNewlines),
                          numeric != exact {
                    out.append("\\[ \(lhsLatex) = \(resLatex) \\approx \\text{\(Self.escapeLatexText(numeric))}\(noteSuffix) \\]")
                } else {
                    out.append("\\[ \(lhsLatex) = \(resLatex)\(noteSuffix) \\]")
                }
            } else {
                out.append("\\[ \(lhsLatex)\(noteSuffix) \\]")
            }
        }
        return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    private static func escapeLatexText(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\", with: "\\textbackslash{}")
            .replacingOccurrences(of: "{", with: "\\{")
            .replacingOccurrences(of: "}", with: "\\}")
            .replacingOccurrences(of: "_", with: "\\_")
            .replacingOccurrences(of: "^", with: "\\textasciicircum{}")
            .replacingOccurrences(of: "~", with: "\\textasciitilde{}")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "&", with: "\\&")
            .replacingOccurrences(of: "#", with: "\\#")
            .replacingOccurrences(of: "$", with: "\\$")
    }
}

@Observable
@MainActor
public final class ScratchpadStore {
    public static let shared = ScratchpadStore()

    public var sheets: [ScratchpadSheet] = []
    public var activeSheetID: UUID?

    private let storageURL: URL
    private var saveTask: Task<Void, Never>?

    public init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let dir = appSupport.appendingPathComponent("Scalar", isDirectory: true)
            self.storageURL = dir.appendingPathComponent("scratchpads.json")
        }
        load()
        if sheets.isEmpty {
            let initial = ScratchpadSheet(
                title: "RC Filter",
                lines: [
                    ScratchpadLine(input: "# Low-pass RC filter example"),
                    ScratchpadLine(input: "R = 4.7k"),
                    ScratchpadLine(input: "C = 100n"),
                    ScratchpadLine(input: "1 / (2*pi*R*C)")
                ]
            )
            sheets = [initial]
            activeSheetID = initial.id
            save()
        } else if activeSheetID == nil {
            activeSheetID = sheets.first?.id
        }
    }

    public var activeSheet: ScratchpadSheet? {
        guard let activeSheetID else { return sheets.first }
        return sheets.first(where: { $0.id == activeSheetID }) ?? sheets.first
    }

    @discardableResult
    public func addSheet(title: String? = nil) -> ScratchpadSheet {
        let sheetTitle = title ?? "Sheet \(sheets.count + 1)"
        let sheet = ScratchpadSheet(title: sheetTitle)
        sheets.append(sheet)
        activeSheetID = sheet.id
        save()
        return sheet
    }

    public func deleteSheet(id: UUID) {
        sheets.removeAll { $0.id == id }
        if sheets.isEmpty {
            let fresh = ScratchpadSheet(title: "Sheet 1")
            sheets.append(fresh)
            activeSheetID = fresh.id
        } else if activeSheetID == id {
            activeSheetID = sheets.first?.id
        }
        save()
    }

    /// Puts a closed sheet back at `index`, for undo. Closing the only sheet leaves a fresh
    /// placeholder sheet behind; pass its ID and it is removed again if it's still untouched.
    public func restoreSheet(_ sheet: ScratchpadSheet, at index: Int, replacingPlaceholder placeholderID: UUID? = nil) {
        guard !sheets.contains(where: { $0.id == sheet.id }) else {
            activeSheetID = sheet.id
            return
        }
        if let placeholderID,
           let placeholderIdx = sheets.firstIndex(where: { $0.id == placeholderID }),
           sheets[placeholderIdx].lines.allSatisfy({ $0.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            sheets.remove(at: placeholderIdx)
        }
        sheets.insert(sheet, at: min(max(index, 0), sheets.count))
        activeSheetID = sheet.id
        save()
    }

    public func renameSheet(id: UUID, title: String) {
        guard let idx = sheets.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        sheets[idx].title = trimmed
        sheets[idx].updatedAt = Date()
        save()
    }

    public func updateLines(sheetID: UUID, lines: [ScratchpadLine]) {
        guard let idx = sheets.firstIndex(where: { $0.id == sheetID }) else { return }
        sheets[idx].lines = lines.isEmpty ? [ScratchpadLine()] : lines
        sheets[idx].updatedAt = Date()
        scheduleSave()
    }

    public func updateLineInput(sheetID: UUID, lineID: UUID, input: String) {
        guard let sheetIdx = sheets.firstIndex(where: { $0.id == sheetID }),
              let lineIdx = sheets[sheetIdx].lines.firstIndex(where: { $0.id == lineID })
        else { return }
        sheets[sheetIdx].lines[lineIdx].input = input
        sheets[sheetIdx].updatedAt = Date()
        scheduleSave()
    }

    /// Updates ONLY evaluation output fields for matching line IDs, never overwriting `line.input`
    /// so concurrent user typing is never clobbered.
    public func applyEvalResults(sheetID: UUID, outputs: [UUID: ScratchpadLineEvalOutput]) {
        guard let sheetIdx = sheets.firstIndex(where: { $0.id == sheetID }) else { return }
        var changed = false
        for i in sheets[sheetIdx].lines.indices {
            let id = sheets[sheetIdx].lines[i].id
            guard let out = outputs[id] else { continue }
            sheets[sheetIdx].lines[i].lastExact = out.exact
            sheets[sheetIdx].lines[i].lastLatex = out.latex
            sheets[sheetIdx].lines[i].lastNumeric = out.numeric
            sheets[sheetIdx].lines[i].lastRawValue = out.rawValue
            sheets[sheetIdx].lines[i].lastPolar = out.polar
            sheets[sheetIdx].lines[i].lastDB = out.db
            sheets[sheetIdx].lines[i].lastBases = out.bases
            sheets[sheetIdx].lines[i].lastKind = out.kind
            sheets[sheetIdx].lines[i].lastPlotHint = out.plotHint
            sheets[sheetIdx].lines[i].lastError = out.error
            changed = true
        }
        if changed {
            scheduleSave()
        }
    }

    /// Deletes a line from the sheet, keeping at least one line (clearing it if it was the last).
    /// Returns the ID of the neighboring line that should receive focus next.
    @discardableResult
    public func deleteLine(sheetID: UUID, lineID: UUID) -> UUID? {
        guard let sheetIdx = sheets.firstIndex(where: { $0.id == sheetID }),
              let lineIdx = sheets[sheetIdx].lines.firstIndex(where: { $0.id == lineID })
        else { return nil }

        if sheets[sheetIdx].lines.count <= 1 {
            sheets[sheetIdx].lines[0].input = ""
            sheets[sheetIdx].lines[0].lastExact = nil
            sheets[sheetIdx].lines[0].lastLatex = nil
            sheets[sheetIdx].lines[0].lastNumeric = nil
            sheets[sheetIdx].lines[0].lastRawValue = nil
            sheets[sheetIdx].lines[0].lastPolar = nil
            sheets[sheetIdx].lines[0].lastDB = nil
            sheets[sheetIdx].lines[0].lastBases = nil
            sheets[sheetIdx].lines[0].lastKind = nil
            sheets[sheetIdx].lines[0].lastPlotHint = nil
            sheets[sheetIdx].lines[0].lastError = nil
            sheets[sheetIdx].updatedAt = Date()
            scheduleSave()
            return sheets[sheetIdx].lines[0].id
        }

        sheets[sheetIdx].lines.remove(at: lineIdx)
        sheets[sheetIdx].updatedAt = Date()
        scheduleSave()
        let focusIdx = max(0, lineIdx - 1)
        return sheets[sheetIdx].lines[focusIdx].id
    }

    /// Puts a deleted line back at `index`, for undo. When the deleted line was the sheet's last
    /// one, `deleteLine` cleared it in place instead of removing it; the snapshot then replaces it.
    @discardableResult
    public func restoreLine(_ line: ScratchpadLine, at index: Int, sheetID: UUID) -> Bool {
        guard let sheetIdx = sheets.firstIndex(where: { $0.id == sheetID }) else { return false }
        if let existingIdx = sheets[sheetIdx].lines.firstIndex(where: { $0.id == line.id }) {
            sheets[sheetIdx].lines[existingIdx] = line
        } else {
            let target = min(max(index, 0), sheets[sheetIdx].lines.count)
            sheets[sheetIdx].lines.insert(line, at: target)
        }
        sheets[sheetIdx].updatedAt = Date()
        scheduleSave()
        return true
    }

    public func moveLine(sheetID: UUID, fromIndex: Int, toIndex: Int) {
        guard let sheetIdx = sheets.firstIndex(where: { $0.id == sheetID }) else { return }
        let count = sheets[sheetIdx].lines.count
        guard fromIndex >= 0, fromIndex < count,
              toIndex >= 0, toIndex < count,
              fromIndex != toIndex
        else { return }

        let line = sheets[sheetIdx].lines.remove(at: fromIndex)
        sheets[sheetIdx].lines.insert(line, at: toIndex)
        sheets[sheetIdx].updatedAt = Date()
        scheduleSave()
    }

    @discardableResult
    public func duplicateLine(sheetID: UUID, lineID: UUID) -> ScratchpadLine? {
        guard let sheetIdx = sheets.firstIndex(where: { $0.id == sheetID }),
              let lineIdx = sheets[sheetIdx].lines.firstIndex(where: { $0.id == lineID })
        else { return nil }

        let src = sheets[sheetIdx].lines[lineIdx]
        let copy = ScratchpadLine(
            id: UUID(),
            input: src.input,
            lastExact: src.lastExact,
            lastLatex: src.lastLatex,
            lastNumeric: src.lastNumeric,
            lastRawValue: src.lastRawValue,
            lastPolar: src.lastPolar,
            lastDB: src.lastDB,
            lastBases: src.lastBases,
            lastKind: src.lastKind,
            lastPlotHint: src.lastPlotHint,
            lastError: src.lastError
        )
        sheets[sheetIdx].lines.insert(copy, at: lineIdx + 1)
        sheets[sheetIdx].updatedAt = Date()
        scheduleSave()
        return copy
    }

    public func updateRawText(sheetID: UUID, text: String) {
        guard let idx = sheets.firstIndex(where: { $0.id == sheetID }) else { return }
        let rawLines = text.components(separatedBy: .newlines)
        let existing = sheets[idx].lines
        var updated: [ScratchpadLine] = []
        updated.reserveCapacity(max(1, rawLines.count))
        for (i, lineText) in rawLines.enumerated() {
            if i < existing.count, existing[i].input == lineText {
                updated.append(existing[i])
            } else if i < existing.count {
                var line = existing[i]
                line.input = lineText
                line.lastExact = nil
                line.lastLatex = nil
                line.lastNumeric = nil
                line.lastError = nil
                updated.append(line)
            } else {
                updated.append(ScratchpadLine(input: lineText))
            }
        }
        sheets[idx].lines = updated.isEmpty ? [ScratchpadLine()] : updated
        sheets[idx].updatedAt = Date()
        save()
    }

    public func scheduleSave(delayMilliseconds: Int = 350) {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    /// Flushes any pending debounced save immediately (safe to call on app termination).
    public func flush() {
        if saveTask != nil {
            save()
        }
    }

    public func save() {
        saveTask?.cancel()
        saveTask = nil
        do {
            let dir = storageURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(sheets)
            try data.write(to: storageURL, options: .atomic)
        } catch {
            // Silently ignore persistence errors in sandboxed/read-only environments
        }
    }

    public func load() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else { return }
        do {
            let data = try Data(contentsOf: storageURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let decoded = try decoder.decode([ScratchpadSheet].self, from: data)
            self.sheets = decoded
            if let first = decoded.first {
                self.activeSheetID = first.id
            }
        } catch {
            // Preserve unreadable file as a backup instead of silently destroying user data
            let stamp = Int(Date().timeIntervalSince1970)
            let backupURL = storageURL.deletingPathExtension()
                .appendingPathExtension("corrupt-\(stamp).json")
            try? FileManager.default.copyItem(at: storageURL, to: backupURL)
            self.sheets = []
        }
    }
}
