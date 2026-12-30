import Foundation
@main struct FocusJourneys{
 static func check(_ condition:@autoclosure ()->Bool,_ message:String){precondition(condition(),message)}
 static func mustThrow(_ code:()throws->Void){do{try code();fatalError("invalid input accepted")}catch{}}
 @MainActor static func main()throws{
    let t0=Date(timeIntervalSince1970:1000)
    var book=FocusBook()
    let project=FocusDraft(kind:.project,title:"Study",body:"Synthetic project")
    try book.save(project,now:t0)
    var task=FocusDraft(kind:.task,title:"Draft outline",body:"First actionable step",projectID:project.id)
    try book.save(task,now:t0)
    check(book.inbox.count==1 && book.nextTask==nil,"capture inbox not auto selected")
    try book.chooseNext(task.id,now:t0)
    check(book.nextTask?.id==task.id && book.ready.count==1,"explicit next step")
    let second=FocusDraft(kind:.task,title:"Read chapter",projectID:project.id);try book.save(second,now:t0)
    book.toggleTimer(at:t0)
    check(book.cycle.session.phase == .running && book.cycle.linkedTaskID==task.id,"link actual selected task")
    mustThrow{try book.chooseTimer(.breakTime)}
    try book.chooseNext(second.id,now:t0.addingTimeInterval(1))
    check(book.cycle.linkedTaskID==task.id && book.nextTask?.id==second.id,"next can change without altering active session")
    book.toggleTimer(at:t0.addingTimeInterval(30))
    check(book.cycle.session.phase == .paused && book.cycle.session.seconds(at:t0)==1470,"pause preserves remaining")
    var recovered=try FocusBook.decode(book.data())
    check(recovered==book,"round trip")
    recovered.toggleTimer(at:t0.addingTimeInterval(100))
    check(recovered.cycle.session.seconds(at:t0.addingTimeInterval(101))==1469,"resume")
    check(recovered.cycle.session.seconds(at:t0.addingTimeInterval(-1000))<=1500,"wall clock backwards bounded")
    let deadline=recovered.cycle.session.end!
    recovered.reconcile(at:deadline.addingTimeInterval(60))
    check(recovered.cycle.session.phase == .finished && recovered.completions.count==1 && recovered.completions[0].completedAt==deadline,"deadline recovered once")
    recovered.reconcile(at:deadline.addingTimeInterval(120));check(recovered.completions.count==1,"completion idempotent")
    try recovered.setTask(second.id,state:.done,now:deadline)
    check(recovered.nextTask==nil && recovered.cycle.linkedTaskID==task.id,"complete next without resetting timer")
    recovered.resetTimer();check(recovered.cycle.session.phase == .ready && recovered.completions.count==1,"explicit reset preserves history")
    try recovered.chooseTimer(.breakTime);recovered.toggleTimer(at:deadline)
    let breakEnd=recovered.cycle.session.end!
    recovered.toggleTimer(at:breakEnd.addingTimeInterval(1))
    check(recovered.cycle.session.phase == .finished && recovered.completions.count==2,"stale Pause at expiry must not start another timer")
    let note=FocusDraft(kind:.note,title:"Idea",body:"Synthetic local note",projectID:project.id)
    try recovered.save(note,now:t0)
    try recovered.setArchive(.project,id:project.id,archived:true,now:t0)
    check(recovered.tasks.count==2 && recovered.notes.count==1,"archive project retains children")
    try recovered.setArchive(.note,id:note.id,archived:true,now:t0)
    try recovered.setArchive(.note,id:note.id,archived:false,now:t0)
    check(!recovered.notes[0].archived,"restore reversible")
    task.title="Modified step";task.editing=true;try recovered.save(task,now:t0)
    check(recovered.tasks.first{$0.id==task.id}?.title=="Modified step","edit stable ID")
    let archive=recovered.archive()
    let bytes=try archive.data()
    let raw=String(data:bytes,encoding:.utf8)!
    check(!raw.contains("\"cycle\"") && !raw.contains("\"completions\"") && !raw.contains("\"draft\""),"transfer excludes timer, history and draft")
    var other=FocusBook();try other.merge(FocusArchive.decode(bytes));let merged=other
    try other.merge(FocusArchive.decode(bytes));check(other==merged,"identical reimport no duplicate")
    var conflict=archive;conflict.tasks[0].title="Conflicting"
    mustThrow{try other.merge(conflict)};check(other==merged,"atomic import conflict")
    mustThrow{_=try FocusArchive.decode(Data("{\"schemaVersion\":99,\"notes\":[]}".utf8))}
    mustThrow{_=try FocusArchive.decode(Data(repeating:0,count:FocusBook.maxBytes+1))}
    var orphan=archive;orphan.tasks[0].projectID=UUID();mustThrow{_=try orphan.data()}
    let legacyID=UUID()
    let legacy:[String:Any]=["schemaVersion":2,"notes":[["id":legacyID.uuidString,"title":"Legacy note","text":"Local synthetic","tags":["tag"],"pinned":true,"archived":false,"created":1000.0,"modified":1001.0]]]
    let imported=try FocusArchive.decode(JSONSerialization.data(withJSONObject:legacy))
    check(imported.notes.count==1 && imported.notes[0].id==legacyID && imported.notes[0].tags==["tag"] && imported.notes[0].pinned,"explicit existing Notes v2 interchange")
    try other.merge(imported);check(other.notes.count==2,"legacy merge")
    for route in FocusRoute.allCases{check(FocusRoute.parse(URL(string:"macintoshfocusqa://"+route.rawValue)!)==route,"route screen only")}
    for bad in ["https://focus","macintoshfocusqa://unknown","macintoshfocusqa://focus?start=1","macintoshfocusqa://notes/import","macintoshfocusqa://user:pass@inbox","macintoshfocusqa://inbox#x","macintoshfocusqa://focus:88"]{
        check(FocusRoute.parse(URL(string:bad)!)==nil,"reject route payload")
    }
    check(FocusLanguage(Locale(identifier:"ru_RU")).text("Focus","Фокус")=="Фокус","Russian")
    check(FocusLanguage(Locale(identifier:"en_US")).text("Focus","Фокус")=="Focus","English")
    check(FocusLanguage(Locale(identifier:"de_DE")).text("Focus","Фокус")=="Focus","fallback")
    let root=FileManager.default.temporaryDirectory.appendingPathComponent("FocusSynthetic-"+UUID().uuidString,isDirectory:true)
    defer{try? FileManager.default.removeItem(at:root)}
    let disk=FocusDisk(directory:root)
    let store=FocusStore(disk:disk,now:t0,useStandard:false)
    check(!store.bookBlocked && store.book.tasks.isEmpty,"new local store")
    check(store.startDraft(.task),"new draft")
    store.updateDraft{$0.title="Unsaved interruption";$0.body="Draft survives"}
    let draftID=store.draft!.id
    let reloaded=FocusStore(disk:disk,now:t0,useStandard:false)
    check(reloaded.draft?.id==draftID && reloaded.draft?.body=="Draft survives","draft recover on relaunch")
    check(!reloaded.startDraft(.note),"avoid overwriting pending draft")
    check(reloaded.saveDraft(at:t0),"explicit save")
    let after=FocusStore(disk:disk,now:t0,useStandard:false)
    check(after.draft==nil && after.book.tasks.count==1,"saved one item")
    after.selectNext(after.book.tasks[0].id);after.toggleTimer(at:t0)
    let end=after.book.cycle.session.end!
    let launched=FocusStore(disk:disk,now:end.addingTimeInterval(40),useStandard:false)
    check(launched.book.cycle.session.phase == .finished && launched.book.completions.count==1,"persistent deadline reconciliation")
    let launchedAgain=FocusStore(disk:disk,now:end.addingTimeInterval(50),useStandard:false)
    check(launchedAgain.book.completions.count==1,"no duplicate recovery")
    check(launchedAgain.startDraft(.note),"new second draft")
    launchedAgain.updateDraft{$0.title="Discard test"}
    check(launchedAgain.discardDraft() && launchedAgain.book.tasks.count==1,"discard only draft")
    // Corruption quarantine: original file remains bytes-identical and no edits.
    let badFile=root.appendingPathComponent("book-v1.json")
    let broken=Data("synthetic corrupted file".utf8);try broken.write(to:badFile,options:.atomic)
    let badStore=FocusStore(disk:disk,now:t0,useStandard:false)
    check(badStore.bookBlocked && !badStore.startDraft(.task),"corrupt book blocks edits")
    check(badStore.recoveryCopy()==broken,"explicit raw recovery copy")
    let preserved=try Data(contentsOf:badFile);check(preserved==broken,"corrupted source untouched")
    print("PASS Focus journey: capture→next→linked session, pause/resume/relaunch/expiry/reset, project/note/task archive, draft restart/discard, bounded transfer/migration/conflict, strict routes, EN/RU, corrupt file preserved.")
 }
}
