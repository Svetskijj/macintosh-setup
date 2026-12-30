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
    @AppStorage private var recovery: Data
    @State private var query = ""
    @State private var archive = false
    @State private var editor: GraphiteNoteDraft?
    @State private var discardRecovery = false
    @State private var recoveryToDiscard: Data?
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
        _recovery = AppStorage(wrappedValue: Data(), storageKey + ".draft.v1")
    }
    private var book: GraphiteNotesBook? { try? GraphiteNotesBook.decode(saved) }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("Заметки", systemImage: "note.text").font(.system(.headline, design: .monospaced))
                Spacer()
                Button { editor = GraphiteNoteDraft() } label: { Image(systemName: "square.and.pencil").frame(minWidth: 44, minHeight: 44) }
                    .accessibilityLabel("Новая заметка")
                    .disabled(book == nil || book?.migratedLegacy != true || !recovery.isEmpty)
            }
            if !recovery.isEmpty { recoveryPanel }
            TextField("Поиск по тексту и тегам", text: $query)
                .accessibilityLabel("Поиск заметок по тексту и тегам")
            Toggle("Архив", isOn: $archive).font(.caption)
            if let book {
                let rows = book.filtered(archived: archive, query: query)
                if rows.isEmpty { Text("Нет заметок").font(.caption).foregroundStyle(.secondary) }
                ForEach(rows) { note in
                    Button { editor = GraphiteNoteDraft(existing: note) } label: {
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
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(6)
                        .overlay(Rectangle().stroke(.primary.opacity(0.23), lineWidth: 1))
                    }.buttonStyle(.plain)
                        .accessibilityLabel(note.displayTitle)
                        .accessibilityHint("Редактировать заметку")
                        .disabled(!recovery.isEmpty)
                }
            } else {
                Text("Хранилище не прочитано. Данные не перезаписаны.").font(.caption)
            }
            #if !os(watchOS)
            HStack {
                Button("Импорт") { importing = true }.disabled(book?.migratedLegacy != true || !recovery.isEmpty)
                Button("Экспорт JSON") { prepareExport() }.disabled(book == nil)
            }.font(.caption)
            #endif
            if !status.isEmpty { Text(status).font(.caption) }
            Text("На этом устройстве. Без Apple Notes и автоматической синхронизации.").font(.caption2).foregroundStyle(.secondary)
        }
        .onAppear { migrate() }
        .sheet(item: $editor) { item in editorSheet(item) }
        .confirmationDialog("Удалить несохранённый черновик?", isPresented: $discardRecovery, titleVisibility: .visible) {
            Button("Отбросить черновик", role: .destructive) {
                if recoveryToDiscard == recovery { recovery = Data(); status = "Черновик отброшен. Заметки не изменены." }
                else { status = "Черновик изменился. Откройте его заново." }
                recoveryToDiscard = nil
            }
            Button("Продолжить хранить", role: .cancel) { recoveryToDiscard = nil }
        } message: { Text("Сохранённые заметки не изменятся.") }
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
    private var recoveryPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Есть несохранённый черновик", systemImage: "doc.badge.clock").font(.headline)
            if let draft = try? GraphiteNoteDraft.recover(recovery) {
                Button { editor = draft } label: {
                    Text("Продолжить редактирование").frame(minHeight: 44)
                }
                    .disabled(book?.migratedLegacy != true)
            } else {
                Text("Черновик не прочитан. Он не будет перезаписан автоматически.").font(.caption)
            }
            Button { recoveryToDiscard = recovery; discardRecovery = true } label: {
                Text("Отбросить…").frame(minHeight: 44)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(8).overlay(Rectangle().stroke(.primary.opacity(0.35), lineWidth: 1))
    }
    private func editorSheet(_ item: GraphiteNoteDraft) -> some View {
        GraphiteNoteEditor(draft: item) { previous, next in
            recovery = try GraphiteNoteDraft.transition(from: previous, to: next, persisted: recovery)
        } save: { draft in
            do {
                try GraphiteNoteDraft.canFinish(draft, persisted: recovery)
                if !draft.isDirty { return true }
                guard let current = book, current.migratedLegacy else { throw GraphiteNotesBook.Problem.invalid }
                if !draft.alreadyApplied(in: current) {
                    guard transact({ try $0.save(draft.materialized, original: draft.original, now: Date()) }) else { return false }
                } else { status = "Эта версия уже сохранена." }
                recovery = Data()
                return true
            } catch { status = "Конфликт черновика. Заметки не изменены."; return false }
        } discard: { draft in
            do {
                try GraphiteNoteDraft.canFinish(draft, persisted: recovery)
                recovery = Data()
                return true
            } catch { return false }
        }
    }
    #if !os(watchOS)
    private func prepareExport() {
        do { guard let book else { throw GraphiteNotesBook.Problem.invalid }; exported = .init(bytes: try book.encode()); exportKind = .json; exporting = true }
        catch { status = "Экспорт не удался." }
    }
    #endif
}
struct GraphiteNoteEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: GraphiteNoteDraft
    @State private var warning = ""
    @State private var confirmClose = false
    let preserve: (GraphiteNoteDraft, GraphiteNoteDraft) throws -> Void
    let save: (GraphiteNoteDraft) -> Bool
    let discard: (GraphiteNoteDraft) -> Bool
    #if !os(watchOS)
    @State private var exportingText = false
    @State private var textDocument = GraphiteNotesDocument()
    #endif
    private func binding<T>(_ path: WritableKeyPath<GraphiteNoteDraft,T>) -> Binding<T> {
        Binding(get: { draft[keyPath:path] }, set: { value in
            var next = draft
            next[keyPath:path] = value
            do { try preserve(draft, next); draft = next; warning = "" }
            catch { warning = "Изменение не принято: черновик слишком большой или уже изменён. Прежний текст сохранён." }
        })
    }
    private func finish() {
        if save(draft) { dismiss() }
        else { warning = "Не сохранено. Черновик остался: проверьте размер или конфликт." }
    }
    private func close() {
        if draft.isDirty { confirmClose = true }
        else { dismiss() }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if draft.isDirty {
                    Label("Черновик · не сохранён", systemImage: "doc.badge.clock").font(.caption)
                        .accessibilityAddTraits(.isHeader)
                }
                TextField("Заголовок", text: binding(\.value.title)).font(.headline)
                    .accessibilityLabel("Заголовок заметки")
                #if os(watchOS)
                TextField("Текст", text: binding(\.value.text))
                    .accessibilityLabel("Текст заметки")
                #else
                TextEditor(text: binding(\.value.text)).frame(height: 180)
                    .accessibilityLabel("Текст заметки")
                #endif
                TextField("Теги через запятую", text: binding(\.rawTags))
                    .accessibilityLabel("Теги через запятую")
                Toggle("Закрепить", isOn: binding(\.value.pinned))
                Toggle("В архив", isOn: binding(\.value.archived))
                if !warning.isEmpty { Text(warning).font(.caption).accessibilityLabel(warning) }
                Button { finish() } label: {
                    Text("Сохранить").frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.22, green: 0.23, blue: 0.24))
                    .disabled(!draft.isDirty)
                #if !os(watchOS)
                Button {
                    textDocument = GraphiteNotesDocument(bytes: Data(draft.value.text.utf8))
                    exportingText = true
                } label: { Text("Экспорт черновика TXT").frame(minHeight: 44) }
                #endif
                Button { close() } label: { Text("Закрыть").frame(maxWidth: .infinity, minHeight: 44) }
            }.padding()
        }
        .background(Color(red: 0.11, green: 0.12, blue: 0.13).ignoresSafeArea())
        .foregroundStyle(Color(red: 0.90, green: 0.91, blue: 0.88))
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(draft.isDirty)
        .confirmationDialog("Несохранённые изменения", isPresented: $confirmClose, titleVisibility: .visible) {
            Button("Сохранить и закрыть") { finish() }
            Button("Отбросить изменения", role: .destructive) {
                if discard(draft) { dismiss() }
                else { warning = "Черновик изменился. Он не удалён." }
            }
            Button("Продолжить редактирование", role: .cancel) {}
        } message: { Text("Черновик пока находится на этом устройстве. Сохранённая заметка не изменена.") }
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
