import Foundation
import Observation

public struct ScratchpadLine: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var input: String
    public var lastExact: String?
    public var lastLatex: String?
    public var lastNumeric: String?
    public var lastError: String?

    public init(
        id: UUID = UUID(),
        input: String = "",
        lastExact: String? = nil,
        lastLatex: String? = nil,
        lastNumeric: String? = nil,
        lastError: String? = nil
    ) {
        self.id = id
        self.input = input
        self.lastExact = lastExact
        self.lastLatex = lastLatex
        self.lastNumeric = lastNumeric
        self.lastError = lastError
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
}

@Observable
@MainActor
public final class ScratchpadStore {
    public static let shared = ScratchpadStore()

    public var sheets: [ScratchpadSheet] = []
    public var activeSheetID: UUID?

    private let storageURL: URL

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
        save()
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
                updated.append(line)
            } else {
                updated.append(ScratchpadLine(input: lineText))
            }
        }
        sheets[idx].lines = updated.isEmpty ? [ScratchpadLine()] : updated
        sheets[idx].updatedAt = Date()
        save()
    }

    public func save() {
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
            self.sheets = []
        }
    }
}
