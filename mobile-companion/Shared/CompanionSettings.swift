import SwiftUI
import Foundation
import CoreFoundation
#if os(iOS)
import UIKit
import UniformTypeIdentifiers
import AppIntents
#endif

/// Export only a fixed allowlist of ordinary visual/UI choices. Never includes
/// notes, drafts, health, camera, user data, records, timer session, routes,
/// notification permission or opt-in. Existing persisted key names preserved.
struct MacintoshPreferenceSnapshot:Codable,Equatable {
    let schemaVersion:Int
    let highContrast:Bool
    let statusStrip:Bool
    let petMotion:Bool
    let clockFormat:String
    let clockSeconds:Bool
    let petDefaultMode:String
    let petTap:String
    let homeClock:Bool
    let homeModules:Bool
    let homeShortcuts:Bool
    static let maxBytes=16_384
    static let visualDefaults=Self(schemaVersion:1,highContrast:false,statusStrip:true,petMotion:true,
        clockFormat:"system",clockSeconds:true,petDefaultMode:"automatic",petTap:"games",
        homeClock:true,homeModules:true,homeShortcuts:true)
    static let modeOptions=["automatic","work","rest","sleep"]
    static let tapOptions=["games","mode"]
    static let keyNames:Set<String>=["schemaVersion","highContrast","statusStrip","petMotion","clockFormat","clockSeconds","petDefaultMode","petTap","homeClock","homeModules","homeShortcuts"]
    static func mode(_ raw:String)->MobilePetMode {
        guard modeOptions.contains(raw) else{return .automatic}
        return MobilePetMode(rawValue:raw) ?? .automatic
    }
    static func tap(_ raw:String)->String{tapOptions.contains(raw) ? raw:"games"}
    static func clock(_ raw:String)->String{GraphiteClockFormat(rawValue:raw)?.rawValue ?? "system"}
    static func from(_ defaults:UserDefaults)->Self {
        let d=visualDefaults
        // NSNumber Bool bridging alone accepts arbitrary numbers; require actual CFBoolean.
        func flag(_ key:String,_ fallback:Bool)->Bool {
            guard let obj=defaults.object(forKey:key) as? NSNumber,
                  CFGetTypeID(obj)==CFBooleanGetTypeID() else{return fallback}
            return obj.boolValue
        }
        return Self(schemaVersion:1,
            highContrast:flag("mobileContrast",d.highContrast),
            statusStrip:flag("petShowStatusStrip",d.statusStrip),
            petMotion:flag("petMotionEnabled",d.petMotion),
            clockFormat:clock(defaults.string(forKey:"graphite-clock-format-v1") ?? d.clockFormat),
            clockSeconds:flag("graphite-clock-seconds-v1",d.clockSeconds),
            petDefaultMode:mode(defaults.string(forKey:"pet-default-mode-v1") ?? d.petDefaultMode).rawValue,
            petTap:tap(defaults.string(forKey:"pet-tap-action-v1") ?? d.petTap),
            homeClock:flag("home-clock-visible-v1",d.homeClock),
            homeModules:flag("home-modules-visible-v1",d.homeModules),
            homeShortcuts:flag("home-shortcuts-visible-v1",d.homeShortcuts))
    }
    var valid:Bool {
        schemaVersion==1 && GraphiteClockFormat(rawValue:clockFormat) != nil &&
        Self.modeOptions.contains(petDefaultMode) && Self.tapOptions.contains(petTap)
    }
    enum Problem:Error {case invalid,tooLarge}
    static func decode(_ data:Data)throws->Self {
        guard data.count>0,data.count<=maxBytes else{throw Problem.tooLarge}
        guard let json=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
            Set(json.keys)==keyNames else{throw Problem.invalid}
        let value=try JSONDecoder().decode(Self.self,from:data)
        guard value.valid else{throw Problem.invalid}
        return value
    }
    func encode()throws->Data {
        guard valid else{throw Problem.invalid}
        let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        let bytes=try encoder.encode(self)
        guard bytes.count<=Self.maxBytes else{throw Problem.tooLarge}
        return bytes
    }
    func apply(to defaults:UserDefaults)throws {
        guard valid else{throw Problem.invalid}
        // No domain wipe; exactly ten named keys are touched.
        defaults.set(highContrast,forKey:"mobileContrast")
        defaults.set(statusStrip,forKey:"petShowStatusStrip")
        defaults.set(petMotion,forKey:"petMotionEnabled")
        defaults.set(clockFormat,forKey:"graphite-clock-format-v1")
        defaults.set(clockSeconds,forKey:"graphite-clock-seconds-v1")
        defaults.set(petDefaultMode,forKey:"pet-default-mode-v1")
        defaults.set(petTap,forKey:"pet-tap-action-v1")
        defaults.set(homeClock,forKey:"home-clock-visible-v1")
        defaults.set(homeModules,forKey:"home-modules-visible-v1")
        defaults.set(homeShortcuts,forKey:"home-shortcuts-visible-v1")
    }
    var rows:[(String,String)] {
        let on:(Bool)->String={$0 ? "Да":"Нет"}
        return [("Чёрный фон",on(highContrast)),("Заряд и сеть",on(statusStrip)),("Анимация",on(petMotion)),
                ("Формат",GraphiteClockFormat(rawValue:clockFormat)?.title ?? "Система"),
                ("Секунды",on(clockSeconds)),("Режим",Self.mode(petDefaultMode).label),
                ("Касание",petTap=="mode" ? "Режим":"Игры"),("Часы на главной",on(homeClock)),
                ("Модули",on(homeModules)),("Ссылка Команды",on(homeShortcuts))]
    }
}
#if os(iOS)
struct MacintoshPreferenceDocument:FileDocument {
    static var readableContentTypes:[UTType]{[.json]}
    let snapshot:MacintoshPreferenceSnapshot
    init(_ snapshot:MacintoshPreferenceSnapshot){self.snapshot=snapshot}
    init(configuration:ReadConfiguration)throws {
        guard let data=configuration.file.regularFileContents else{throw MacintoshPreferenceSnapshot.Problem.invalid}
        snapshot=try MacintoshPreferenceSnapshot.decode(data)
    }
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper {
        FileWrapper(regularFileWithContents:try snapshot.encode())
    }
}
#endif

