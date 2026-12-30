import Foundation
@MainActor final class SettingsPermissionProbe:TimerAlertBackend {
    var requests=0
    var checks=0
    func authorization()async->TimerAlertAuthorization {checks+=1;return .denied}
    func requestAuthorization()async throws->Bool{requests+=1;return false}
    func cancelPending(){}
    func clearDelivered(){}
    func currentTicket()async->TimerAlertTicket?{nil}
    func add(_ ticket:TimerAlertTicket,now:Date)async throws{}
}
@main struct SettingsTests {
    @MainActor static func main()async throws {
        let suite="macintosh.settings.synthetic."+UUID().uuidString
        let d=UserDefaults(suiteName:suite)!
        defer{d.removePersistentDomain(forName:suite)}
        let original=MacintoshPreferenceSnapshot.visualDefaults
        precondition(MacintoshPreferenceSnapshot.from(d)==original,"fresh defaults")
        d.set(true,forKey:"mobileContrast");d.set(false,forKey:"petMotionEnabled")
        d.set("h12",forKey:"graphite-clock-format-v1")
        d.set(false,forKey:"graphite-clock-seconds-v1")
        let migrated=MacintoshPreferenceSnapshot.from(d)
        precondition(migrated.highContrast && !migrated.petMotion && migrated.clockFormat=="h12" && !migrated.clockSeconds)
        precondition(migrated.petDefaultMode=="automatic" && migrated.petTap=="games" && migrated.homeModules)
        d.set("bad",forKey:"graphite-clock-format-v1");d.set(42,forKey:"petShowStatusStrip")
        d.set("exercise",forKey:"pet-default-mode-v1");d.set("unknown",forKey:"pet-tap-action-v1")
        let normalized=MacintoshPreferenceSnapshot.from(d)
        precondition(normalized.clockFormat=="system" && normalized.statusStrip && normalized.petDefaultMode=="automatic" && normalized.petTap=="games")
        let custom=MacintoshPreferenceSnapshot(schemaVersion:1,highContrast:true,statusStrip:false,petMotion:false,
          clockFormat:"h24",clockSeconds:false,petDefaultMode:"sleep",petTap:"mode",homeClock:false,homeModules:false,homeShortcuts:false)
        let bytes=try custom.encode()
        let roundtrip=try MacintoshPreferenceSnapshot.decode(bytes);precondition(roundtrip==custom)
        var dict=try JSONSerialization.jsonObject(with:bytes) as! [String:Any]
        for (key,value) in [("schemaVersion",2 as Any),("clockFormat","other" as Any),("petDefaultMode","exercise" as Any),("petTap","timer" as Any),("highContrast",1 as Any)] {
            let old=dict[key]!;dict[key]=value
            let bad=try JSONSerialization.data(withJSONObject:dict)
            precondition((try? MacintoshPreferenceSnapshot.decode(bad))==nil,"reject "+key);dict[key]=old
        }
        let needed=dict.removeValue(forKey:"homeModules")!
        precondition((try? MacintoshPreferenceSnapshot.decode(JSONSerialization.data(withJSONObject:dict)))==nil)
        dict["homeModules"]=needed;dict["session-v1"]="bad"
        precondition((try? MacintoshPreferenceSnapshot.decode(JSONSerialization.data(withJSONObject:dict)))==nil)
        precondition((try? MacintoshPreferenceSnapshot.decode(Data(repeating:32,count:MacintoshPreferenceSnapshot.maxBytes+1)))==nil)
        // Preserve all unrelated synthetic user content and timer permissions.
        let protected:[String:Any]=[
          "session-v1":Data([1,2,3,4]),"timer-alert-opt-in-v1":true,
          "mobileToolboxScratchpadV1":"synthetic note","graphiteNotesBookV2":Data([5,6,7]), "mobileBroDraftV1":"synthetic draft",
          "mobileBroRouteV1":"synthetic route","happyMac.play.records.enabled.v1":true,
          "happyMac.play.record.reaction.v1":234,"health-placeholder":"synthetic"]
        for (key,val) in protected{d.set(val,forKey:key)}
        let before=d.dictionaryRepresentation()
        try custom.apply(to:d)
        precondition(MacintoshPreferenceSnapshot.from(d)==custom)
        for key in protected.keys{precondition(NSDictionary(dictionary:[key:before[key]!]).isEqual(to:[key:d.object(forKey:key)!]),"preserve "+key)}
        try MacintoshPreferenceSnapshot.visualDefaults.apply(to:d)
        precondition(MacintoshPreferenceSnapshot.from(d)==original)
        for key in protected.keys{precondition(NSDictionary(dictionary:[key:before[key]!]).isEqual(to:[key:d.object(forKey:key)!]),"reset preserves "+key)}
        precondition(MacintoshSettingsSection.pet.matches("сон питомец"))
        precondition(MacintoshSettingsSection.alerts.matches("таймер разрешения"))
        precondition(!MacintoshSettingsSection.appearance.matches("календарь"))
        let probe=SettingsPermissionProbe(),coordinator=TimerAlertCoordinator(backend:probe)
        let status=await coordinator.currentAuthorization()
        precondition(status == .denied && probe.checks==1 && probe.requests==0)
        print("PASS synthetic migration, exact 10-key roundtrip, strict schema/types/size, reset preserving unrelated notes/drafts/timer/records/permission, search, read-only permission check.")
    }
}
