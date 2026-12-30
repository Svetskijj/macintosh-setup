import Foundation

enum PetHemisphere:String,Codable,CaseIterable,Identifiable {case north,south,neutral
    var id:String{rawValue}
    var label:String{switch self{case .north:"Северный календарь";case .south:"Южный календарь";case .neutral:"Без сезона"}}
}
enum PetSeason:String,Equatable {case winter,spring,summer,autumn,neutral
    static func resolve(month:Int,hemisphere:PetHemisphere)->Self{
        guard (1...12).contains(month),hemisphere != .neutral else{return .neutral}
        let m=hemisphere == .south ? ((month+5)%12)+1:month
        switch m{case 12,1,2:return .winter;case 3...5:return .spring;case 6...8:return .summer;default:return .autumn}
    }
}
enum PetWeatherMode:String,Codable,CaseIterable,Identifiable{case calendar,manual,forecast
    var id:String{rawValue}
    var label:String{switch self{case .calendar:"Календарный образ";case .manual:"Ручной выбор";case .forecast:"Выбранный прогноз"}}
}
enum PetWeatherCondition:String,Codable,CaseIterable,Identifiable{case clear,cloudy,rain,snow,storm,fog
    var id:String{rawValue}
    var label:String{switch self{case .clear:"Ясно";case .cloudy:"Облачно";case .rain:"Дождь";case .snow:"Снег";case .storm:"Гроза";case .fog:"Туман"}}
    static func wmo(_ code:Int)->Self?{
        switch code{
        case 0:return .clear
        case 1,2,3:return .cloudy
        case 45,48:return .fog
        case 51,53,55,56,57,61,63,65,66,67,80,81,82:return .rain
        case 71,73,75,77,85,86:return .snow
        case 95,96,99:return .storm
        default:return nil
        }
    }
}
enum PetTemperature:String,Codable,CaseIterable,Identifiable{case cold,mild,hot
    var id:String{rawValue};var label:String{switch self{case .cold:"Холодно";case .mild:"Умеренно";case .hot:"Жарко"}}
    static func band(_ c:Double)->Self?{
        guard c.isFinite,(-100...70).contains(c) else{return nil}
        return c<5 ? .cold:c>=27 ? .hot:.mild
    }
}
enum PetLocalBrightness:String,Codable,CaseIterable,Identifiable{case dim,normal,bright
    var id:String{rawValue};var label:String{switch self{case .dim:"Тусклее";case .normal:"Обычная";case .bright:"Ярче"}}
    var value:Double{switch self{case .dim:-0.10;case .normal:0;case .bright:0.10}}
}
struct PetTheme:Codable,Equatable{
    var enabled=true
    var hemisphere:PetHemisphere = .north // calendar convention, not a location claim
    var mode:PetWeatherMode = .calendar
    var manualCondition:PetWeatherCondition = .cloudy
    var manualTemperature:PetTemperature = .mild
    var snow=false
    var holidays=false // decorative animation separately opt-in
    var brightness:PetLocalBrightness = .normal
}
struct WeatherCity:Codable,Equatable,Identifiable {
    let id:Int,name:String,latitude:Double,longitude:Double,country:String?,admin1:String?
    var valid:Bool{id>0 && Self.validText(name,max:80) && latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude) && (-180...180).contains(longitude) &&
        (country.map{Self.validText($0,max:80)} ?? true) && (admin1.map{Self.validText($0,max:80)} ?? true)}
    var label:String{[name,admin1,country].compactMap{$0}.joined(separator:", ")}
    static func validText(_ s:String,max:Int)->Bool{
        return s.count<=max && s.utf8.count<=max*4 && !s.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty &&
            s.unicodeScalars.allSatisfy{!CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .format}
    }
}
struct PetForecast:Codable,Equatable{
    let cityID:Int;let temperatureC:Double;let condition:PetWeatherCondition
    let modelTime:String;let fetchedAt:Date
    var valid:Bool{cityID>0 && PetTemperature.band(temperatureC) != nil && WeatherCity.validText(modelTime,max:40) && fetchedAt.timeIntervalSinceReferenceDate.isFinite}
    func fresh(at now:Date,city:WeatherCity?)->Bool{
        let age=now.timeIntervalSince(fetchedAt)
        return valid && city?.id==cityID && age.isFinite && (0...3*3600).contains(age)
    }
}
enum PetReminderDelay:Int,CaseIterable,Identifiable {case five=5,fifteen=15,thirty=30,sixty=60
    var id:Int{rawValue};var label:String{"Через \(rawValue) мин"}
}
struct PetOwnReminder:Codable,Equatable{
    let id:UUID;let deadline:Date
    var valid:Bool{deadline.timeIntervalSinceReferenceDate.isFinite}
    static func make(delay:PetReminderDelay,now:Date)->Self?{
        guard now.timeIntervalSinceReferenceDate.isFinite else{return nil}
        return .init(id:UUID(),deadline:now.addingTimeInterval(Double(delay.rawValue*60)))
    }
    func due(at now:Date,visible:Bool,enabled:Bool)->Bool{valid && visible && enabled && now>=deadline}
}
struct SeasonalPreferences:Codable,Equatable{
    var schemaVersion=1
    var theme=PetTheme()
    var providerOptIn=false
    var city:WeatherCity?
    var forecast:PetForecast?
    var musicReactions=true // preserves pre-existing explicitly enabled Music behavior
    var playbackSway=true // playback-state artistic motion, not beat/BPM
    var ownEventReactions=true // existing own timer/game event behavior
    var reminder:PetOwnReminder?
    var valid:Bool{
        schemaVersion==1 && (city?.valid ?? true) && (forecast?.valid ?? true) && (reminder?.valid ?? true) &&
            (forecast==nil || forecast?.cityID==city?.id)
    }
    static func decode(_ data:Data?)->Self{
        guard let data,!data.isEmpty,data.count<=16_384,let value=try? JSONDecoder().decode(Self.self,from:data),value.valid else{return .init()}
        return value
    }
}
enum PetAccessory:String,Equatable {case none,winter,rain,warmth,spring,autumn
    var label:String{switch self{case .none:"Без аксессуаров";case .winter:"Шапка и шарф";case .rain:"Пиксельный зонт";case .warmth:"Солнечный образ";case .spring:"Весенний цветок";case .autumn:"Осенний лист"}}
}
struct SeasonalVisual:Equatable{
    let accessory:PetAccessory;let snow:Bool;let brightness:PetLocalBrightness;let source:String
    static let neutral=Self(accessory:.none,snow:false,brightness:.normal,source:"Календарь выключен")
}
enum SeasonalPolicy{
    static func visual(_ settings:SeasonalPreferences,at now:Date,calendar:Calendar)->SeasonalVisual{
        let theme=settings.theme
        guard theme.enabled else{return .init(accessory:.none,snow:false,brightness:theme.brightness,source:"Образ выключен")}
        let season=PetSeason.resolve(month:calendar.component(.month,from:now),hemisphere:theme.hemisphere)
        var weather:PetWeatherCondition?,temp:PetTemperature?
        var source="Календарный образ, не прогноз"
        switch theme.mode{
        case .calendar:break
        case .manual:weather=theme.manualCondition;temp=theme.manualTemperature;source="Ручной образ, не прогноз"
        case .forecast:
            if settings.providerOptIn,let forecast=settings.forecast,forecast.fresh(at:now,city:settings.city){
                weather=forecast.condition;temp=PetTemperature.band(forecast.temperatureC);source="Open-Meteo · модель текущей погоды"
            }else{source="Погода не обновлена; календарный образ"}
        }
        let accessory:PetAccessory
        if weather == .rain || weather == .storm{accessory = .rain}
        else if weather == .snow || temp == .cold{accessory = .winter}
        else if temp == .hot{accessory = .warmth}
        else if weather != nil && temp == .mild && season == .winter {accessory = .none}
        else {switch season{case .winter:accessory = .winter;case .spring:accessory = .spring;case .summer:accessory = .warmth;case .autumn:accessory = .autumn;case .neutral:accessory = .none}}
        return .init(accessory:accessory,snow:theme.snow && (weather == .snow || (weather==nil && season == .winter)),brightness:theme.brightness,source:source)
    }
}
enum PetHoliday:String,Equatable {case newYearEve,newYear,valentine,halloween
    var fireworks:Bool{self == .newYear || self == .newYearEve}
    var label:String{switch self{case .newYearEve:"Канун Нового года";case .newYear:"Новый год";case .valentine:"14 февраля";case .halloween:"Хэллоуин"}}
    static func at(_ now:Date,calendar:Calendar)->Self?{
        let c=calendar.dateComponents([.month,.day],from:now)
        switch(c.month,c.day){case (12,31):return .newYearEve;case (1,1):return .newYear;case (2,14):return .valentine;case (10,31):return .halloween;default:return nil}
    }
}
enum SeasonalSurface:String,Equatable{case desktop,dashboard}
struct HolidayPulse:Equatable{
    let holiday:PetHoliday;let surface:SeasonalSurface;let started:Date;let startedUptime:Double;let animated:Bool
    static let duration:TimeInterval=2.2
    func progress(uptime:Double)->Double{
        guard uptime.isFinite,uptime>=startedUptime else{return 1}
        return max(0,min(1,(uptime-startedUptime)/Self.duration))
    }
}
struct HolidayDayGate{
    private(set) var seen:[String]
    init(seen:[String]=[]){self.seen=Array(seen.filter{Self.validDay($0)}.suffix(64))}
    static func day(_ date:Date,calendar:Calendar)->String{
        let c=calendar.dateComponents([.year,.month,.day],from:date)
        return String(format:"%04d-%02d-%02d",c.year ?? 0,c.month ?? 0,c.day ?? 0)
    }
    static func validDay(_ s:String)->Bool{s.count==10 && s.utf8.enumerated().allSatisfy{i,c in (i==4 || i==7) ? c==45:(48...57).contains(c)}}
    mutating func begin(now:Date,calendar:Calendar,surface:SeasonalSurface?,enabled:Bool,eligible:Bool,reduceMotion:Bool,uptime:Double=ProcessInfo.processInfo.systemUptime)->HolidayPulse?{
        guard enabled,eligible,uptime.isFinite,uptime>=0,let surface,let holiday=PetHoliday.at(now,calendar:calendar) else{return nil}
        let key=Self.day(now,calendar:calendar)
        guard !seen.contains(key) else{return nil}
        seen.append(key);if seen.count>64{seen.removeFirst(seen.count-64)}
        return .init(holiday:holiday,surface:surface,started:now,startedUptime:uptime,animated:!reduceMotion)
    }
}
enum OpenMeteoPolicy{
    static let maxBytes=96_000
    static func searchURL(_ raw:String)->URL?{
        let q=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard q.count>=2,WeatherCity.validText(q,max:80) else{return nil}
        var c=URLComponents();c.scheme="https";c.host="geocoding-api.open-meteo.com";c.path="/v1/search"
        c.queryItems=[.init(name:"name",value:q),.init(name:"count",value:"5"),.init(name:"language",value:"ru"),.init(name:"format",value:"json")]
        return c.url
    }
    static func forecastURL(city:WeatherCity)->URL?{
        guard city.valid else{return nil}
        var c=URLComponents();c.scheme="https";c.host="api.open-meteo.com";c.path="/v1/forecast"
        c.queryItems=[.init(name:"latitude",value:String(city.latitude)),.init(name:"longitude",value:String(city.longitude)),.init(name:"current",value:"temperature_2m,weather_code"),.init(name:"temperature_unit",value:"celsius"),.init(name:"timezone",value:"auto")]
        return c.url
    }
    static func allowed(_ url:URL)->Bool{
        guard let c=URLComponents(url:url,resolvingAgainstBaseURL:false),c.scheme=="https",c.user==nil,c.password==nil,c.port==nil,c.fragment==nil else{return false}
        return (c.host=="geocoding-api.open-meteo.com" && c.path=="/v1/search") || (c.host=="api.open-meteo.com" && c.path=="/v1/forecast")
    }
    private struct Search:Decodable{let results:[WeatherCity]?;let error:Bool?}
    static func cities(_ data:Data)throws->[WeatherCity]{
        guard data.count<=maxBytes else{throw WeatherError.invalid}
        let result=try JSONDecoder().decode(Search.self,from:data)
        guard result.error != true else{throw WeatherError.invalid}
        let all=result.results ?? []
        guard all.count<=5,all.allSatisfy(\.valid),Set(all.map(\.id)).count==all.count else{throw WeatherError.invalid}
        return all
    }
    private struct CurrentResponse:Decodable{
        struct Current:Decodable{let temperature_2m:Double;let weather_code:Int;let time:String}
        struct Units:Decodable{let temperature_2m:String;let weather_code:String}
        let current:Current;let current_units:Units
    }
    static func forecast(_ data:Data,city:WeatherCity,now:Date)throws->PetForecast{
        guard city.valid,data.count<=maxBytes else{throw WeatherError.invalid}
        let response=try JSONDecoder().decode(CurrentResponse.self,from:data)
        guard response.current_units.temperature_2m=="°C",let cond=PetWeatherCondition.wmo(response.current.weather_code) else{throw WeatherError.invalid}
        let result=PetForecast(cityID:city.id,temperatureC:response.current.temperature_2m,condition:cond,modelTime:response.current.time,fetchedAt:now)
        guard result.valid else{throw WeatherError.invalid};return result
    }
}
enum WeatherError:Error {case invalid,network,notApproved}


// Original bounded monochrome particle layout; no global window or flashing.
struct HolidayParticle:Equatable{let x:Double,y:Double,size:Double,opacity:Double}
enum HolidayParticlePolicy{
    static func positions(progress:Double,width:Double,height:Double,fireworks:Bool)->[HolidayParticle]{
        guard progress.isFinite,(0..<1).contains(progress),width.isFinite,height.isFinite,width>=16,height>=16 else{return []}
        return (0..<12).map{i in
            let originX=(i>=6 ? 0.84:0.16)*width,originY=0.15*height
            let angle=Double(i%6)*Double.pi/3,radius=min(width,height)*0.12*progress
            let dot=Double(i%3==0 ? 2:1.5)
            let x=max(0,min(width-dot,originX+cos(angle)*radius))
            let y=max(0,min(height-dot,originY+sin(angle)*radius+(fireworks ? 0:height*0.16*progress)))
            return .init(x:x,y:y,size:dot,opacity:max(0,0.65*(1-progress)))
        }
    }
}
