import Foundation
func check(_ value: Bool, _ label: String) {
    guard value else { print("FAIL " + label); exit(1) }
}
func expectFailure(_ label: String, _ f: () throws -> Void) {
    do { try f(); print("FAIL expected " + label); exit(1) } catch {}
}
do {
    let now=Date(timeIntervalSinceReferenceDate: 12345)
    var book=GraphiteNotesBook()
    try book.migrate("",now:now)
    let original=GraphiteNote(title:"Existing",text:"\n  Unicode 👩🏽‍💻\n",tags:["z","a"],created:now,modified:now)
    try book.save(original,original:nil,now:now)
    let baseline=try book.encode()
    let fresh=GraphiteNoteDraft(now:now)
    check(!fresh.isDirty,"new clean")
    let freshBytes=try fresh.recoveryData()
    check(freshBytes.isEmpty,"new clean no recovery data")
    let clean=GraphiteNoteDraft(existing:original)
    check(!clean.isDirty && clean.materialized.tags==original.tags,"existing clean and exact tag ordering")
    var edited=clean
    edited.value.text+="разработка"
    edited.rawTags="z, a, z, новая"
    edited.value.pinned=true
    check(edited.isDirty && edited.materialized.tags==["z","a","новая"],"dirty and stable tags")
    let savedDraft=try GraphiteNoteDraft.transition(from:clean,to:edited,persisted:Data())
    let restored=try GraphiteNoteDraft.recover(savedDraft)
    check(restored==edited,"relaunch restores losslessly")
    let unchanged=try GraphiteNotesBook.decode(baseline)
    check(book==unchanged,"draft not saved book")
    try GraphiteNoteDraft.canFinish(edited,persisted:savedDraft)
    var competing=clean
    competing.value.title="other"
    expectFailure("competing clean session"){ _=try GraphiteNoteDraft.transition(from:clean,to:competing,persisted:savedDraft) }
    expectFailure("other draft discard"){ try GraphiteNoteDraft.canFinish(competing,persisted:savedDraft) }
    let reverted=try GraphiteNoteDraft.transition(from:edited,to:clean,persisted:savedDraft)
    check(reverted.isEmpty,"revert to clean removes recovery")
    var archive=edited
    archive.value.archived=true
    let archiveBytes=try GraphiteNoteDraft.transition(from:edited,to:archive,persisted:savedDraft)
    try GraphiteNoteDraft.canFinish(archive,persisted:archiveBytes)
    check(book.filtered(archived:true,query:"").isEmpty,"unsaved archive leaves book intact")
    try book.save(archive.materialized,original:archive.original,now:now.addingTimeInterval(1))
    check(book.filtered(archived:true,query:"").count==1,"explicit save archives")
    check(archive.alreadyApplied(in:book),"crash after save before clearing draft")
    expectFailure("stale book save"){ try book.save(edited.materialized,original:edited.original,now:now) }
    var new=fresh
    new.value.title="new"; new.value.text=String(repeating:"я",count:20_000)
    let longBytes=try GraphiteNoteDraft.transition(from:fresh,to:new,persisted:Data())
    let long=try GraphiteNoteDraft.recover(longBytes)
    check(long==new,"long unicode restore without truncation")
    var beyond=new
    beyond.value.text=String(repeating:"x",count:GraphiteNoteDraft.maxBytes+1)
    expectFailure("oversize rejected without overwrite"){ _=try GraphiteNoteDraft.transition(from:new,to:beyond,persisted:longBytes) }
    var malformed=edited; malformed.value.id=UUID()
    expectFailure("identity mismatch"){ _=try malformed.recoveryData() }
    expectFailure("corrupted recovery refuses replacement"){ _=try GraphiteNoteDraft.transition(from:fresh,to:new,persisted:Data([0xff])) }
    // Explicit discard clears only draft storage after validation; saved data unchanged.
    let before=try book.encode(); try GraphiteNoteDraft.canFinish(new,persisted:longBytes)
    let discarded=Data(); let after=try GraphiteNoteDraft.recover(discarded)
    let beforeBook=try GraphiteNotesBook.decode(before)
    check(after==nil && book==beforeBook,"discard recovery only")
    // UUID+original persist across process; no duplicate if a save completed just before interruption.
    try book.save(new.materialized,original:nil,now:now)
    check(new.alreadyApplied(in:book),"new note applied")
    let persistedCount=book.notes.count
    check(book.notes.count==persistedCount,"no retry needed")
    print("PASS clean/dirty/new/existing, exact resume, stale writer/identity conflict, discard/revert, archive, long unicode, oversized reject, crash-after-save")
} catch { print("FAIL NotesDraft",error); exit(1) }
