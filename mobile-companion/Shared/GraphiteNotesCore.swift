import Foundation
import CryptoKit

struct GraphiteNote: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var text = ""
    var tags: [String] = []
    var pinned = false
    var archived = false
    var created = Date()
    var modified = Date()
    var displayTitle: String {
        if !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return title }
        return text.split(whereSeparator: \.isNewline).first.map { String($0.prefix(80)) } ?? "Без названия"
    }
    func matches(_ query: String) -> Bool {
        query.isEmpty || ([title, text] + tags).contains { $0.localizedCaseInsensitiveContains(query) }
    }
    func sameContent(_ other: Self) -> Bool {
        title == other.title && text == other.text && tags == other.tags && pinned == other.pinned && archived == other.archived && created == other.created && modified == other.modified
    }
}
struct GraphiteNotesBook: Codable, Equatable {
    static let maxBytes = 512 * 1024
    static let maxNotes = 100
    var schemaVersion = 2
    var notes: [GraphiteNote] = []
    var migratedLegacy = false
    enum Problem: Error { case invalid, limit, conflict }
    func encode() throws -> Data {
        guard schemaVersion == 2, notes.count <= Self.maxNotes,
              Set(notes.map(\.id)).count == notes.count,
              notes.allSatisfy({ $0.title.count <= 120 && $0.text.count <= 20_000 && $0.tags.count <= 12 && $0.tags.allSatisfy({ $0.count <= 40 }) && $0.created.timeIntervalSinceReferenceDate.isFinite && $0.modified.timeIntervalSinceReferenceDate.isFinite }) else { throw Problem.limit }
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.maxBytes else { throw Problem.limit }
        return data
    }
    static func decode(_ data: Data) throws -> Self {
        guard data.count <= maxBytes else { throw Problem.limit }
        if data.isEmpty { return .init() }
        let book = try JSONDecoder().decode(Self.self, from: data)
        _ = try book.encode()
        return book
    }
    mutating func migrate(_ legacy: String, now: Date) throws {
        guard !migratedLegacy else { return }
        var copy = self
        if !legacy.isEmpty {
            copy.notes.append(GraphiteNote(title: "Прежний блокнот", text: legacy, created: now, modified: now))
        }
        copy.migratedLegacy = true
        _ = try copy.encode()
        self = copy
    }
    mutating func save(_ note: GraphiteNote, original: GraphiteNote?, now: Date) throws {
        var copy = self
        var item = note
        item.modified = now
        if let index = copy.notes.firstIndex(where: { $0.id == note.id }) {
            guard copy.notes[index] == original else { throw Problem.conflict }
            copy.notes[index] = item
        } else {
            guard original == nil else { throw Problem.conflict }
            copy.notes.append(item)
        }
        _ = try copy.encode()
        self = copy
    }
    mutating func merge(_ imported: [GraphiteNote]) throws {
        var copy = self
        for var note in imported {
            if let existing = copy.notes.first(where: { $0.id == note.id }) {
                if existing.sameContent(note) { continue }
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                let bytes = try encoder.encode(note)
                var salt = 0
                while true {
                    let alternate = Self.stableID(bytes + Data(String(salt).utf8))
                    if let other = copy.notes.first(where: { $0.id == alternate }) {
                        if other.sameContent(note) { break }
                        salt += 1
                    } else {
                        note.id = alternate
                        copy.notes.append(note)
                        break
                    }
                }
            } else {
                copy.notes.append(note)
            }
        }
        _ = try copy.encode()
        self = copy
    }
    func filtered(archived: Bool, query: String) -> [GraphiteNote] {
        notes.filter { $0.archived == archived && $0.matches(query) }.sorted {
            if $0.pinned != $1.pinned { return $0.pinned }
            if $0.modified != $1.modified { return $0.modified > $1.modified }
            return $0.id.uuidString < $1.id.uuidString
        }
    }
    static func stableID(_ data: Data) -> UUID {
        let b = Array(SHA256.hash(data: data).prefix(16))
        return UUID(uuid: (b[0],b[1],b[2],b[3],b[4],b[5],b[6],b[7],b[8],b[9],b[10],b[11],b[12],b[13],b[14],b[15]))
    }
    static func imported(_ data: Data, plain: Bool) throws -> [GraphiteNote] {
        guard !data.isEmpty, data.count <= maxBytes else { throw Problem.limit }
        if !plain, let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], root["schemaVersion"] as? Int == 2 {
            return try decode(data).notes
        }
        let text = try ScratchpadTransfer.decode(data, plain: plain)
        // Stable dates for legacy/TXT ensure repeated imports are exact, even days apart.
        let legacyDate = Date(timeIntervalSinceReferenceDate: 0)
        return [GraphiteNote(id: stableID(Data(text.utf8)), title: "Импорт", text: text, created: legacyDate, modified: legacyDate)]
    }
}