enum MacintoshSettingsSection:String,CaseIterable,Identifiable {
    case appearance, pet, clock, modules, alerts, privacy, diagnostics
    var id:String{rawValue}
    var title:String {
        switch self{case .appearance:"Оформление";case .pet:"Питомец";case .clock:"Часы";case .modules:"Модули и ярлыки";case .alerts:"Уведомления";case .privacy:"Данные и настройки";case .diagnostics:"О приложении"}
    }
    var symbol:String {
        switch self{case .appearance:"circle.lefthalf.filled";case .pet:"desktopcomputer";case .clock:"clock";case .modules:"square.grid.2x2";case .alerts:"bell";case .privacy:"lock.shield";case .diagnostics:"info.circle"}
    }
    var searchTerms:String {
        switch self{
        case .appearance:"фон контраст чёрный графит интерфейс тема"
        case .pet:"режим happy mac анимация движение сон отдых работа игры касание заряд батарея сеть"
        case .clock:"время часы 12 24 секунды формат дата"
        case .modules:"ярлыки команды shortcuts главный экран виджеты модули ассистент ссылка"
        case .alerts:"таймер уведомления разрешения звук apple"
        case .privacy:"данные локально конфиденциальность импорт экспорт json копия сброс записи"
        case .diagnostics:"версия accessibility доступность уменьшение движения системные настройки"
        }
    }
    func matches(_ query:String)->Bool {
        let terms=query.split(whereSeparator:{$0.isWhitespace})
        return terms.isEmpty || terms.allSatisfy{(title+" "+searchTerms).localizedCaseInsensitiveContains(String($0))}
    }
}


/// Shared graphite card used by the actual settings screen and native layout QA.
struct MacintoshSettingsCard<Content:View>:View {
    let section:MacintoshSettingsSection
    @ViewBuilder let content:()->Content
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Label(section.title.uppercased(),systemImage:section.symbol)
                .font(.custom("GraphitePixelDisplay-Regular",size:13,relativeTo:.headline))
                .lineLimit(1).minimumScaleFactor(0.6)
            Rectangle().fill(.foreground.opacity(0.25)).frame(height:1)
            content()
        }.padding(9).overlay(Rectangle().stroke(.foreground.opacity(0.28),lineWidth:1))
    }
}

