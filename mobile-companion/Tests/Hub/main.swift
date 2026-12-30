import Foundation
import Darwin
func check(_ value:Bool,_ label:String){guard value else{print("FAIL "+label);exit(1)}}
func reject(_ label:String,_ f:()throws->Void){do{try f();print("FAIL accepted "+label);exit(1)}catch{}}
struct LegacyFixture:Encodable {let version:Int=2;let checkIns:[CheckIn]}
do{
    #if HUB_HEALTHKIT_ENABLED
    check(HubHealthCapability.enabled,"approved host HealthKit enabled")
    #else
    check(!HubHealthCapability.enabled,"neutral no-capability build disabled")
    #endif
    let t=Date(timeIntervalSinceReferenceDate:12_345)
    let fresh=CheckIn(time:t,mood:3,anxiety:1,energy:2,wellbeing:4,symptoms:["Стресс"],note:"Synthetic Unicode 👩🏽‍💻")
    let second=CheckIn(time:t.addingTimeInterval(60),mood:2,anxiety:nil,energy:nil,wellbeing:nil,note:"Synthetic")
    let enc=JSONEncoder();enc.dateEncodingStrategy = .iso8601
    let oldJSON=try enc.encode(LegacyFixture(checkIns:[fresh,second]))
    let incoming=try HubHealthImport.decode(oldJSON)
    check(incoming==[fresh,second],"legacy ISO8601 exact export import")
    let base=Journal(checkIns:[fresh])
    let plan=try HubHealthImport.plan(incoming,in:base)
    check(plan.duplicates==1 && plan.conflicts==0 && plan.additions==[second],"preview counts")
    let merged=try HubHealthImport.merged(plan,in:base)
    check(merged.checkIns==[fresh,second] && merged.importedIDs==[second.id],"added entries marked cross source")
    let repeatPlan=try HubHealthImport.plan(incoming,in:merged)
    check(repeatPlan.duplicates==2 && repeatPlan.additions.isEmpty,"idempotence")
    var conflict=fresh;conflict.mood=0
    let conflictPlan=try HubHealthImport.plan([conflict],in:merged)
    check(conflictPlan.conflicts==1 && conflictPlan.additions.isEmpty,"same ID conflict no overwrite")
    let round=try JournalSchema.decode(JournalSchema.encode(merged))
    check(round==merged,"exact protected v3 schema")
    let v3=try HubHealthImport.decode(JournalSchema.encode(merged))
    check(v3==merged.checkIns,"v3 exact transfer")
    reject("duplicate incoming ID"){_ = try HubHealthImport.plan([fresh,fresh],in:base)}
    var tag=fresh;tag.symptoms=["UnknownTag"]
    reject("unknown tag"){_ = try HubHealthImport.plan([tag],in:base)}
    var unknown=try JSONSerialization.jsonObject(with:oldJSON) as! [String:Any]
    unknown["unexpected"]=true
    reject("unknown field"){_ = try HubHealthImport.decode(JSONSerialization.data(withJSONObject:unknown))}
    reject("oversized data"){_ = try HubHealthImport.decode(Data(repeating:32,count:JournalSchema.maxBytes+1))}
    check(MetricReadPlan.approved==["steps","distance","energy","exercise","workouts","sleep","pulse","restingPulse","hrv","respiration","oxygen","vo2","speed","weight","temperature"],"exact approved 15 read types")
    check(MetricReadPlan.validated([("steps","1"),("steps","2"),("bad","3"),("pulse","1"),("distance","4")])==["steps","distance"],"metric dedup and allowlist")
    check(MoodExportMapping.valence(0)==(-1) && MoodExportMapping.valence(4)==1 && MoodExportMapping.valence(5)==nil,"explicit mood mapping")
    var review=HealthPermissionReview()
    let ticket=review.begin(batch:true)!
    review.dataHidden();check(review.finish(ticket,batch:true,completed:true) && review.batchReviewCompleted,"permission lifecycle")
    var samples=HubCareReadings()
    for i in 0..<18{
        let item=HubCareSnapshot(diskFree:Int64(10000+i),battery:100-i,updated:t.addingTimeInterval(Double(i)*5))
        samples.record(item)
    }
    check(samples.samples.count==12 && samples.duration==55 && samples.batteryChange == -11 && samples.diskChange==11,"bounded rolling Care readings")
    samples.record(HubCareSnapshot(updated:t))
    check(samples.samples.count==1 && samples.duration==nil,"clock reversal starts interval")
    var lease=BatteryLeaseState()
    check(lease.acquire(previous:false) && !lease.acquire(previous:true),"two status screens share battery lease")
    check(lease.release()==nil && lease.count==1 && lease.release()==false && lease.count==0,"restore flag only at last release")
    check(lease.acquire(previous:true) && lease.release()==true,"restore originally enabled flag")
    check(MobileRoute.health.requiresExplicitTap && MobileRoute.care.requiresExplicitTap && MobileRoute.notes.supported(on:.watch),"private Health/Care and Watch Notes")
    check(MobileRoute.parse(URL(string:"macintoshcompanion://health")!,expectedScheme:"macintoshcompanion")==nil,"Health URL blocked")
    check(MobileRoute.parse(URL(string:"macintoshwatch://care")!,expectedScheme:"macintoshwatch")==nil,"Care URL blocked")
    // Only isolated synthetic temporary store; never normal application folder.
    let temp=try JournalPaths.canonicalExisting(FileManager.default.temporaryDirectory)
    let root=temp.appendingPathComponent("GraphiteHubSynthetic-"+UUID().uuidString,isDirectory:true)
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
    defer{try? FileManager.default.removeItem(at:root)}
    let folder=root.appendingPathComponent("HubJournal",isDirectory:true)
    let store=JournalStore(folder:folder,demo:false)
    check(store.add(fresh),"synthetic own check-in")
    let preview=try store.importPlan(incoming)
    check(store.applyImport(incoming,confirmed:preview),"explicit synthetic merge")
    let reopened=JournalStore(folder:folder,demo:false)
    check(reopened.journal==merged,"new store durable exact merge")
    let attrs=try JournalPaths.info(folder.appendingPathComponent("journal.json"))!
    check(attrs.st_mode & 0o777==0o600,"journal POSIX protection")
    let originalFile=root.appendingPathComponent("chosen.json")
    try oldJSON.write(to:originalFile)
    let read=try HubHealthImport.readChosenFile(originalFile,expectedSize:oldJSON.count)
    check(read==oldJSON,"chosen regular file descriptor")
    let symlink=root.appendingPathComponent("link.json")
    try FileManager.default.createSymbolicLink(at:symlink,withDestinationURL:originalFile)
    reject("selected symlink"){_ = try HubHealthImport.readChosenFile(symlink,expectedSize:oldJSON.count)}
    let alias=root.appendingPathComponent("FolderAlias")
    try FileManager.default.createSymbolicLink(at:alias,withDestinationURL:folder)
    let blocked=JournalStore(folder:alias,demo:false)
    check(!blocked.add(second),"symbolic journal folder blocked")
    let before=try JournalSchema.readFile(folder.appendingPathComponent("journal.json"))
    check(before==merged,"no alias write to real fixture")
    print("PASS old v2 + new v3 transfer, dedup/conflict, strict schema/bounds, cross-source export marker, protected atomic fixture, symlink rejection, 15-type permission mapping, Care rolling/battery lease, private routes")
}catch{print("FAIL synthetic Hub:",error);exit(1)}
