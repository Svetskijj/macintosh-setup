import AppKit
import SwiftUI
import Foundation

/// Deliberate user fetch only; fixed HTTPS hosts and no redirect, cookies,
/// credentials, location APIs or background refresh. Never called on init.
private final class WeatherNoRedirect:NSObject,URLSessionTaskDelegate{
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void){completionHandler(nil)}
}
enum WeatherHTTP{
    static func get(_ url:URL)async throws->Data{
        guard OpenMeteoPolicy.allowed(url) else{throw WeatherError.invalid}
        let config=URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest=10;config.timeoutIntervalForResource=15
        config.httpShouldSetCookies=false;config.httpCookieStorage=nil;config.urlCache=nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session=URLSession(configuration:config,delegate:WeatherNoRedirect(),delegateQueue:nil)
        defer{session.invalidateAndCancel()}
        var request=URLRequest(url:url);request.httpMethod="GET";request.setValue("application/json",forHTTPHeaderField:"Accept")
        let (bytes,response)=try await session.bytes(for:request)
        guard let http=response as? HTTPURLResponse,(200...299).contains(http.statusCode),
              let actual=http.url,actual==url,OpenMeteoPolicy.allowed(actual),
              response.expectedContentLength<=Int64(OpenMeteoPolicy.maxBytes) else{throw WeatherError.network}
        var data=Data();data.reserveCapacity(4096)
        for try await byte in bytes{
            try Task.checkCancellation()
            guard data.count<OpenMeteoPolicy.maxBytes else{throw WeatherError.invalid}
            data.append(byte)
        }
        return data
    }
}
final class SeasonalController:ObservableObject{
    @Published private(set) var settings:SeasonalPreferences
    @Published private(set) var visual:SeasonalVisual = .neutral
    @Published private(set) var pulse:HolidayPulse?
    @Published private(set) var cities:[WeatherCity]=[]
    @Published private(set) var busy=false
    @Published private(set) var status=""
    @Published private(set) var canUndo=false
    private var previousTheme:PetTheme?
    private var gate:HolidayDayGate
    private let prefs:UserDefaults?
    private var request:Task<Void,Never>?
    private var requestToken=0
    var reminderDue:()->Void={}
    private var context:(now:Date,surface:SeasonalSurface?,eligible:Bool,reduceMotion:Bool)=(.distantPast,nil,false,false)
    private var calendar:Calendar{
        var c=Calendar(identifier:.gregorian);c.timeZone = .current;return c
    }
    init(preferences:UserDefaults?){
        prefs=preferences
        settings=SeasonalPreferences.decode(preferences?.data(forKey:"petSeasonalV1"))
        gate=HolidayDayGate(seen:preferences?.stringArray(forKey:"petHolidaySeenV1") ?? [])
        visual=SeasonalPolicy.visual(settings,at:Date(),calendar:calendar)
    }
    deinit{request?.cancel()}
    private func persist(){
        if settings.valid,let data=try? JSONEncoder().encode(settings),data.count<=16_384{
            prefs?.set(data,forKey:"petSeasonalV1")
        }
    }
    private func reapply(){refresh(now:context.now == .distantPast ? Date():context.now,surface:context.surface,eligible:context.eligible,reduceMotion:context.reduceMotion)}
    func theme(_ change:(inout PetTheme)->Void){
        var next=settings.theme;change(&next)
        guard next != settings.theme else{return}
        previousTheme=settings.theme;canUndo=true
        if next.mode != .forecast || !next.enabled{cancelNetwork();cities=[]}
        settings.theme=next;persist();reapply()
    }
    func undo(){
        guard let previous=previousTheme else{return}
        let old=settings.theme
        if previous.mode != .forecast || !previous.enabled{cancelNetwork();cities=[]}
        settings.theme=previous;previousTheme=old
        persist();reapply()
    }
    func updateReactions(music:Bool?=nil,sway:Bool?=nil,own:Bool?=nil){
        if let music{settings.musicReactions=music}
        if let sway{settings.playbackSway=sway}
        if let own{settings.ownEventReactions=own}
        persist()
    }
    func scheduleReminder(_ delay:PetReminderDelay,now:Date=Date()){
        guard settings.ownEventReactions,settings.reminder==nil,let reminder=PetOwnReminder.make(delay:delay,now:now) else{return}
        settings.reminder=reminder;persist()
    }
    func cancelReminder(){settings.reminder=nil;persist()}
    func refresh(now:Date,surface:SeasonalSurface?,eligible:Bool,reduceMotion:Bool){
        context=(now,surface,eligible,reduceMotion)
        let next=SeasonalPolicy.visual(settings,at:now,calendar:calendar)
        if visual != next{visual=next}
        if let reminder=settings.reminder,reminder.due(at:now,visible:surface != nil && eligible,enabled:settings.ownEventReactions){
            // Consume before local event; no system notification, scheduling permission, or background alarm.
            settings.reminder=nil;persist();pulse=nil;reminderDue();return
        }
        let uptime=ProcessInfo.processInfo.systemUptime
        if let current=pulse,current.progress(uptime:uptime)>=1 || !eligible || current.surface != surface || !settings.theme.holidays || !settings.theme.enabled{pulse=nil}
        if pulse==nil,let next=gate.begin(now:now,calendar:calendar,surface:surface,enabled:settings.theme.enabled && settings.theme.holidays,eligible:eligible,reduceMotion:reduceMotion,uptime:uptime){
            // Consumed only on actual eligible visible presentation; no hidden launch effects.
            prefs?.set(gate.seen,forKey:"petHolidaySeenV1");pulse=next
        }
    }
    func setProvider(_ enabled:Bool){
        if settings.providerOptIn != enabled{
            cancelNetwork();settings.providerOptIn=enabled
            if !enabled{cities=[];status="Запросы отключены. Сохранённый город можно очистить отдельно."}
            persist();reapply()
        }
    }
    func chooseCity(_ city:WeatherCity){
        guard settings.providerOptIn,city.valid,cities.contains(city) else{return}
        cancelNetwork()
        if settings.city?.id != city.id{settings.forecast=nil}
        settings.city=city;cities=[]
        status="Город выбран. Прогноз только по отдельной кнопке.";persist();reapply()
    }
    func clearWeather(){
        cancelNetwork();settings.city=nil;settings.forecast=nil;cities=[];status="Локальный город и прогноз удалены.";persist();reapply()
    }
    func cancelNetwork(){
        guard request != nil || busy else{return}
        requestToken &+= 1;request?.cancel();request=nil;if busy{busy=false}
    }
    @MainActor func search(_ raw:String){
        guard settings.providerOptIn,let url=OpenMeteoPolicy.searchURL(raw) else{status="Введите название города и включите провайдера.";return}
        cancelNetwork();requestToken &+= 1;let token=requestToken;busy=true;cities=[];status="Поиск по вашему запросу…"
        request=Task{[weak self] in
            do{
                let data=try await WeatherHTTP.get(url);let results=try OpenMeteoPolicy.cities(data)
                guard let self,!Task.isCancelled,self.requestToken==token,self.settings.providerOptIn else{return}
                self.request=nil;self.cities=results;self.busy=false;self.status=results.isEmpty ? "Город не найден.":"Выберите точный город."
            }catch{
                guard let self,!Task.isCancelled,self.requestToken==token else{return}
                self.request=nil;self.busy=false;self.status="Поиск недоступен. Можно выбрать ручной образ."
            }
        }
    }
    @MainActor func fetch(){
        guard settings.providerOptIn,let city=settings.city,let url=OpenMeteoPolicy.forecastURL(city:city) else{status="Сначала выберите город.";return}
        cancelNetwork();requestToken &+= 1;let token=requestToken;busy=true;status="Получаю модель текущей погоды…"
        request=Task{[weak self] in
            do{
                let data=try await WeatherHTTP.get(url);let forecast=try OpenMeteoPolicy.forecast(data,city:city,now:Date())
                guard let self,!Task.isCancelled,self.requestToken==token,self.settings.providerOptIn,self.settings.city?.id==city.id else{return}
                self.request=nil;self.settings.forecast=forecast;self.busy=false;self.status="Прогноз сохранён локально.";self.persist();self.reapply()
            }catch{
                guard let self,!Task.isCancelled,self.requestToken==token else{return}
                self.request=nil;self.busy=false;self.status="Прогноз недоступен. Календарный или ручной образ остаётся доступен."
            }
        }
    }
}
struct SeasonalPixelGlyph:View{
    enum Kind {case hat,scarf,umbrella,sun,flower,leaf,snow,star}
    let kind:Kind
    private var rows:[String]{
        switch kind{
        case .hat:return ["...##...","..####..","..####..",".######.","########","...##...","........","........"]
        case .scarf:return ["........","..#####.","..#.#.#.","..#####.",".....##.",".....##.",".....#..",".....#.."]
        case .umbrella:return ["...##...",".######.","########","#.#..#.#","...#....","...#....","...#.#..","...###.."]
        case .sun:return ["#..##..#",".#....#.","..####..","..####..","..####..","..####..",".#....#.","#..##..#"]
        case .flower:return ["...##...","..####..","##.##.##","########","...##...","...#.#..","...##...","...#...."]
        case .leaf:return [".....###","...#####","..######",".######.","#####...","###.....",".##.....","##......"]
        case .snow:return ["#..##..#",".#.##.#.","..####..","########","########","..####..",".#.##.#.","#..##..#"]
        case .star:return ["...##...","...##...",".######.","########",".######.","...##...","...##...","........"]
        }
    }
    var body:some View{
        Canvas{context,size in
            let cell=floor(min(size.width,size.height)/8)
            guard cell>=1 else{return}
            let x=(size.width-8*cell)/2,y=(size.height-8*cell)/2
            for (row,line) in rows.enumerated(){for(col,bit) in line.enumerated() where bit=="#"{
                context.fill(Path(CGRect(x:x+CGFloat(col)*cell,y:y+CGFloat(row)*cell,width:cell,height:cell)),with:.color(Color(white:0.91,opacity:0.9)))
            }}
        }.accessibilityHidden(true)
    }
}
struct SeasonalOverlay:View{
    @ObservedObject var controller:SeasonalController
    let surface:SeasonalSurface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body:some View{
        GeometryReader{proxy in
            let w=proxy.size.width,h=proxy.size.height
            let s=max(8,min(24,floor(min(w,h)*0.20)))
            ZStack{
                switch controller.visual.accessory{
                case .none:EmptyView()
                case .winter:
                    glyph(.hat,x:s*0.55,y:s*0.56,size:s)
                    glyph(.scarf,x:w-s*0.55,y:h*0.58,size:s*0.87)
                case .rain:glyph(.umbrella,x:s*0.55,y:s*0.6,size:s)
                case .warmth:glyph(.sun,x:w-s*0.55,y:s*0.56,size:s)
                case .spring:glyph(.flower,x:w-s*0.55,y:s*0.56,size:s)
                case .autumn:glyph(.leaf,x:s*0.55,y:s*0.56,size:s)
                }
                if controller.visual.snow{
                    glyph(.snow,x:w-s*0.54,y:h*0.23,size:max(8,s*0.55))
                    glyph(.snow,x:s*0.54,y:h*0.49,size:max(8,s*0.50))
                    glyph(.snow,x:w-s*0.54,y:h*0.78,size:max(8,s*0.45))
                }
                if let pulse=controller.pulse,pulse.surface==surface{
                    if reduceMotion || !pulse.animated{
                        glyph(.star,x:w-s*0.55,y:s*0.65,size:s)
                    }else{
                        TimelineView(.periodic(from:.now,by:1.0/24.0)){_ in
                            particles(pulse:pulse,uptime:ProcessInfo.processInfo.systemUptime)
                        }
                    }
                }
            }.frame(width:w,height:h)
        }.clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
    private func glyph(_ kind:SeasonalPixelGlyph.Kind,x:CGFloat,y:CGFloat,size:CGFloat)->some View{
        SeasonalPixelGlyph(kind:kind).frame(width:size,height:size).position(x:x,y:y)
    }
    private func particles(pulse:HolidayPulse,uptime:Double)->some View{
        Canvas{context,size in
            for dot in HolidayParticlePolicy.positions(progress:pulse.progress(uptime:uptime),width:Double(size.width),height:Double(size.height),fireworks:pulse.holiday.fireworks){
                context.fill(Path(CGRect(x:dot.x,y:dot.y,width:dot.size,height:dot.size)),with:.color(Color(white:0.9,opacity:dot.opacity)))
            }
        }
    }
}
struct SeasonalSettingsView:View{
    @ObservedObject var controller:SeasonalController
    let brightnessChanged:(PetLocalBrightness,PetLocalBrightness)->Void
    @State private var expanded=false
    @State private var query=""
    private enum Confirmation {case search(String),fetch,clear}
    @State private var confirmation:Confirmation?
    @State private var showConfirmation=false
    @State private var reminderDelay=PetReminderDelay.fifteen
    private var theme:PetTheme{controller.settings.theme}
    var body:some View{
        DisclosureGroup("Образ, погода и реакции",isExpanded:$expanded){
            VStack(alignment:.leading,spacing:7){
                Toggle("Сезонные аксессуары",isOn:Binding(get:{theme.enabled},set:{v in controller.theme{$0.enabled=v}}))
                if theme.enabled{
                    Picker("Календарь",selection:Binding(get:{theme.hemisphere},set:{v in controller.theme{$0.hemisphere=v}})){
                        ForEach(PetHemisphere.allCases){v in Text(v.label).tag(v)}
                    }
                    Picker("Источник образа",selection:Binding(get:{theme.mode},set:{v in controller.theme{$0.mode=v}})){
                        ForEach(PetWeatherMode.allCases){v in Text(v.label).tag(v)}
                    }
                    Text("Полушарие — выбранный календарь, не определение местоположения.").font(.caption2).foregroundStyle(.secondary)
                    if theme.mode == .manual{
                        Picker("Погода",selection:Binding(get:{theme.manualCondition},set:{v in controller.theme{$0.manualCondition=v}})){
                            ForEach(PetWeatherCondition.allCases){v in Text(v.label).tag(v)}
                        }
                        Picker("Температура",selection:Binding(get:{theme.manualTemperature},set:{v in controller.theme{$0.manualTemperature=v}})){
                            ForEach(PetTemperature.allCases){v in Text(v.label).tag(v)}
                        }
                    }
                    if theme.mode == .forecast{weatherControls}
                    Text(controller.visual.accessory.label+" · "+controller.visual.source).font(.caption2).foregroundStyle(.secondary)
                    Toggle("Тихие снежинки рядом с питомцем",isOn:Binding(get:{theme.snow},set:{v in controller.theme{$0.snow=v}}))
                    Toggle("Праздничный эффект один раз в день",isOn:Binding(get:{theme.holidays},set:{v in controller.theme{$0.holidays=v}}))
                    Text("Только локальная видимая область, без звука и вспышек; сон, Фокус и движение имеют приоритет.").font(.caption2).foregroundStyle(.secondary)
                }
                Picker("Яркость образа",selection:Binding(get:{theme.brightness},set:{value in
                    let previous=theme.brightness;controller.theme{$0.brightness=value};brightnessChanged(previous,value)
                })){ForEach(PetLocalBrightness.allCases){v in Text(v.label).tag(v)}}
                Text("Только визуал питомца; аппаратная яркость экрана здесь не считывается.").font(.caption2).foregroundStyle(.secondary)
                Button("Предыдущий образ"){let previous=theme.brightness;controller.undo();brightnessChanged(previous,controller.settings.theme.brightness)}.disabled(!controller.canUndo)
                Toggle("Реакции Музыки",isOn:Binding(get:{controller.settings.musicReactions},set:{controller.updateReactions(music:$0)}))
                Toggle("Пульсация воспроизведения (не BPM)",isOn:Binding(get:{controller.settings.playbackSway},set:{controller.updateReactions(sway:$0)}))
                Toggle("Реакции своих событий",isOn:Binding(get:{controller.settings.ownEventReactions},set:{controller.updateReactions(own:$0)}))
                if controller.settings.ownEventReactions{
                    if let reminder=controller.settings.reminder{
                        Text("Напомнить: "+reminder.deadline.formatted(date:.abbreviated,time:.shortened)).font(.caption2)
                        Button("Отменить напоминание"){controller.cancelReminder()}
                    }else{
                        Picker("Своё напоминание",selection:$reminderDelay){ForEach(PetReminderDelay.allCases){delay in Text(delay.label).tag(delay)}}
                        Button("Поставить напоминание питомца"){controller.scheduleReminder(reminderDelay)}
                    }
                    Text("Один локальный сигнал при следующем видимом спокойном состоянии. Не будильник и не системные Напоминания.").font(.caption2).foregroundStyle(.secondary)
                }else if controller.settings.reminder != nil{Button("Отменить своё напоминание"){controller.cancelReminder()}}
                Text("Музыка только при прежнем отдельном разрешении. Нет микрофона, анализа ритма, чужих сообщений или системных напоминаний.").font(.caption2).foregroundStyle(.secondary)
            }.font(.system(size:11,design:.monospaced)).toggleStyle(.switch).controlSize(.small).padding(.top,5)
        }.onChange(of:expanded){value in if !value{controller.cancelNetwork()}}
         .onDisappear{controller.cancelNetwork()}
    }
    private var weatherControls:some View{
        VStack(alignment:.leading,spacing:6){
            Toggle("Open-Meteo (личное некоммерческое использование)",isOn:Binding(get:{controller.settings.providerOptIn},set:{controller.setProvider($0)}))
            Text("Без автоматического обновления, аккаунта или геолокации. Название города/координаты передаются только по подтверждённым кнопкам.").font(.caption2).foregroundStyle(.secondary)
            Link("Условия Open-Meteo",destination:URL(string:"https://open-meteo.com/en/terms")!).font(.caption2)
            if controller.settings.providerOptIn{
                TextField("Город",text:$query).onChange(of:query){v in if v.count>80{query=String(v.prefix(80))}}
                Button("Найти город"){confirmation = .search(query);showConfirmation=true}.disabled(controller.busy || OpenMeteoPolicy.searchURL(query)==nil)
                ForEach(controller.cities){city in Button(city.label){controller.chooseCity(city)}.buttonStyle(.bordered)}
                if let city=controller.settings.city{
                    Text("Выбран: "+city.label).font(.caption2)
                    Button("Получить прогноз"){confirmation = .fetch;showConfirmation=true}.disabled(controller.busy)
                    if let weather=controller.settings.forecast{
                        Text(weather.condition.label+" · "+String(format:"%.1f °C",weather.temperatureC)).font(.caption2)
                        Text("Обновлено: "+weather.fetchedAt.formatted(date:.abbreviated,time:.shortened)+" · "+(weather.fresh(at:Date(),city:city) ? "свежий снимок":"устарело")).font(.caption2).foregroundStyle(.secondary)
                        Link("Данные: Open-Meteo · CC BY 4.0",destination:URL(string:"https://open-meteo.com/")!).font(.caption2)
                    }
                }
            }
            if controller.settings.city != nil{Button("Очистить город и прогноз",role:.destructive){confirmation = .clear;showConfirmation=true}}
            if controller.busy{ProgressView().controlSize(.small).accessibilityLabel("Подождите")}
            if !controller.status.isEmpty{Text(controller.status).font(.caption2)}
        }
        .onDisappear{controller.cancelNetwork()}
        .confirmationDialog(confirmationTitle,isPresented:$showConfirmation,titleVisibility:.visible){
            switch confirmation{
            case .search(let value):Button("Найти"){controller.search(value);confirmation=nil}
            case .fetch:Button("Получить прогноз"){controller.fetch();confirmation=nil}
            case .clear:Button("Очистить",role:.destructive){controller.clearWeather();confirmation=nil}
            case nil:EmptyView()
            }
            Button("Отмена",role:.cancel){confirmation=nil}
        }message:{Text(confirmationMessage)}
    }
    private var confirmationTitle:String{
        switch confirmation{case .search:return "Передать название города Open-Meteo?";case .fetch:return "Передать координаты выбранного города?";case .clear:return "Удалить локальный выбор погоды?";case nil:return ""}
    }
    private var confirmationMessage:String{
        switch confirmation{
        case .search:return "Только введённое название; без определения вашего местоположения."
        case .fetch:return "Open-Meteo получит координаты выбранного города. Нет автоматического обновления."
        case .clear:return "Удаляются только город и сохранённый прогноз в этом приложении."
        case nil:return ""
        }

    }
}
