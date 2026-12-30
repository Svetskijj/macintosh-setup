import SwiftUI
import Foundation
#if !os(watchOS)
import UniformTypeIdentifiers
struct GraphiteNotesDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .plainText] }
    var bytes: Data
    init(bytes: Data = Data()) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, data.count <= GraphiteNotesBook.maxBytes else { throw GraphiteNotesBook.Problem.limit }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: bytes) }
}
#endif

struct GraphiteNotesView: View {
    @AppStorage private var saved: Data
    @AppStorage private var legacy: String
    @State private var query = ""
    @State private var archive = false
    @State private var editor: GraphiteNote?
    @State private var status = ""
    #if !os(watchOS)
    @State private var importing = false
    @State private var exporting = false
    @State private var exported = GraphiteNotesDocument()
    @State private var exportKind = UTType.json
    @State private var pending: [GraphiteNote]?
    @State private var importPreview = false
    #endif
    init(storageKey: String, legacyKey: String) {
        _saved = AppStorage(wrappedValue: Data(), storageKey)
        _legacy = AppStorage(wrappedValue: "", legacyKey)
    }
    private var book: GraphiteNotesBook? { try? GraphiteNotesBook.decode(saved) }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("Заметки", systemImage: "note.text").font(.system(.headline, design: .monospaced))
                Spacer()
                Button { editor = GraphiteNote() } label: { Image(systemName: "square.and.pencil") }
                    .accessibilityLabel("Новая заметка")
                    .disabled(book == nil || book?.migratedLegacy != true)
            }
            TextField("Поиск по тексту и тегам", text: $query)
            Toggle("Архив", isOn: $archive).font(.caption)
            if let book {
                let rows = book.filtered(archived: archive, query: query)
                if rows.isEmpty { Text("Нет заметок").font(.caption).foregroundStyle(.secondary) }
                ForEach(rows) { note in
                    Button { editor = note } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                if note.pinned { Image(systemName: "pin.fill").accessibilityLabel("Закреплено") }
                                Text(note.displayTitle).font(.headline).lineLimit(1)
                                Spacer()
                            }
                            Text(note.text).lineLimit(2).font(.caption).foregroundStyle(.secondary)
                            if !note.tags.isEmpty { Text(note.tags.map { "#" + $0 }.joined(separator: " ")).font(.caption2).lineLimit(2) }
                            Text(note.modified == Date(timeIntervalSinceReferenceDate: 0) ? "Дата неизвестна" : note.modified.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(6)
                        .overlay(Rectangle().stroke(.primary.opacity(0.23), lineWidth: 1))
                    }.buttonStyle(.plain)
                }
            } else {
                Text("Хранилище не прочитано. Данные не перезаписаны.").font(.caption)
            }
            #if !os(watchOS)
            HStack {
                Button("Импорт") { importing = true }.disabled(book?.migratedLegacy != true)
                Button("Экспорт JSON") { prepareExport() }.disabled(book == nil)
            }.font(.caption)
            #endif
            if !status.isEmpty { Text(status).font(.caption) }
            Text("На этом устройстве. Без Apple Notes и автоматической синхронизации.").font(.caption2).foregroundStyle(.secondary)
        }
        .onAppear { migrate() }
        .sheet(item: $editor) { item in editorSheet(item) }
        #if !os(watchOS)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText], allowsMultipleSelection: false) { result in
            do {
                guard let url = try result.get().first else { throw GraphiteNotesBook.Problem.invalid }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                guard info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize, size > 0, size <= GraphiteNotesBook.maxBytes else { throw GraphiteNotesBook.Problem.limit }
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                let data = try file.read(upToCount: GraphiteNotesBook.maxBytes + 1) ?? Data()
                pending = try GraphiteNotesBook.imported(data, plain: url.pathExtension.lowercased() == "txt")
                importPreview = true
            } catch { status = "Импорт не удался. Данные сохранены."; pending = nil }
        }
        .sheet(isPresented: $importPreview, onDismiss: { pending = nil }) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Импорт: \(pending?.count ?? 0)").font(.headline)
                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(pending ?? []) { note in
                            Text(note.displayTitle).font(.headline)
                            Text(note.text).font(.caption).lineLimit(4)
                            Divider()
                        }
                    }
                }
                Text("Добавить без замены. Совпадающие записи не дублируются.").font(.caption)
                HStack {
                    Button("Отмена") { importPreview = false }
                    Button("Добавить") {
                        transact { try $0.merge(pending ?? []) }
                        importPreview = false
                    }
                }
            }.padding()
            #if os(macOS)
            .frame(width: 440, height: 360)
            #endif
        }
        .fileExporter(isPresented: $exporting, document: exported, contentType: exportKind, defaultFilename: exportKind == .plainText ? "Graphite-Note.txt" : "Graphite-Notes.json") { result in
            switch result { case .success: status = "Экспорт завершён."; case .failure: status = "Экспорт не завершён." }
            exported = GraphiteNotesDocument()
        }
        #endif
    }
    private func migrate() {
        do {
            var next = try GraphiteNotesBook.decode(saved)
            guard !next.migratedLegacy else { return }
            try next.migrate(legacy, now: Date())
            saved = try next.encode()
        } catch { status = "Прежняя заметка сохранена без изменений. Не удалось перенести." }
    }
    @discardableResult private func transact(_ change: (inout GraphiteNotesBook) throws -> Void) -> Bool {
        do {
            var next = try GraphiteNotesBook.decode(saved)
            guard next.migratedLegacy else { throw GraphiteNotesBook.Problem.invalid }
            try change(&next)
            saved = try next.encode()
            status = "Сохранено."
            return true
        } catch { status = "Не сохранено: лимит или конфликт. Исходные данные не изменены."; return false }
    }
    private func editorSheet(_ item: GraphiteNote) -> some View {
        let original = book?.notes.first(where: { $0.id == item.id })
        return GraphiteNoteEditor(note: item) { draft in
            transact { try $0.save(draft, original: original, now: Date()) }
        }
    }
    #if !os(watchOS)
    private func prepareExport() {
        do { guard let book else { throw GraphiteNotesBook.Problem.invalid }; exported = .init(bytes: try book.encode()); exportKind = .json; exporting = true }
        catch { status = "Экспорт не удался." }
    }
    #endif
}
private struct GraphiteNoteEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var note: GraphiteNote
    @State private var tags = ""
    @State private var warning = ""
    let save: (GraphiteNote) -> Bool
    #if !os(watchOS)
    @State private var exportingText = false
    @State private var textDocument = GraphiteNotesDocument()
    #endif
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                TextField("Заголовок", text: $note.title).font(.headline)
                #if os(watchOS)
                TextField("Текст", text: $note.text)
                #else
                TextEditor(text: $note.text).frame(minHeight: 160)
                    .accessibilityLabel("Текст заметки")
                #endif
                TextField("Теги через запятую", text: $tags)
                Toggle("Закрепить", isOn: $note.pinned)
                Toggle("В архив", isOn: $note.archived)
                if !warning.isEmpty { Text(warning).font(.caption) }
                Button("Сохранить") {
                    note.tags = Array(Set(tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
                    if save(note) { dismiss() } else { warning = "Не сохранено. Проверьте размер или откройте заметку заново." }
                }.buttonStyle(.borderedProminent).tint(.gray)
                #if !os(watchOS)
                Button("Экспорт черновика TXT") {
                    note.tags = Array(Set(tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
                    textDocument = GraphiteNotesDocument(bytes: Data(note.text.utf8))
                    exportingText = true
                }
                #endif
                Button("Отмена") { dismiss() }
            }.padding()
        }.onAppear { tags = note.tags.joined(separator: ", ") }
        #if !os(watchOS)
        .fileExporter(isPresented: $exportingText, document: textDocument, contentType: .plainText, defaultFilename: "Graphite-Note.txt") { result in
            switch result { case .success: warning = "TXT экспортирован. Черновик ещё не сохранён."; case .failure: warning = "Экспорт не завершён." }
            textDocument = GraphiteNotesDocument()
        }
        #endif
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 390)
        #endif
    }
}
