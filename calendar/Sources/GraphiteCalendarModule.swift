import Foundation
import SwiftUI
import EventKit
#if os(iOS)
import EventKitUI
import UIKit
#elseif os(macOS)
import AppKit
#endif

// Pure calendar math. Gregorian month display, local timezone, Monday-first.
// Calendar additions rather than 86400-second offsets handle daylight saving.
enum GCalMath {
    static func calendar(timeZone:TimeZone = .current)->Calendar {
        var c=Calendar(identifier:.gregorian);c.timeZone=timeZone;c.firstWeekday=2;return c
    }
    static func month(_ date:Date,using c:Calendar)->DateInterval?{c.dateInterval(of:.month,for:date)}
    static func day(_ date:Date,using c:Calendar)->DateInterval?{c.dateInterval(of:.day,for:date)}
    static func shiftedMonth(_ date:Date,by n:Int,using c:Calendar)->Date?{
        guard let start=month(date,using:c)?.start else{return nil}
        return c.date(byAdding:.month,value:n,to:start)
    }
    static func grid(_ date:Date,using c:Calendar)->[Date?]{
        guard let interval=month(date,using:c),let days=c.range(of:.day,in:.month,for:interval.start) else{return []}
        let prefix=(c.component(.weekday,from:interval.start)-c.firstWeekday+7)%7
        var result=Array<Date?>(repeating:nil,count:prefix)
        for n in 0..<days.count{result.append(c.date(byAdding:.day,value:n,to:interval.start))}
        while result.count%7 != 0{result.append(nil)}
        return result
    }
    static func overlaps(start:Date,end:Date,window:DateInterval)->Bool {
        guard end>=start else{return false}
        if start==end{return start>=window.start && start<window.end}
        return start<window.end && end>window.start
    }
}
struct GCalItem:Identifiable,Equatable {
    // Ephemeral identifier. No Apple event identifier, attendee, notes or calendar metadata.
    let id=UUID()
    let title:String
    let start:Date
    let end:Date
    let allDay:Bool
}
struct GCalAgenda {
    static func forDay(_ day:Date,items:[GCalItem],calendar:Calendar)->[GCalItem]{
        guard let interval=GCalMath.day(day,using:calendar) else{return []}
        return items.filter{GCalMath.overlaps(start:$0.start,end:$0.end,window:interval)}
            .sorted{ a,b in if a.allDay != b.allDay{return a.allDay};return a.start==b.start ? a.title<b.title:a.start<b.start }
    }
}
@MainActor final class GCalModel:ObservableObject {
    @Published private(set) var rows:[GCalItem]=[]
    @Published private(set) var loadedMonth:Date?
    @Published private(set) var message=""
    @Published private(set) var requesting=false
    @Published private(set) var loading=false
    let demo:Bool
    private var store:EKEventStore?
    private var requestToken:UUID?
    init(demo:Bool=false){self.demo=demo}
    var busy:Bool{requesting || loading}
    func hide(){rows=[];loadedMonth=nil;message="";if !requesting{store=nil}}
    func requestAccess()async {
        guard !busy,!demo else{return};requesting=true;let token=UUID();requestToken=token
        message="Ожидаем разрешение Apple…"
        defer{if requestToken==token{requesting=false;requestToken=nil}}
        do {
            let ek=store ?? EKEventStore();store=ek
            let existing=EKEventStore.authorizationStatus(for:.event)
            if existing != .fullAccess {
                let allowed=try await ek.requestFullAccessToEvents()
                guard requestToken==token else{return}
                if !allowed{message="Доступ не предоставлен. Выбери «Полный доступ» в системных настройках Календаря.";return}
            }
            // No event fetch here. Permission result is separate from loading the month.
            guard requestToken==token else{return}
            message=EKEventStore.authorizationStatus(for:.event) == .fullAccess ? "Доступ к Календарю есть. Нажми «Показать месяц».":"Полный доступ не подтверждён. Проверь системные настройки."
        }catch{
            guard requestToken==token else{return};message="Запрос не завершён (код \((error as NSError).code)). Проверь разрешения Календаря."
        }
    }
    func loadMonth(_ month:Date,calendar:Calendar) {
        guard !busy,let interval=GCalMath.month(month,using:calendar) else{return}
        hide();loading=true;defer{loading=false}
        if demo {
            let day=calendar.date(byAdding:.day,value:1,to:interval.start) ?? interval.start
            let start=calendar.date(byAdding:.hour,value:10,to:day) ?? day
            rows=[GCalItem(title:"Демо: утренняя встреча",start:start,end:calendar.date(byAdding:.minute,value:45,to:start) ?? start,allDay:false),GCalItem(title:"Демо: личный план",start:day,end:calendar.date(byAdding:.day,value:1,to:day) ?? day,allDay:true)]
            loadedMonth=interval.start;message="Тестовые события";return
        }
        guard EKEventStore.authorizationStatus(for:.event) == .fullAccess else{message="Нужен полный доступ. Сначала нажми «Подключить».";return}
        let ek=store ?? EKEventStore();store=ek
        // Only this explicit user action fetches, with a single selected-month predicate.
        let predicate=ek.predicateForEvents(withStart:interval.start,end:interval.end,calendars:nil)
        let matched=ek.events(matching:predicate).filter{GCalMath.overlaps(start:$0.startDate,end:$0.endDate,window:interval)}.sorted{$0.startDate<$1.startDate}
        // Bounded display, no persistence, no export, no output outside this view.
        rows=matched.prefix(1500).map{e in GCalItem(title:String((e.title ?? "Событие").prefix(240)),start:e.startDate,end:e.endDate,allDay:e.isAllDay)}
        loadedMonth=interval.start
        message=matched.count>1500 ? "Показаны первые 1 500 событий месяца":"Загружен выбранный месяц"
    }
}
private enum GCalColors {
    static let canvas=Color(white:0.80),paper=Color(white:0.94),ink=Color(white:0.09),dim=Color(white:0.35)
}
private struct GCalButton:ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(.caption,design:.monospaced).weight(.bold))
            .foregroundStyle(Color(white:enabled ? 1:0.14))
            .padding(.horizontal,6).frame(maxWidth:.infinity,minHeight:40)
            .background(Rectangle().fill(Color(white:enabled ? (configuration.isPressed ? 0.25:0.11):0.82)))
            .overlay(Rectangle().stroke(GCalColors.ink,lineWidth:1)).contentShape(Rectangle())
    }
}
private struct GCalPanel<Content:View>:View {
    let title:String;@ViewBuilder var content:Content
    var body:some View {
        VStack(alignment:.leading,spacing:0){
            HStack{Rectangle().stroke(GCalColors.ink,lineWidth:1).frame(width:8,height:8);Text(title).font(.system(.caption,design:.monospaced).weight(.bold));Spacer();VStack(spacing:2){ForEach(0..<3){_ in Rectangle().fill(GCalColors.ink).frame(height:1)}}.frame(width:24)}.padding(6).background(Color(white:0.76))
            Rectangle().fill(GCalColors.ink).frame(height:1)
            content.padding(7)
        }.foregroundStyle(GCalColors.ink).background(GCalColors.paper).overlay(Rectangle().stroke(GCalColors.ink,lineWidth:1))
    }
}
#if os(iOS)
private struct GCalNewEventEditor:UIViewControllerRepresentable {
    let date:Date;let done:()->Void
    // Created only after explicit user opens new-event editor; no event read or write in app.
    func makeUIViewController(context:Context)->EKEventEditViewController {
        let editor=EKEventEditViewController();let ek=EKEventStore();context.coordinator.store=ek;editor.eventStore=ek
        let event=EKEvent(eventStore:ek);let c=GCalMath.calendar();let start=c.date(bySettingHour:9,minute:0,second:0,of:date) ?? date
        event.startDate=start;event.endDate=c.date(byAdding:.hour,value:1,to:start) ?? start
        editor.event=event;editor.editViewDelegate=context.coordinator;return editor
    }
    func updateUIViewController(_ controller:EKEventEditViewController,context:Context){}
    func makeCoordinator()->Coordinator{Coordinator(done:done)}
    final class Coordinator:NSObject,EKEventEditViewDelegate {
        var store:EKEventStore?;let done:()->Void
        init(done:@escaping()->Void){self.done=done}
        func eventEditViewController(_ controller:EKEventEditViewController,didCompleteWith action:EKEventEditViewAction){done()}
    }
}
#endif

