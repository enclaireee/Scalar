import Foundation
import Observation

public struct HistoryEntry: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let input: String
    public let canonicalExpr: String
    public let exact: String
    public let latex: String
    public let numeric: String?
    public let timestamp: Date
    public var isPinned: Bool

    public init(
        id: UUID = UUID(),
        input: String,
        canonicalExpr: String,
        exact: String,
        latex: String,
        numeric: String? = nil,
        timestamp: Date = Date(),
        isPinned: Bool = false
    ) {
        self.id = id
        self.input = input
        self.canonicalExpr = canonicalExpr
        self.exact = exact
        self.latex = latex
        self.numeric = numeric
        self.timestamp = timestamp
        self.isPinned = isPinned
    }
}

@Observable
@MainActor
public final class HistoryStore {
    public static let shared = HistoryStore()

    public var entries: [HistoryEntry] = []
    public var maxEntries: Int = 500

    private let storageURL: URL

    public init(storageURL: URL? = nil, maxEntries: Int = 500) {
        self.maxEntries = maxEntries
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let dir = appSupport.appendingPathComponent("Scalar", isDirectory: true)
            self.storageURL = dir.appendingPathComponent("history.json")
        }
        load()
    }

    @discardableResult
    public func record(
        input: String,
        canonicalExpr: String,
        exact: String,
        latex: String,
        numeric: String? = nil
    ) -> HistoryEntry {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = entries.first, first.input == trimmed, first.exact == exact {
            return first
        }
        let entry = HistoryEntry(
            input: trimmed,
            canonicalExpr: canonicalExpr,
            exact: exact,
            latex: latex,
            numeric: numeric
        )
        entries.insert(entry, at: 0)
        trimToLimit()
        save()
        return entry
    }

    public var sortedEntries: [HistoryEntry] {
        let pinned = entries.filter(\.isPinned)
        let unpinned = entries.filter { !$0.isPinned }
        return pinned + unpinned
    }

    public func search(_ query: String, pinnedFirst: Bool = false) -> [HistoryEntry] {
        let source = pinnedFirst ? sortedEntries : entries
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return source }
        let lower = trimmed.lowercased()
        return source.filter { entry in
            entry.input.lowercased().contains(lower)
                || entry.canonicalExpr.lowercased().contains(lower)
                || entry.exact.lowercased().contains(lower)
                || (entry.numeric?.lowercased().contains(lower) ?? false)
        }
    }

    public func togglePin(id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].isPinned.toggle()
        save()
    }

    /// Deletes an entry and returns it, so it can be put back with `restore(_:)`.
    @discardableResult
    public func delete(id: UUID) -> HistoryEntry? {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = entries.remove(at: idx)
        save()
        return removed
    }

    /// Removes every unpinned entry and returns what was removed, so it can be put back.
    @discardableResult
    public func clearUnpinned() -> [HistoryEntry] {
        let removed = entries.filter { !$0.isPinned }
        entries.removeAll { !$0.isPinned }
        save()
        return removed
    }

    /// Puts removed entries back in their original (newest-first) order, for undo.
    /// Entries that are already present are left as they are.
    public func restore(_ removed: [HistoryEntry]) {
        let existing = Set(entries.map(\.id))
        let missing = removed.filter { !existing.contains($0.id) }
        guard !missing.isEmpty else { return }
        entries = (entries + missing).sorted { $0.timestamp > $1.timestamp }
        trimToLimit()
        save()
    }

    public func clearAll() {
        entries.removeAll()
        save()
    }

    private func trimToLimit() {
        guard entries.count > maxEntries else { return }
        let pinned = entries.filter(\.isPinned)
        let unpinned = entries.filter { !$0.isPinned }
        let allowedUnpinned = max(0, maxEntries - pinned.count)
        let keptUnpinned = Array(unpinned.prefix(allowedUnpinned))
        entries = (pinned + keptUnpinned).sorted { $0.timestamp > $1.timestamp }
    }

    public func save() {
        do {
            let dir = storageURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(entries)
            try data.write(to: storageURL, options: .atomic)
        } catch {
            // Silently ignore persistence errors
        }
    }

    public func load() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else { return }
        do {
            let data = try Data(contentsOf: storageURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            self.entries = try decoder.decode([HistoryEntry].self, from: data)
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            let backupURL = storageURL.deletingPathExtension()
                .appendingPathExtension("corrupt-\(stamp).json")
            try? FileManager.default.copyItem(at: storageURL, to: backupURL)
            self.entries = []
        }
    }
}
