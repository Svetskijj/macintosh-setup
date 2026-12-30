import Foundation
func check(_ condition: Bool, _ name: String) {
    guard condition else { print("FAIL: \(name)"); exit(1) }
}
do {
    let now = Date(timeIntervalSinceReferenceDate: 12345)
    let text = "  old\nemoji 👩🏽‍💻\n\n"
    var b = GraphiteNotesBook()
    try b.migrate(text, now: now)
    let migrated = try b.encode()
    try b.migrate("other", now: Date())
    check(b.notes.count == 1 && b.notes[0].text == text, "lossless one-time migration")
    let decoded = try GraphiteNotesBook.decode(migrated)
    check(decoded == b, "roundtrip")
    var n = GraphiteNote(title:"Demo",text:"work",tags:["Tag"],pinned:true,created:now,modified:now)
    try b.save(n, original:nil, now:now)
    check(b.filtered(archived:false,query:"tag").first?.id == n.id,"search by tags")
    check(b.filtered(archived:false,query:"").first?.id == n.id,"pin ordering")
    let original = n
    n.archived = true
    try b.save(n, original: original, now: now)
    check(b.filtered(archived:true,query:"").count == 1,"archive")
    let archived = n
    n.archived = false
    try b.save(n, original:archived, now:now)
    check(b.filtered(archived:true,query:"").isEmpty,"restore")
    check((try? b.save(n, original:archived, now:now)) == nil,"stale edit conflict")
    let existing = b
    var oversized = n
    oversized.text = String(repeating:"x",count:20001)
    check((try? b.save(oversized,original:n,now:now)) == nil && b == existing,"atomic reject oversized")
    let legacy = try ScratchpadTransfer.encode(text)
    let imported = try GraphiteNotesBook.imported(legacy,plain:false)
    try b.merge(imported)
    let count = b.notes.count
    try b.merge(try GraphiteNotesBook.imported(Data(text.utf8),plain:true))
    check(b.notes.count == count,"v1/TXT dedup")
    var conflict = n
    conflict.text = "other"
    try b.merge([conflict])
    try b.merge([conflict])
    check(b.notes.count == count+1 && b.notes.contains(where: { $0.text == "other" }),"preserve conflicting note; repeated import idempotent")
    var same = n
    same.id = UUID()
    try b.merge([same])
    check(b.notes.count == count+2,"preserve distinct IDs even same contents")
    check((try? GraphiteNotesBook.decode(Data("bad".utf8))) == nil,"corruption remains unmodified")
    check((try? GraphiteNotesBook.imported(Data([255]),plain:true)) == nil,"invalid UTF8")
    print("PASS Notes migration, archive/restore, search/pin, conflict, UTF8, bounded import/export")
} catch { print("FAIL Notes test \(error)"); exit(1) }