/// Portable calendar dashboard. Host may embed this view; no @main or global data store.
struct GraphiteCalendarView:View {
    @StateObject private var model:GCalModel
    @Environment(\.scenePhase) private var phase
    @State private var selectedMonth:Date
    @State private var selectedDay:Date
    @State private var help=false
    #if os(iOS)
    @State private var newEvent=false
    #endif
    private let cal=GCalMath.calendar()
    private let weekday=["Пн","Вт","Ср","Чт","Пт","Сб","Вс"]
    init(demo:Bool=false){let now=Date();_model=StateObject(wrappedValue:GCalModel(demo:demo));_selectedMonth=State(initialValue:GCalMath.month(now,using:GCalMath.calendar())?.start ?? now);_selectedDay=State(initialValue:now)}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:9){
                HStack{Text("КАЛЕНДАРЬ").font(.system(.caption,design:.monospaced).weight(.bold));Spacer();Button("Сегодня"){goToday()}.buttonStyle(.bordered)}
                if model.demo{Text("ДЕМО · ВЫМЫШЛЕННЫЕ СОБЫТИЯ").font(.caption2)}
                GCalPanel(title:"МЕСЯЦ"){
                    VStack(spacing:5){
                        HStack(spacing:3){Button{shift(-1)}label:{Image(systemName:"chevron.left").frame(minWidth:25,minHeight:30)}.buttonStyle(.bordered).accessibilityLabel("Предыдущий месяц");Spacer(minLength:1);Text(selectedMonth.formatted(.dateTime.month(.wide).year())).font(.system(.caption,design:.monospaced).weight(.bold)).multilineTextAlignment(.center);Spacer(minLength:1);Button{shift(1)}label:{Image(systemName:"chevron.right").frame(minWidth:25,minHeight:30)}.buttonStyle(.bordered).accessibilityLabel("Следующий месяц")}
                        LazyVGrid(columns:Array(repeating:GridItem(.flexible(minimum:10),spacing:1),count:7),spacing:2){
                            ForEach(weekday.indices,id:\.self){i in Text(weekday[i]).font(.system(size:8,weight:.bold,design:.monospaced)).accessibilityHidden(true)}
                            let cells=GCalMath.grid(selectedMonth,using:cal)
                            ForEach(cells.indices,id:\.self){i in
                                if let d=cells[i]{dayCell(d)}else{Color.clear.frame(height:26).accessibilityHidden(true)}
                            }
                        }
                    }
                }
                GCalPanel(title:"ДЕНЬ"){
                    VStack(alignment:.leading,spacing:6){
                        HStack{Button{moveDay(-1)}label:{Image(systemName:"chevron.left")}.buttonStyle(.bordered).accessibilityLabel("Предыдущий день");Spacer();Text(selectedDay.formatted(.dateTime.day().month(.wide))).font(.system(.caption,design:.monospaced).weight(.bold));Spacer();Button{moveDay(1)}label:{Image(systemName:"chevron.right")}.buttonStyle(.bordered).accessibilityLabel("Следующий день")}
                        if model.loadedMonth==GCalMath.month(selectedDay,using:cal)?.start {
                            let agenda=GCalAgenda.forDay(selectedDay,items:model.rows,calendar:cal)
                            if agenda.isEmpty{Text("Нет доступных событий").font(.caption)}
                            ForEach(agenda){e in
                                VStack(alignment:.leading,spacing:3){Text(e.title).font(.system(.body,design:.monospaced).weight(.semibold));Text(e.allDay ? "Весь день":timeText(e)).font(.caption2)}.padding(5).frame(maxWidth:.infinity,alignment:.leading).overlay(Rectangle().stroke(GCalColors.dim,lineWidth:0.5))
                            }
                        }else{Text("Нажми «Показать месяц», чтобы увидеть события.").font(.caption)}
                    }
                }
                GCalPanel(title:"ДОСТУП"){
                    VStack(alignment:.leading,spacing:5){
                        if !model.demo{Button{Task{await model.requestAccess()}}label:{Label("Подключить",systemImage:"link")}.buttonStyle(.bordered).disabled(model.busy)}
                        Button{model.loadMonth(selectedMonth,calendar:cal)}label:{Label("Показать месяц",systemImage:"calendar")}.buttonStyle(GCalButton()).disabled(model.busy)
                        Button("Скрыть события"){model.hide()}.buttonStyle(.bordered).disabled(model.rows.isEmpty && model.loadedMonth==nil)
                        if model.busy{ProgressView().accessibilityLabel("Ожидаем")}
                        if !model.message.isEmpty{Text(model.message).font(.caption2)}
                        if !model.demo {
                            Button(help ? "Меньше":"О доступе"){help.toggle()}.buttonStyle(.plain).accessibilityLabel("Информация о разрешении Календаря")
                            if help{Text("Apple предоставляет полный доступ на чтение и запись. Здесь чтение только выбранного месяца по кнопке; никаких автоматических изменений, записи, удаления, экспорта и сохранения событий. Разрешение можно изменить в системных настройках → Конфиденциальность → Календарь.").font(.caption2)}
                            #if os(iOS)
                            Button{newEvent=true}label:{Label("Новое событие",systemImage:"plus")}.buttonStyle(.bordered)
                            Text("Создание и сохранение выполняешь в системном редакторе.").font(.caption2)
                            #elseif os(macOS)
                            Button{if let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.iCal"){NSWorkspace.shared.open(app)}}label:{Label("Создать в Календаре",systemImage:"plus")}.buttonStyle(.bordered)
                            #else
                            Text("Новое событие: открой штатный Календарь на iPhone.").font(.caption2)
                            #endif
                        }
                    }
                }
            }.padding(9).foregroundStyle(GCalColors.ink)
        }.background(GCalColors.canvas.ignoresSafeArea()).preferredColorScheme(.light).privacySensitive()
        .onChange(of:phase){_,value in if value == .background{model.hide()}}
        .onDisappear{model.hide()}
        #if os(iOS)
        .sheet(isPresented:$newEvent){GCalNewEventEditor(date:selectedDay,done:{newEvent=false})}
        #endif
    }
    private func dayCell(_ d:Date)->some View {
        let selected=cal.isDate(d,inSameDayAs:selectedDay);let has=model.loadedMonth==GCalMath.month(d,using:cal)?.start && !GCalAgenda.forDay(d,items:model.rows,calendar:cal).isEmpty
        return Button{selectedDay=d}label:{VStack(spacing:1){Text(String(cal.component(.day,from:d))).font(.system(size:10,weight:.semibold,design:.monospaced));Circle().fill(has ? (selected ? Color.white:GCalColors.ink):Color.clear).frame(width:3,height:3)}.frame(maxWidth:.infinity,minHeight:26).foregroundStyle(selected ? Color.white:GCalColors.ink).background(selected ? GCalColors.ink:GCalColors.paper).overlay(Rectangle().stroke(cal.isDateInToday(d) ? GCalColors.ink:Color.clear,lineWidth:1))}.buttonStyle(.plain).accessibilityLabel(d.formatted(date:.complete,time:.omitted)+(has ? ", есть события":"")).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private func shift(_ n:Int){guard let date=GCalMath.shiftedMonth(selectedMonth,by:n,using:cal) else{return};selectedMonth=date;selectedDay=date;model.hide()}
    private func moveDay(_ n:Int){guard let date=cal.date(byAdding:.day,value:n,to:selectedDay) else{return};let new=GCalMath.month(date,using:cal)?.start ?? date;if new != selectedMonth{selectedMonth=new;model.hide()};selectedDay=date}
    private func goToday(){let now=Date();let month=GCalMath.month(now,using:cal)?.start ?? now;if selectedMonth != month{model.hide()};selectedMonth=month;selectedDay=now}
    private func timeText(_ e:GCalItem)->String {
        if cal.isDate(e.start,inSameDayAs:selectedDay) && cal.isDate(e.end,inSameDayAs:selectedDay){return e.start.formatted(date:.omitted,time:.shortened)+" – "+e.end.formatted(date:.omitted,time:.shortened)}
        return e.start.formatted(date:.abbreviated,time:.shortened)+" – "+e.end.formatted(date:.abbreviated,time:.shortened)
    }
}