// A single bounded, recoverable local draft; the saved book remains authoritative.
// The original is immutable, including its timestamp, for stale-edit detection.
struct GraphiteNoteDraft: Codable, Equatable, Identifiable {
    static let maxBytes = 1_048_576
    var schema = 1
    let original: GraphiteNote?
    var value: GraphiteNote
    var rawTags: String
    var id: UUID { value.id }
    init(existing: GraphiteNote? = nil, now: Date = Date()) {
        original = existing
        value = existing ?? GraphiteNote(created: now, modified: now)
        rawTags = existing?.tags.joined(separator: ", ") ?? ""
    }
    var isDirty: Bool {
        if let original {
            return value.title != original.title || value.text != original.text ||
                value.pinned != original.pinned || value.archived != original.archived ||
                rawTags != original.tags.joined(separator: ", ")
        }
        return !value.title.isEmpty || !value.text.isEmpty || !rawTags.isEmpty || value.pinned || value.archived
    }
    var materialized: GraphiteNote {
        var result = value
        // Preserve the exact original ordering unless the user edits tags.
        if original?.tags.joined(separator: ", ") != rawTags {
            var seen = Set<String>()
            result.tags = rawTags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && seen.insert($0).inserted }
        }
        return result
    }
    func validateIdentity() throws {
        if let original {
            guard original.id == value.id, original.created == value.created,
                  original.modified == value.modified, original.tags == value.tags else {
                throw GraphiteNotesBook.Problem.invalid
            }
        } else {
            guard value.tags.isEmpty else { throw GraphiteNotesBook.Problem.invalid }
        }
        guard schema == 1, value.created.timeIntervalSinceReferenceDate.isFinite,
              value.modified.timeIntervalSinceReferenceDate.isFinite else { throw GraphiteNotesBook.Problem.invalid }
    }
    func recoveryData() throws -> Data {
        try validateIdentity()
        guard isDirty else { return Data() }
        // Reject too-large mutations as a whole; never truncate silently.
        guard value.title.utf8.count <= Self.maxBytes, value.text.utf8.count <= Self.maxBytes,
              rawTags.utf8.count <= Self.maxBytes else { throw GraphiteNotesBook.Problem.limit }
        let bytes = try JSONEncoder().encode(self)
        guard bytes.count <= Self.maxBytes else { throw GraphiteNotesBook.Problem.limit }
        return bytes
    }
    static func recover(_ data: Data) throws -> Self? {
        guard !data.isEmpty else { return nil }
        guard data.count <= maxBytes else { throw GraphiteNotesBook.Problem.limit }
        let root = try JSONSerialization.jsonObject(with: data) as? [String:Any]
        guard root?["schema"] as? Int == 1 else { throw GraphiteNotesBook.Problem.invalid }
        let d = try JSONDecoder().decode(Self.self, from: data)
        try d.validateIdentity()
        guard d.isDirty else { throw GraphiteNotesBook.Problem.invalid }
        return d
    }
    // Same exact prior draft required; reject competing editors before changing recovery.
    static func transition(from previous: Self, to next: Self, persisted: Data) throws -> Data {
        guard previous.id == next.id, previous.original == next.original else { throw GraphiteNotesBook.Problem.conflict }
        let old = try recover(persisted)
        guard old == (previous.isDirty ? previous : nil) else { throw GraphiteNotesBook.Problem.conflict }
        return try next.recoveryData()
    }
    static func canFinish(_ expected: Self, persisted: Data) throws {
        guard try recover(persisted) == (expected.isDirty ? expected : nil) else { throw GraphiteNotesBook.Problem.conflict }
    }
    // If a process stopped after saving the book but before clearing recovery,
    // a resumed draft recognizes the exact saved payload without duplicating it.
    func alreadyApplied(in book: GraphiteNotesBook) -> Bool {
        let n = materialized
        return book.notes.contains { $0.id == n.id && $0.title == n.title && $0.text == n.text &&
            $0.tags == n.tags && $0.pinned == n.pinned && $0.archived == n.archived && $0.created == n.created }
    }
}
