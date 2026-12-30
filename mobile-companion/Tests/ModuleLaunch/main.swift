import Foundation
@main struct ModuleTests {
 @MainActor static func main()async throws {
    let phone=MobileRoute.allCases.filter{$0.supported(on:.phone)}
    let watch=MobileRoute.allCases.filter{$0.supported(on:.watch)}
    precondition(phone.count==16 && watch.count==12)
    for route in phone {
        precondition(MobileRoute.parse(URL(string:"macintoshcompanion://"+route.rawValue)!,expectedScheme:"macintoshcompanion")==(!route.requiresExplicitTap ? route:nil))
        let w=MobileRoute.parse(URL(string:"macintoshwatch://"+route.rawValue)!,expectedScheme:"macintoshwatch")
        precondition(w==(watch.contains(route) && !route.requiresExplicitTap ? route:nil))
    }
    for bad in ["https://camera","macintoshcompanion://unknown","macintoshcompanion://camera?capture=1","macintoshcompanion://photos#all","macintoshcompanion://user:pass@calendar","macintoshcompanion://calendar:8080","macintoshcompanion://bro/send","macintoshcompanion://notes/import","macintoshcompanion://video?record=1"]{
        precondition(MobileRoute.parse(URL(string:bad)!,expectedScheme:"macintoshcompanion")==nil,bad)
    }
    precondition(MobileRoute.parse(URL(string:"macintoshwatch://camera")!,expectedScheme:"macintoshwatch")==nil)
    precondition(MobileRoute.parse(URL(string:"custom://calendar")!,expectedScheme:"custom")==nil)
    let router=ModuleLaunchRouter()
    router.request(.health);router.request(.care);router.request(.chargingClock);precondition(router.pending==nil)
    router.request(.calendar);let first=router.pending!
    router.request(.pet);let second=router.pending!
    precondition(router.consume(first)==nil)
    precondition(router.consume(second) == .pet && router.pending==nil)
    precondition(router.consume(second)==nil)
    for module in MacintoshModule.allCases {
        precondition(module.route != nil)
        let intent=OpenMacintoshModuleIntent(target:module)
        _=try await intent.perform() // direct method with only local state, not OS execution
        let actual=ModuleLaunchRouter.shared.pending!
        precondition(actual.route==module.route)
        _=ModuleLaunchRouter.shared.consume(actual)
    }
    precondition(ModulePaletteItem.all.count==12 && Set(ModulePaletteItem.all.map{$0.route}).count==12)
    precondition(ModulePaletteItem.all[5].route=="timer" && ModulePaletteItem.all[5].title=="Таймер")
    precondition(ModulePaletteItem.all.allSatisfy{!["bro","health","care","chargingClock"].contains($0.route)})
    for item in ModulePaletteItem.all {
        precondition(item.rows.count==32)
        precondition(MobileRoute.parse(item.url,expectedScheme:"macintoshcompanion")?.rawValue==item.route)
    }
    print("PASS 16 in-app iPhone / 12 Watch destinations (Health/Care/Charging Clock in-app only), malformed and unsupported payloads rejected, router latest-only consumption, AppIntent direct route-only mapping, all 12 widget URLs.")
 }
}
