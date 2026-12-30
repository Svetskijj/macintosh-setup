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
#if !os(watchOS)
struct ScratchpadDocument:FileDocument {
    static var readableContentTypes:[UTType]{[.json]}
    var text:String
    init(text:String=""){self.text=text}
    init(configuration:ReadConfiguration)throws {
        guard let data=configuration.file.regularFileContents else{throw ScratchpadTransfer.Problem.invalid}
        text=try ScratchpadTransfer.decode(data)
    }
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper {
        FileWrapper(regularFileWithContents:try ScratchpadTransfer.encode(text))
    }
}
#endif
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
    @AppStorage("mobileToolboxScratchpadV1") private var note=""
    #if !os(watchOS)
    @State private var importShowing=false
    @State private var exportShowing=false
    @State private var exportDocument=ScratchpadDocument()
    @State private var pendingText:String?
    @State private var previewShowing=false
    @State private var transferMessage=""
    #endif
    @State private var date=Date()
    @Environment(\.scenePhase) private var phase
    init(initialPage:ToolPage = .calc){_page=State(initialValue:initialPage)}
    private var pages:[ToolPage] {
        #if os(watchOS)
        [.calc,.clock,.date]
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
                        #if !os(watchOS)
                        scratchpad
                        #else
                        EmptyView()
                        #endif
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
    var scratchpad:some View {
        VStack(alignment:.leading,spacing:9){
            Text("ЛОКАЛЬНЫЙ БЛОКНОТ").font(.system(.caption,design:.monospaced))
            TextEditor(text:$note).frame(minHeight:180).onChange(of:note){value in if value.count>20000{note=String(value.prefix(20000))}}
            HStack {
                Button("Экспорт JSON"){
                    do{_ = try ScratchpadTransfer.encode(note);exportDocument=ScratchpadDocument(text:note);exportShowing=true}
                    catch{transferMessage="Текст слишком большой для экспорта."}
                }
                Button("Импорт файла"){pendingText=nil;importShowing=true}
            }
            if !transferMessage.isEmpty{Text(transferMessage).font(.caption)}
            Text("Только локальные настройки этого приложения. Не Apple Notes, без синхронизации и отдельного шифрования.").font(.caption)
            Text("Для Apple Notes: скопируйте текст вручную или сохраните файл через системное меню.").font(.caption2)
        }
        .fileExporter(isPresented:$exportShowing,document:exportDocument,contentType:.json,defaultFilename:"Macintosh-Note"){
            result in
            switch result{case .success:transferMessage="Экспорт завершён. Блокнот не изменён.";case .failure:transferMessage="Экспорт отменён или не удался."}
            exportDocument=ScratchpadDocument()
        }
        .fileImporter(isPresented:$importShowing,allowedContentTypes:[.json,.plainText],allowsMultipleSelection:false){result in
            do{
                guard let url=try result.get().first else{throw ScratchpadTransfer.Problem.invalid}
                let scoped=url.startAccessingSecurityScopedResource()
                defer{if scoped{url.stopAccessingSecurityScopedResource()}}
                let metadata=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
                guard metadata.isRegularFile==true,metadata.isSymbolicLink != true,let size=metadata.fileSize,size>=0,size<=ScratchpadTransfer.maxBytes else{throw ScratchpadTransfer.Problem.tooLarge}
                let file=try FileHandle(forReadingFrom:url);defer{try? file.close()}
                let data=try file.read(upToCount:ScratchpadTransfer.maxBytes+1) ?? Data()
                pendingText=try ScratchpadTransfer.decode(data,plain:url.pathExtension.lowercased()=="txt")
                previewShowing=true
            }catch{pendingText=nil;transferMessage="Не удалось импортировать. Нужен JSON v1 или UTF-8 TXT, максимум 20 000 символов / 128 КиБ."}
        }
        .sheet(isPresented:$previewShowing,onDismiss:{pendingText=nil}){
            VStack(alignment:.leading,spacing:12){
                Text("ПРЕДПРОСМОТР ИМПОРТА").font(.system(.headline,design:.monospaced))
                Text("В блокнот ещё ничего не записано.").font(.caption)
                ScrollView{Text(pendingText ?? "").frame(maxWidth:.infinity,alignment:.leading).padding(10)}
                HStack{
                    Button("Добавить"){
                        if let incoming=pendingText,let combined=try? ScratchpadTransfer.append(note,incoming){note=combined;transferMessage="Текст добавлен.";previewShowing=false}
                    }.disabled(pendingText.map{(try? ScratchpadTransfer.append(note,$0))==nil} ?? true)
                    Button("Заменить"){if let incoming=pendingText{note=incoming;transferMessage="Блокнот заменён по вашему выбору.";previewShowing=false}}
                    Button("Отмена"){previewShowing=false}
                }
            }.padding(16).background(ink).foregroundStyle(paper)
            #if os(macOS)
            .frame(width:450,height:360)
            #endif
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
    case timer, toolbox, calendar, pet, clock, settings, reminders, bro
    #if os(iOS)
    case camera, video, photos, notes, keyboard
    #endif
    static var typeDisplayRepresentation:TypeDisplayRepresentation = "Macintosh module"
    #if os(iOS)
    static var caseDisplayRepresentations:[MacintoshModule:DisplayRepresentation]=[
        .timer:"Таймер",.toolbox:"Инструменты",.calendar:"Календарь",
        .pet:"Happy Mac",.clock:"Часы",.settings:"Настройки",.reminders:"Напоминания",.bro:"Бро",
        .camera:"Камера",.video:"Видео",.photos:"Фото",.notes:"Блокнот",.keyboard:"Клавиатура"
    ]
    #else
    static var caseDisplayRepresentations:[MacintoshModule:DisplayRepresentation]=[
        .timer:"Таймер",.toolbox:"Инструменты",.calendar:"Календарь",
        .pet:"Happy Mac",.clock:"Часы",.settings:"Настройки",.reminders:"Напоминания",.bro:"Бро"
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
