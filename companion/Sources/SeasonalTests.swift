import AppKit
import SwiftUI
import Foundation

func seasonalSelfTest()->Bool{
    func check(_ condition:@autoclosure ()->Bool,_ name:String)->Bool{
        if !condition(){print("FAIL seasonal: "+name);return false};return true
    }
    var utc=Calendar(identifier:.gregorian);utc.timeZone=TimeZone(secondsFromGMT:0)!
    func date(_ year:Int,_ month:Int,_ day:Int,_ hour:Int=12,calendar:Calendar=utc)->Date{
        calendar.date(from:DateComponents(year:year,month:month,day:day,hour:hour))!
    }
    let january=date(2027,1,1),december=date(2026,12,31)
    guard check(PetSeason.resolve(month:1,hemisphere:.north) == .winter,"north winter"),
          check(PetSeason.resolve(month:4,hemisphere:.north) == .spring,"north spring"),
          check(PetSeason.resolve(month:7,hemisphere:.north) == .summer,"north summer"),
          check(PetSeason.resolve(month:10,hemisphere:.north) == .autumn,"north autumn"),
          check(PetSeason.resolve(month:1,hemisphere:.south) == .summer,"south summer"),
          check(PetSeason.resolve(month:7,hemisphere:.south) == .winter,"south winter"),
          check(PetSeason.resolve(month:4,hemisphere:.neutral) == .neutral,"neutral"),
          check(PetSeason.resolve(month:13,hemisphere:.north) == .neutral,"invalid month") else{return false}
    var pref=SeasonalPreferences()
    guard check(!pref.providerOptIn && !pref.theme.holidays && !pref.theme.snow,"safe defaults"),
          check(SeasonalPolicy.visual(pref,at:january,calendar:utc).accessory == .winter,"calendar fallback") else{return false}
    pref.theme.mode = .manual;pref.theme.manualCondition = .rain;pref.theme.manualTemperature = .cold;pref.theme.snow=true
    guard check(SeasonalPolicy.visual(pref,at:january,calendar:utc).accessory == .rain,"rain priority"),
          check(!SeasonalPolicy.visual(pref,at:january,calendar:utc).snow,"rain not snow") else{return false}
    pref.theme.manualCondition = .snow
    guard check(SeasonalPolicy.visual(pref,at:january,calendar:utc).snow,"optional snow"),
          check(PetWeatherCondition.wmo(95) == .storm && PetWeatherCondition.wmo(77) == .snow && PetWeatherCondition.wmo(999)==nil,"WMO mapping"),
          check(PetTemperature.band(.nan)==nil && PetTemperature.band(-5) == .cold && PetTemperature.band(30) == .hot,"bands") else{return false}
    let city=WeatherCity(id:12,name:"Sample City",latitude:40,longitude:-70,country:"Example",admin1:nil)
    guard check(city.valid,"valid synthetic city"),
          check(!WeatherCity(id:1,name:"X",latitude:91,longitude:0,country:nil,admin1:nil).valid,"invalid coordinates"),
          check(OpenMeteoPolicy.searchURL("Sample & test")?.host=="geocoding-api.open-meteo.com","fixed city host"),
          check(URLComponents(url:OpenMeteoPolicy.searchURL("Sample & test")!,resolvingAgainstBaseURL:false)?.queryItems?.first?.value=="Sample & test","encoded query"),
          check(OpenMeteoPolicy.forecastURL(city:city)?.host=="api.open-meteo.com","fixed forecast host"),
          check(!OpenMeteoPolicy.allowed(URL(string:"https://api.open-meteo.com.evil.invalid/v1/forecast")!),"reject other host"),
          check(!OpenMeteoPolicy.allowed(URL(string:"http://api.open-meteo.com/v1/forecast")!),"reject http"),
          check(!OpenMeteoPolicy.allowed(URL(string:"https://user:pass@api.open-meteo.com/v1/forecast")!),"reject credentials"),
          check(OpenMeteoPolicy.searchURL("bad\nname")==nil,"reject controls") else{return false}
    let citiesJSON=Data(#"{"results":[{"id":12,"name":"Sample City","latitude":40,"longitude":-70,"country":"Example"}]}"#.utf8)
    let forecastJSON=Data(#"{"current":{"temperature_2m":31.0,"weather_code":0,"time":"2027-01-01T12:00"},"current_units":{"temperature_2m":"°C","weather_code":"wmo code"}}"#.utf8)
    guard let cities=try? OpenMeteoPolicy.cities(citiesJSON),let forecast=try? OpenMeteoPolicy.forecast(forecastJSON,city:city,now:january),
          check(cities==[city],"synthetic city response"),check(forecast.condition == .clear && forecast.temperatureC==31,"synthetic forecast response") else{return false}
    pref.providerOptIn=true;pref.city=city;pref.forecast=forecast;pref.theme.mode = .forecast;pref.theme.hemisphere = .north
    guard check(SeasonalPolicy.visual(pref,at:january,calendar:utc).accessory == .warmth,"fresh forecast beats season"),
          check(SeasonalPolicy.visual(pref,at:january.addingTimeInterval(10_801),calendar:utc).accessory == .winter,"stale forecast fallback"),
          check(!forecast.fresh(at:january.addingTimeInterval(-1),city:city),"future timestamp not fresh"),
          check(!forecast.fresh(at:january,city:nil),"city required"),
          check((try? OpenMeteoPolicy.forecast(Data(#"{"current":{"temperature_2m":31,"weather_code":999,"time":"x"},"current_units":{"temperature_2m":"°C","weather_code":"wmo code"}}"#.utf8),city:city,now:january))==nil,"invalid code rejection"),
          check((try? OpenMeteoPolicy.cities(Data(repeating:0,count:OpenMeteoPolicy.maxBytes+1)))==nil,"bounded response") else{return false}
    pref.providerOptIn=false
    guard check(SeasonalPolicy.visual(pref,at:january,calendar:utc).accessory == .winter,"disabled provider falls back") else{return false}
    var gate=HolidayDayGate()
    guard check(gate.begin(now:january,calendar:utc,surface:nil,enabled:true,eligible:true,reduceMotion:false,uptime:10)==nil && gate.seen.isEmpty,"hidden not consumed"),
          check(gate.begin(now:january,calendar:utc,surface:.desktop,enabled:true,eligible:false,reduceMotion:false,uptime:10)==nil,"busy not consumed"),
          check(gate.begin(now:january,calendar:utc,surface:.desktop,enabled:false,eligible:true,reduceMotion:false,uptime:10)==nil,"opt-in required"),
          let pulse=gate.begin(now:january,calendar:utc,surface:.desktop,enabled:true,eligible:true,reduceMotion:false,uptime:10),
          check(pulse.animated && pulse.holiday == .newYear,"one actual eligible pulse"),
          check(pulse.progress(uptime:10)==0 && pulse.progress(uptime:12.3)==1,"finite monotonic pulse"),
          check(gate.begin(now:january,calendar:utc,surface:.dashboard,enabled:true,eligible:true,reduceMotion:false,uptime:20)==nil,"same day single surface"),
          let staticPulse=gate.begin(now:december,calendar:utc,surface:.dashboard,enabled:true,eligible:true,reduceMotion:true,uptime:21),
          check(!staticPulse.animated && staticPulse.holiday == .newYearEve,"reduce motion static"),
          check(HolidayDayGate(seen:gate.seen).seen.count==2,"persist day ledger") else{return false}
    var west=utc;west.timeZone=TimeZone(secondsFromGMT:-8*3600)!
    let midnight=date(2027,1,1,1)
    guard check(PetHoliday.at(midnight,calendar:west) == .newYearEve && PetHoliday.at(midnight,calendar:utc) == .newYear,"local calendar/timezone"),
          check(PetHoliday.at(date(2027,3,7),calendar:utc)==nil,"ordinary day") else{return false}
    for progress in [0.0,0.2,0.6,0.99]{
        for fireworks in [false,true]{
            let particles=HolidayParticlePolicy.positions(progress:progress,width:112,height:122,fireworks:fireworks)
            guard check(particles.count==12 && particles.allSatisfy{$0.x>=0 && $0.y>=0 && $0.x+$0.size<=112 && $0.y+$0.size<=122 && (0...0.65).contains($0.opacity)},"bounded particle geometry") else{return false}
        }
    }
    guard check(HolidayParticlePolicy.positions(progress:1,width:112,height:122,fireworks:true).isEmpty,"no particles afterward") else{return false}
    let suite="seasonal.synthetic."+UUID().uuidString
    guard let prefs=UserDefaults(suiteName:suite) else{return false}
    defer{prefs.removePersistentDomain(forName:suite)}
    let controller=SeasonalController(preferences:prefs)
    controller.theme{$0.hemisphere = .south}
    guard check(controller.canUndo && controller.settings.theme.hemisphere == .south,"theme selection") else{return false}
    controller.undo();guard check(controller.settings.theme.hemisphere == .north,"undo theme") else{return false}
    controller.scheduleReminder(.five,now:january);let due=january.addingTimeInterval(300)
    var events=0
    controller.reminderDue={events+=1}
    controller.refresh(now:due,surface:nil,eligible:false,reduceMotion:false)
    guard check(events==0 && controller.settings.reminder != nil,"hidden reminder deferred") else{return false}
    controller.refresh(now:due,surface:.desktop,eligible:true,reduceMotion:false)
    controller.refresh(now:due.addingTimeInterval(1),surface:.desktop,eligible:true,reduceMotion:false)
    guard check(events==1 && controller.settings.reminder==nil,"own reminder once"),
          check(SeasonalController(preferences:prefs).settings.reminder==nil,"consumption persisted") else{return false}
    let playing=MusicReading(availability:.playing,name:"Synthetic Track",artist:"Synthetic Artist")
    let track=MusicReading(availability:.playing,name:"Another Track",artist:"Synthetic Artist")
    let paused=MusicReading(availability:.paused,name:"Synthetic Track")
    guard check(CompanionMusicTransition.event(before:paused,after:playing) == .musicPlay,"real play edge"),
          check(CompanionMusicTransition.event(before:playing,after:paused) == .musicPause,"real pause edge"),
          check(CompanionMusicTransition.event(before:playing,after:track) == .musicTrack,"real track edge"),
          check(CompanionMusicTransition.event(before:playing,after:playing)==nil,"duplicate"),
          check(CompanionMusicTransition.event(before:.init(availability:.waiting),after:playing)==nil,"no initial fake event"),
          check(CompanionMusicTransition.event(before:playing,after:.init(availability:.denied))==nil,"no denied fake event") else{return false}
    var reactions=SeasonalPreferences()
    func dashboard(_ event:CompanionReaction,visible:Bool=true,resting:Bool=false,low:Bool=false,working:Bool=false,training:Bool=false,reduce:Bool=false)->Bool{
        SeasonalReactionVisibility.dashboardPulse(event,settings:reactions,visible:visible,resting:resting,lowBattery:low,working:working,training:training,reduceMotion:reduce)
    }
    guard check(dashboard(.musicPlay),"calm dashboard feedback"),
          check(!dashboard(.musicPlay,resting:true) && !dashboard(.musicPlay,low:true) &&
                !dashboard(.musicPlay,working:true) && !dashboard(.musicPlay,training:true) &&
                !dashboard(.musicPlay,visible:false) && !dashboard(.musicPlay,reduce:true),"dashboard critical/reduce motion gate") else{return false}
    reactions.musicReactions=false;reactions.ownEventReactions=false
    guard check(!dashboard(.musicTrack) && !dashboard(.ownReminder),"dashboard opt-in gate") else{return false}
    var arbiter=CompanionReactionArbiter()
    guard check(!arbiter.accept(.musicPlay,now:1,visible:false,blocked:false),"hidden reaction rejected"),
          check(!arbiter.accept(.musicPlay,now:1,visible:true,blocked:true),"critical state rejected"),
          check(arbiter.accept(.musicPlay,now:1,visible:true,blocked:false),"play accepted"),
          check(arbiter.accept(.timerDone,now:1.1,visible:true,blocked:false),"higher priority preempts"),
          check(!arbiter.accept(.musicTrack,now:1.2,visible:true,blocked:false),"lower priority deferred"),
          check(!arbiter.accept(.musicPlay,now:2.5,visible:true,blocked:false),"music cooldown"),
          check(arbiter.accept(.musicPlay,now:4,visible:true,blocked:false),"cooldown ends") else{return false}
    print("PASS seasonal: north/south/neutral, local-date holidays once, reduced motion + bounded finite particles, manual/fresh/stale forecast, strict synthetic Open-Meteo decode/URLs/no network, undo/persistence, own deferred reminder once, Music edges and priority/cooldown.")
    return true
}
