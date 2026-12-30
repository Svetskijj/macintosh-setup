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