/// Native app-only settings. Opening Settings reads only the app's own
/// notification permission summary; it does not prompt, fetch sensitive data,
/// or change global Apple settings.
struct CompanionSettingsView: View {
    @ObservedObject var model:TimerModel
    @AppStorage("mobileContrast") private var highContrast=false
    @AppStorage("petShowStatusStrip") private var statusStrip=true
    @AppStorage("petMotionEnabled") private var petMotion=true
    @AppStorage("pet-haptics-v1") private var petHaptics=false
    @AppStorage("graphite-clock-format-v1") private var clockFormat="system"
    @AppStorage("graphite-clock-seconds-v1") private var clockSeconds=true
    @AppStorage("pet-default-mode-v1") private var defaultMode="automatic"
    @AppStorage("pet-tap-action-v1") private var petTap="games"
    @AppStorage("home-clock-visible-v1") private var homeClock=true
    @AppStorage("home-modules-visible-v1") private var homeModules=true
    @AppStorage("home-shortcuts-visible-v1") private var homeShortcuts=true
    @AppStorage("happyMac.play.records.enabled.v1") private var recordsEnabled=false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query=""
    @State private var expanded:MacintoshSettingsSection? = .appearance
    @State private var confirmReset=false
    @State private var notice=""
    @State private var alertDetails=false
    #if os(iOS)
    @State private var exporting=false
    @State private var importing=false
    @State private var importPreview=false
    @State private var pendingImport:MacintoshPreferenceSnapshot?
    @State private var document=MacintoshPreferenceDocument(.visualDefaults)
    #endif

