import SwiftUI
import Foundation
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif
let ink=Color(red:0.11,green:0.12,blue:0.13)
let slate=Color(red:0.19,green:0.20,blue:0.21)
let paper=Color(red:0.89,green:0.90,blue:0.87)
enum ToolPage:String,CaseIterable,Identifiable {
    case calc="Счёт",clock="Часы",convert="Единицы",notes="Блокнот",date="Дата"
    var id:String{rawValue}
    var icon:String{switch self{case .calc:return "plus.forwardslash.minus";case .clock:return "clock";case .convert:return "arrow.left.arrow.right";case .notes:return "note.text";case .date:return "calendar"}}
}
struct EmbeddedToolboxView:View {
    @State private var page:ToolPage = .calc
    @State private var a="0"
    @State private var b="0"
    @State private var op=Arithmetic.add
    @State private var result=""
    @State private var watch=ElapsedClock()
    @State private var timer=Countdown()
    @State private var now=ProcessInfo.processInfo.systemUptime
    @State private var conversion=Conversion.kmMi
    @State private var quantity="1"
    @State private var date=Date()
    @Environment(\.scenePhase) private var phase
    init(initialPage:ToolPage = .calc){_page=State(initialValue:initialPage)}
    private var pages:[ToolPage] {
        #if os(watchOS)
        [.calc,.clock,.notes,.date]
        #else
        ToolPage.allCases
        #endif
    }
    var body:some View {
        VStack(spacing:8) {
            HStack{Image(systemName:"desktopcomputer");Text("TOOLBOX").font(.system(.headline,design:.monospaced));Spacer()}
            Picker("Инструмент",selection:$page){ForEach(pages){p in Text(p.rawValue).tag(p)}}.labelsHidden()
            #if os(watchOS)
            .pickerStyle(.wheel)
            #else
            .pickerStyle(.segmented)
            #endif
            ScrollView{
                VStack(alignment:.leading,spacing:10){
                    switch page{
                    case .calc:calculator
                    case .clock:clocks
                    case .convert:
                        #if !os(watchOS)
                        conversions
                        #else
                        EmptyView()
                        #endif
                    case .notes:
                        GraphiteNotesView(storageKey: "graphiteNotesBookV2", legacyKey: "mobileToolboxScratchpadV1")
                    case .date:datePanel
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(10).background(slate).overlay(Rectangle().stroke(paper.opacity(0.35),lineWidth:1))
            }
        }.padding(10).foregroundStyle(paper).background(ink.ignoresSafeArea()).preferredColorScheme(.dark)
        .onChange(of:phase){new in if new == .active{tick()}}
        .task(id:phase == .active && page == .clock && (watch.running || timer.clock.running)){guard phase == .active && page == .clock && (watch.running || timer.clock.running) else{return};tick();while !Task.isCancelled{tick();do {try await Task.sleep(nanoseconds:500_000_000)} catch {return}}}
    }
    func tick(){let now=ProcessInfo.processInfo.systemUptime;self.now=now;timer.update(at:now)}
    var calculator:some View {
        VStack(alignment:.leading,spacing:9){
            Text("КАЛЬКУЛЯТОР").font(.system(.caption,design:.monospaced))
            TextField("Число 1",text:$a)
            Picker("Операция",selection:$op){ForEach(Arithmetic.allCases){value in Text(value.rawValue).tag(value)}}
            TextField("Число 2",text:$b)
            HStack{Button("Равно"){result=op.evaluate(a,b) ?? "Ошибка / деление на ноль"};Button("Сброс"){a="0";b="0";result=""}}
            Text(result.isEmpty ? "—":result).font(.system(.title2,design:.monospaced)).accessibilityLabel("Результат "+result)
        }
    }
    var clocks:some View {
        VStack(alignment:.leading,spacing:10){
            GraphiteLiveClock()
            Divider()
            Text("СЕКУНДОМЕР").font(.system(.caption,design:.monospaced))
            Text(ElapsedClock.format(watch.elapsed(at:now))).font(.system(.title2,design:.monospaced)).monospacedDigit()
            HStack{Button(watch.running ? "Пауза":"Старт"){watch.toggle(at:ProcessInfo.processInfo.systemUptime);tick()};Button("Сброс"){watch.reset()}}
            Divider()
            Text("ТАЙМЕР").font(.system(.caption,design:.monospaced))
            Picker("Минуты",selection:$timer.duration){ForEach([1.0,5,10,15,25,50,60],id:\.self){min in Text("\(Int(min)) мин").tag(min*60)}}.disabled(timer.clock.running || timer.clock.accumulated>0)
            Text(ElapsedClock.format(ceil(timer.remaining(at:now)))).font(.system(.title2,design:.monospaced)).monospacedDigit()
            HStack{Button(timer.clock.running ? "Пауза":"Старт"){timer.toggle(at:ProcessInfo.processInfo.systemUptime);tick()};Button("Сброс"){timer.reset()}}
            if timer.finished{Text("Готово").font(.caption)}
            Text("Работает пока открыт инструмент. Закрытие панели сбрасывает секундомер/таймер; не системный будильник.").font(.caption2)
        }
    }
    #if !os(watchOS)
    var conversions:some View {
        VStack(alignment:.leading,spacing:9){
            Text("КОНВЕРТЕР").font(.system(.caption,design:.monospaced))
            Picker("Единицы",selection:$conversion){ForEach(Conversion.allCases){value in Text(value.rawValue).tag(value)}}
            TextField("Значение",text:$quantity)
            Text(Double(quantity.replacingOccurrences(of:",",with:".")).flatMap{conversion.value($0)}.map{String(format:"%.8g",$0)} ?? "—").font(.system(.title2,design:.monospaced))
        }
    }
    #endif
    var datePanel:some View {
        VStack(alignment:.leading,spacing:9){
            Text("КАЛЕНДАРЬ").font(.system(.caption,design:.monospaced))
            Text(date.formatted(.dateTime.day().month(.wide).year())).font(.system(.title2,design:.monospaced))
            Text(date.formatted(.dateTime.weekday(.wide))).font(.headline)
            #if !os(watchOS)
            DatePicker("Выбрать дату",selection:$date,displayedComponents:.date).datePickerStyle(.graphical)
            #endif
            Text("Локальная дата. Без чтения событий.").font(.caption)
        }
    }
}


// MARK: - Macintosh live foreground clock
struct GraphiteClockFace:View {
    let date:Date
    let format:GraphiteClockFormat
    let seconds:Bool
    let compact:Bool
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    private var display:String {
        var c=calendar;c.timeZone=timeZone
        return GraphiteClockMath.text(at:date,format:format,seconds:seconds,calendar:c,locale:locale)
    }
    private var clockSize:CGFloat {
        #if os(watchOS)
        compact ? 19:32
        #else
        compact ? 25:54
        #endif
    }
    var body:some View {
        VStack(spacing:compact ? 2:6) {
            HStack(spacing:6) {
                Image(systemName:"clock").font(.caption2)
                Text("MACINTOSH CLOCK").font(.custom("GraphitePixelDisplay-Regular",size:compact ? 11:14,relativeTo:.caption))
            }.foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.65)
            Text(display)
                .font(.custom("GraphitePixelDisplay-Regular",size:clockSize,relativeTo:.largeTitle))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.40)
                .frame(maxWidth:.infinity).accessibilityLabel("Текущее время")
                .accessibilityValue(display)
            Text(date,format:.dateTime.weekday(compact ? .abbreviated:.wide).day().month(.wide).year())
                .font(.system(.caption2,design:.monospaced)).multilineTextAlignment(.center)
                .foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.7)
        }
        .padding(compact ? 5:9)
        .frame(maxWidth:.infinity)
        .overlay(Rectangle().stroke(.primary.opacity(0.35),lineWidth:1))
    }
}
struct GraphiteLiveClock:View {
    var compact=false
    var showSettings=true
    @AppStorage("graphite-clock-format-v1") private var rawFormat=GraphiteClockFormat.system.rawValue
    @AppStorage("graphite-clock-seconds-v1") private var wantsSeconds=true
    @Environment(\.scenePhase) private var phase
    @Environment(\.isLuminanceReduced) private var luminanceReduced
    private var format:GraphiteClockFormat{GraphiteClockFormat(rawValue:rawFormat) ?? .system}
    // Compact main-page clock updates at minute boundaries only. In dim/Always-On
    // mode and background, seconds aren't drawn. Timeline is mounted only while active.
    private var effectiveSeconds:Bool{!compact && wantsSeconds && !luminanceReduced && phase == .active}
    var body:some View {
        VStack(spacing:7) {
            if phase == .active {
                TimelineView(.periodic(from:GraphiteClockMath.tickOrigin(at:.now,seconds:effectiveSeconds),by:effectiveSeconds ? 1:60)) { context in
                    GraphiteClockFace(date:context.date,format:format,seconds:effectiveSeconds,compact:compact)
                }.id(effectiveSeconds)
            } else {
                GraphiteClockFace(date:Date(),format:format,seconds:false,compact:compact)
            }
            if showSettings && !compact {
                Picker("Формат",selection:$rawFormat) {
                    ForEach(GraphiteClockFormat.allCases){choice in Text(choice.title).tag(choice.rawValue)}
                }
                #if os(watchOS)
                .pickerStyle(.navigationLink)
                #else
                .pickerStyle(.segmented)
                #endif
                Toggle("Секунды",isOn:$wantsSeconds).font(.caption)
                Text("Текущее время устройства. Секунды только в открытом активном приложении.").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}


// MARK: - Native module App Action / App Shortcuts
import AppIntents

struct ModuleLaunchRequest:Identifiable,Equatable {
    let id=UUID()
    let route:MobileRoute
}
/// One in-process foreground request, retained until the app scene consumes it.
/// No persistence, shared group, external URL, private data or repeated execution.
@MainActor final class ModuleLaunchRouter:ObservableObject {
    static let shared=ModuleLaunchRouter()
    @Published private(set) var pending:ModuleLaunchRequest?
    func request(_ route:MobileRoute){
        guard !route.requiresExplicitTap else{return}
        #if os(watchOS)
        guard route.supported(on:.watch) else{return}
        #else
        guard route.supported(on:.phone) else{return}
        #endif
        pending=ModuleLaunchRequest(route:route)
    }
    func consume(_ ticket:ModuleLaunchRequest)->MobileRoute? {
        guard pending?.id==ticket.id else{return nil}
        pending=nil;return ticket.route
    }
}
enum MacintoshModule: String,AppEnum {
    case timer, toolbox, calendar, pet, clock, settings, reminders, bro, notes
    #if os(iOS)
    case camera, video, photos, keyboard
    #endif
    static var typeDisplayRepresentation:TypeDisplayRepresentation = "Macintosh module"
    #if os(iOS)
    static var caseDisplayRepresentations:[MacintoshModule:DisplayRepresentation]=[
        .timer:"Таймер",.toolbox:"Инструменты",.calendar:"Календарь",
        .pet:"Happy Mac",.clock:"Часы",.settings:"Настройки",.reminders:"Напоминания",.bro:"Ассистент",
        .camera:"Камера",.video:"Видео",.photos:"Фото",.notes:"Блокнот",.keyboard:"Клавиатура"
    ]
    #else
    static var caseDisplayRepresentations:[MacintoshModule:DisplayRepresentation]=[
        .timer:"Таймер",.toolbox:"Инструменты",.calendar:"Календарь",
        .pet:"Happy Mac",.clock:"Часы",.settings:"Настройки",.reminders:"Напоминания",.bro:"Ассистент",.notes:"Блокнот"
    ]
    #endif
    var route:MobileRoute?{MobileRoute(rawValue:rawValue)}
}
/// Opens a screen only. The intent does not access Calendar, Photos, camera,
/// microphone, messages or local draft text, and does not start a timer.
struct OpenMacintoshModuleIntent:OpenIntent {
    static var title:LocalizedStringResource = "Открыть модуль Macintosh"
    static var description=IntentDescription("Открывает выбранный экран приложения. Не выполняет действия с данными.")
    static var openAppWhenRun:Bool=true
    static var authenticationPolicy:IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @Parameter(title:"Модуль") var target:MacintoshModule
    static var parameterSummary:some ParameterSummary {
        Summary("Открыть \(\.$target)")
    }
    init(){}
    init(target:MacintoshModule){self.target=target}
    @MainActor func perform()async throws->some IntentResult {
        if let route=target.route{ModuleLaunchRouter.shared.request(route)}
        return .result()
    }
}
struct MacintoshAppShortcuts:AppShortcutsProvider {
    static var shortcutTileColor:ShortcutTileColor = .grayBlue
    static var appShortcuts:[AppShortcut] {
        AppShortcut(intent:OpenMacintoshModuleIntent(),
                    phrases:["Open \(\.$target) in \(.applicationName)","Открой \(\.$target) в \(.applicationName)"],
                    shortTitle:"Open Module",systemImageName:"square.grid.2x2")
    }
}