    private var filtered:[MacintoshSettingsSection]{MacintoshSettingsSection.allCases.filter{$0.matches(query)}}
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:9) {
                    Text("MACINTOSH").font(.custom("GraphitePixelDisplay-Regular",size:18,relativeTo:.headline))
                    Text("НАСТРОЙКИ").font(.system(.caption,design:.monospaced)).foregroundStyle(.secondary)
                    #if os(watchOS)
                    ForEach(MacintoshSettingsSection.allCases){section in
                        VStack(alignment:.leading,spacing:5){
                            Button {
                                expanded=expanded==section ? nil:section
                            } label:{HStack{
                                Label(section.title,systemImage:section.symbol).font(.caption2.weight(.semibold))
                                Spacer(minLength:0);Image(systemName:expanded==section ? "chevron.up":"chevron.down").font(.caption2)
                            }}.buttonStyle(.plain)
                            if expanded==section {settingsBody(section).font(.caption2)}
                        }.padding(6).overlay(Rectangle().stroke(.foreground.opacity(0.25),lineWidth:1))
                    }
                    #else
                    if filtered.isEmpty{Text("Ничего не найдено").font(.caption)}
                    ForEach(filtered){section in
                        MacintoshSettingsCard(section:section){settingsBody(section)}
                    }
                    #endif
                    if !notice.isEmpty{Text(notice).font(.caption2).foregroundStyle(.secondary)}
                }.padding(9)
            }
            .background(highContrast ? Color.black:Color(red:0.075,green:0.08,blue:0.09))
            .navigationTitle("Настройки")
            .toolbar {ToolbarItem(placement:.cancellationAction){Button("Готово"){dismiss()}}}
            #if os(iOS)
            .searchable(text:$query,prompt:"Найти настройку")
            .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:"Macintosh-Preferences"){
                result in
                switch result{case .success:notice="Настройки сохранены в выбранный файл.";case .failure:notice="Экспорт отменён или не удался."}
            }
            .fileImporter(isPresented:$importing,allowedContentTypes:[.json],allowsMultipleSelection:false){result in readImport(result)}
            .sheet(isPresented:$importPreview,onDismiss:{pendingImport=nil}){
                if let p=pendingImport {
                    NavigationStack {
                        ScrollView {
                            VStack(alignment:.leading,spacing:9){
                                Text("ПРЕДПРОСМОТР").font(.custom("GraphitePixelDisplay-Regular",size:16,relativeTo:.headline))
                                Text("Будут изменены только настройки вида, часов, питомца и главной страницы. Данные и разрешения не затрагиваются.").font(.caption)
                                ForEach(Array(p.rows.enumerated()),id:\.offset){_,row in
                                    HStack{Text(row.0);Spacer();Text(row.1).foregroundStyle(.secondary)}
                                        .font(.caption)
                                }
                                Button("Применить настройки"){
                                    do{try p.apply(to:.standard);notice="Настройки применены.";importPreview=false}
                                    catch{notice="Файл не применён.";importPreview=false}
                                }.buttonStyle(.borderedProminent).tint(.gray)
                                Button("Отмена"){importPreview=false}.buttonStyle(.bordered)
                            }.padding(13)
                        }.navigationTitle("Импорт")
                    }.preferredColorScheme(.dark)
                }
            }
            #endif
            .confirmationDialog("Вернуть оформление по умолчанию?",isPresented:$confirmReset,titleVisibility:.visible){
                Button("Сбросить настройки оформления",role:.destructive){
                    do{try MacintoshPreferenceSnapshot.visualDefaults.apply(to:.standard);notice="Оформление и навигация восстановлены. Данные сохранены."}
                    catch{notice="Не удалось сбросить."}
                }
                Button("Отмена",role:.cancel){}
            }message:{Text("Таймер, уведомления, черновики, записи, рекорды и системные разрешения не изменяются.")}
            .onAppear {
                // Invalid legacy enum values display the same safe defaults as
                // the actual views. Never rewrite a valid choice or user data.
                let normalizedClock=MacintoshPreferenceSnapshot.clock(clockFormat)
                let normalizedMode=MacintoshPreferenceSnapshot.mode(defaultMode).rawValue
                let normalizedTap=MacintoshPreferenceSnapshot.tap(petTap)
                if clockFormat != normalizedClock{clockFormat=normalizedClock}
                if defaultMode != normalizedMode{defaultMode=normalizedMode}
                if petTap != normalizedTap{petTap=normalizedTap}
            }
            .task(id:phase){
                guard phase == .active else{return}
                await model.refreshTimerPermissionStatus()
            }
        }
        .preferredColorScheme(.dark).tint(.white)
    }

    @ViewBuilder private func settingsBody(_ section:MacintoshSettingsSection)->some View {
        switch section {
        case .appearance:
            Toggle("Чёрный фон",isOn:$highContrast)
            hint("Только фон главного экрана и настроек Macintosh. Шрифты и системный интерфейс Apple не меняются.")
        case .pet:
            Toggle("Движение питомца",isOn:$petMotion)
            PetSeasonSettings()
            Toggle("Вибрация при жестах",isOn:$petHaptics)
            hint("Только локальные явные касания питомца; поддержка обратной связи зависит от устройства. По умолчанию выключено.")
            Toggle("Заряд и сеть",isOn:$statusStrip)
            hint("Строка состояния и реакции на заряд/сеть только на открытом главном экране. Если выключена, эта информация не опрашивается.")
            Picker("Режим по умолчанию",selection:$defaultMode){
                ForEach(MacintoshPreferenceSnapshot.modeOptions,id:\.self){raw in Text(MacintoshPreferenceSnapshot.mode(raw).label).tag(raw)}
            }
            Picker("Касание питомца",selection:$petTap){Text("Игры").tag("games");Text("Режим").tag("mode")}
            hint("Режим можно временно сменить на главном экране. Реальный фокус и низкий заряд имеют приоритет. Системное уменьшение движения всегда учитывается.")
            HStack{Text("Рекорды игр");Spacer();Text(recordsEnabled ? "Вкл":"Выкл").foregroundStyle(.secondary)}
            hint("Управление рекордами находится в разделе Игры. Их значения не входят в сброс и резервную копию настроек.")
        case .clock:
            Toggle("Часы на главной",isOn:$homeClock)
            Picker("Формат времени",selection:$clockFormat){
                ForEach(GraphiteClockFormat.allCases){option in Text(option.title).tag(option.rawValue)}
            }
            Toggle("Секунды",isOn:$clockSeconds)
            hint("Секунды только в открытых полноразмерных часах. Виджеты и системные часы Apple используют собственный системный формат.")
        case .modules:
            Toggle("Модули на главной",isOn:$homeModules)
            AssistantSettingsPanel()
            #if os(iOS)
            Toggle("Ссылка Команды",isOn:$homeShortcuts)
            ShortcutsLink()
            hint("Отдельные значки: Команды → открыть модуль Macintosh → добавить на экран Домой. Скрытие блока не отключает сами модули и ярлыки.")
            #else
            hint("Блок модулей можно скрыть. Настройки остаются доступны. Команды и циферблаты управляются Apple.")
            #endif
        case .alerts:
            HStack(alignment:.top){Text("Разрешение Apple");Spacer(minLength:4);Text(model.timerPermissionLabel).foregroundStyle(.secondary).multilineTextAlignment(.trailing)}
            Toggle("Завершение таймера",isOn:Binding(get:{model.timerAlertsEnabled},set:{ enabled in
                Task {await model.setTimerAlertsEnabled(enabled)}
            })).disabled(model.timerAlertsBusy)
            if model.timerAlertsBusy{ProgressView().accessibilityLabel("Ожидаем разрешение")}
            if !model.timerAlertStatus.isEmpty{hint(model.timerAlertStatus)}
            if model.timerPermissionLabel=="Разрешено" || model.timerPermissionLabel=="Тихая доставка" {
                Button(alertDetails ? "Скрыть подробности":"Подробнее об уведомлениях"){alertDetails.toggle()}.buttonStyle(.plain).font(.caption2)
                if alertDetails{hint("Один локальный сигнал после реально запущенного таймера. Пауза или сброс отменяет ожидающий сигнал. Apple управляет видом и звуком.")}
            }else{
                hint("Один локальный сигнал после реально запущенного таймера. Apple управляет видом и разрешением.")
            }
            #if os(iOS)
            Button{if let url=URL(string:UIApplication.openSettingsURLString){UIApplication.shared.open(url)}}label:{
                Label("Системные настройки приложения",systemImage:"gearshape")
            }.buttonStyle(.bordered)
            #else
            hint("Разрешения и вид уведомлений меняются в штатных Настройках Apple Watch.")
            #endif
        case .privacy:
            hint("Предпочтения хранятся локально на этом устройстве. Настройки не читают данные других приложений. Календарь, Фото, камера и Ассистент работают только в своих разделах после отдельного действия.")
            #if os(iOS)
            Button{
                document=MacintoshPreferenceDocument(MacintoshPreferenceSnapshot.from(.standard))
                exporting=true
            }label:{Label("Экспорт оформления JSON",systemImage:"square.and.arrow.up")}
                .buttonStyle(.bordered)
            Button{pendingImport=nil;importing=true}label:{Label("Импорт оформления JSON",systemImage:"square.and.arrow.down")}
                .buttonStyle(.bordered)
            hint("Только десять перечисленных настроек интерфейса. Перед импортом показываем предпросмотр; ни записи, ни разрешения, ни данные таймера не передаются.")
            #else
            hint("Экспорт и импорт файлов доступны в приложении iPhone. Настройки двух устройств независимы.")
            #endif
            Button(role:.destructive){confirmReset=true}label:{Label("Сброс оформления",systemImage:"arrow.counterclockwise")}.buttonStyle(.bordered)
            hint("Не удаляет блокнот, Ассистент, рекорды, свои сценарии, календарь и сессию таймера.")
        case .diagnostics:
            let version=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "—"
            let build=Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "—"
            HStack{Text("Версия");Spacer();Text(version+" ("+build+")").foregroundStyle(.secondary)}
            HStack{Text("Уменьшение движения");Spacer();Text(reduceMotion ? "Вкл":"Выкл").foregroundStyle(.secondary)}
            hint("Диагностика локальная. Системные параметры отображаются для информации, не изменяются здесь.")
        }
    }
    private func hint(_ text:String)->some View {Text(text).font(.caption2).foregroundStyle(.secondary)}
    #if os(iOS)
    private func readImport(_ result:Result<[URL],Error>){
        do {
            guard let url=try result.get().first else{throw MacintoshPreferenceSnapshot.Problem.invalid}
            let scoped=url.startAccessingSecurityScopedResource()
            defer{if scoped{url.stopAccessingSecurityScopedResource()}}
            let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
            guard info.isRegularFile==true,info.isSymbolicLink != true,let size=info.fileSize,size>0,size<=MacintoshPreferenceSnapshot.maxBytes else{throw MacintoshPreferenceSnapshot.Problem.invalid}
            let fh=try FileHandle(forReadingFrom:url);defer{try? fh.close()}
            let data=try fh.read(upToCount:MacintoshPreferenceSnapshot.maxBytes+1) ?? Data()
            pendingImport=try MacintoshPreferenceSnapshot.decode(data);importPreview=true
        } catch {notice="Файл не применён. Нужен валидный Macintosh JSON v1 (до 16 КиБ)."}
    }
    #endif
}
