import Foundation
import SwiftUI
import EventKit

// Pure draft validation and date conversion; no EventKit or network access.
enum GRemDraftRules {
    static func title(_ text:String)->String? {
        let t=text.trimmingCharacters(in:.whitespacesAndNewlines)
        return !t.isEmpty && t.count<=240 ? t:nil
    }
    static func due(_ date:Date,zone:TimeZone = .current)->DateComponents {
        var c=Calendar(identifier:.gregorian);c.timeZone=zone
        var result=c.dateComponents([.year,.month,.day,.hour,.minute],from:date)
        result.calendar=c;result.timeZone=zone;result.second=0;return result
    }
}
struct GRemList:Identifiable,Equatable {let id=UUID();let name:String;let writable:Bool}
struct GRemRow:Identifiable,Equatable {
    let id=UUID();let title:String;let due:Date?;let dueAllDay:Bool;let completed:Bool;let editable:Bool
}
struct GRemDraft:Identifiable {
    let id=UUID();let existing:UUID?;let list:UUID;let listName:String;var title:String;var hasDue:Bool;var due:Date
}
@MainActor final class GRemModel:ObservableObject {
    @Published private(set) var lists:[GRemList]=[]
    @Published private(set) var rows:[GRemRow]=[]
    @Published private(set) var selected:UUID?
    @Published private(set) var message=""
    @Published private(set) var requesting=false
    @Published private(set) var loading=false
    let demo:Bool
    private var store:EKEventStore?
    private var listsByID:[UUID:EKCalendar]=[:]
    private var records:[UUID:(item:EKReminder,title:String,completed:Bool,modified:Date?)]=[:]
    private var generation=UUID()
    private var requestToken:UUID?
    init(demo:Bool=false){self.demo=demo}
    var busy:Bool{requesting || loading}
    static var platformCanWrite:Bool{
        #if os(watchOS)
        false
        #else
        true
        #endif
    }
    var selectedList:GRemList?{lists.first{$0.id==selected}}
    func hide(){generation=UUID();rows=[];lists=[];listsByID=[:];records=[:];selected=nil;loading=false;message="";if !requesting{store=nil}}
    func requestAccess()async {
        guard !busy,!demo else{return};requesting=true;let token=UUID();requestToken=token;message="Ожидаем разрешение Apple…"
        defer{if requestToken==token{requesting=false;requestToken=nil}}
        do{
            let ek=store ?? EKEventStore();store=ek
            if EKEventStore.authorizationStatus(for:.reminder) != .fullAccess {
                let okay=try await ek.requestFullAccessToReminders()
                guard requestToken==token else{return}
                if !okay{message="Полный доступ не предоставлен. Проверь системные настройки.";return}
            }
            guard requestToken==token else{return}
            message=EKEventStore.authorizationStatus(for:.reminder) == .fullAccess ? "Доступ есть. Нажми «Показать списки».":"Полный доступ не подтверждён."
        }catch{guard requestToken==token else{return};message="Запрос не завершён (код \((error as NSError).code))."}
    }
    func loadLists(){
        guard !busy else{return};hide()
        if demo{lists=[GRemList(name:"Демо: Сегодня",writable:false),GRemList(name:"Демо: Позже",writable:false)];message="Вымышленные списки";return}
        guard EKEventStore.authorizationStatus(for:.reminder) == .fullAccess else{message="Сначала подключи Напоминания.";return}
        let ek=store ?? EKEventStore();store=ek
        let found=ek.calendars(for:.reminder).sorted{$0.title.localizedStandardCompare($1.title) == .orderedAscending}
        for list in found.prefix(200){let row=GRemList(name:String(list.title.prefix(160)),writable:Self.platformCanWrite && list.allowsContentModifications);lists.append(row);listsByID[row.id]=list}
        message=found.count>200 ? "Показаны первые 200 списков":"Выбери список"
    }
    func select(_ id:UUID){guard !busy,lists.contains(where:{$0.id==id}) else{return};generation=UUID();rows=[];records=[:];selected=id;message="Нажми «Показать задачи»."}
    func loadSelected(includeCompleted:Bool)async {
        guard !busy,let selected else{return}
        rows=[];records=[:];let token=UUID();generation=token;loading=true
        defer{if generation==token{loading=false}}
        if demo{rows=[GRemRow(title:"Демо: подготовить план",due:Date().addingTimeInterval(3600),dueAllDay:false,completed:false,editable:false),GRemRow(title:"Демо: заметка",due:nil,dueAllDay:false,completed:false,editable:false)];message="Вымышленные задачи";return}
        guard EKEventStore.authorizationStatus(for:.reminder) == .fullAccess,let ek=store,let list=listsByID[selected] else{message="Доступ или список недоступен.";return}
        let p=includeCompleted ? ek.predicateForReminders(in:[list]):ek.predicateForIncompleteReminders(withDueDateStarting:nil,ending:nil,calendars:[list])
        let found:[EKReminder]?=await withCheckedContinuation{continuation in _=ek.fetchReminders(matching:p){items in continuation.resume(returning:items)}}
        guard generation==token,self.selected==selected else{return}
        guard let found else{message="Список недоступен или загрузка не завершилась.";return}
        // Bounded view. Do not retain notes, locations, alarms, participants or actual IDs in UI models.
        let sorted=found.sorted{a,b in
            if a.isCompleted != b.isCompleted{return !a.isCompleted}
            let da=a.dueDateComponents?.date ?? .distantFuture,db=b.dueDateComponents?.date ?? .distantFuture
            return da==db ? (a.title ?? "") < (b.title ?? ""):da<db
        }
        for r in sorted.prefix(500){let title=r.title ?? "Напоминание";let row=GRemRow(title:String(title.prefix(240)),due:r.dueDateComponents?.date,dueAllDay:r.dueDateComponents?.hour==nil,completed:r.isCompleted,editable:Self.platformCanWrite && list.allowsContentModifications && !r.hasRecurrenceRules);rows.append(row);records[row.id]=(r,title,r.isCompleted,r.lastModifiedDate)}
        message=found.count>500 ? "Показаны первые 500 задач":"Выбранный список загружен"
    }
    func newDraft()->GRemDraft? {
        guard !demo,!busy,let list=selectedList,list.writable else{return nil}
        return GRemDraft(existing:nil,list:list.id,listName:list.name,title:"",hasDue:false,due:Date().addingTimeInterval(3600))
    }
    func editDraft(_ row:GRemRow)->GRemDraft? {
        guard !demo,!busy,row.editable,let list=selectedList,list.writable,let existing=records[row.id],existing.title.count<=240 else{return nil}
        // Existing reminders: title-only edit; preserve alarm, due, start, notes, recurrence and other fields.
        return GRemDraft(existing:row.id,list:list.id,listName:list.name,title:existing.title,hasDue:false,due:Date())
    }
    private func checkedItem(_ id:UUID,list:EKCalendar)->EKReminder? {
        guard let saved=records[id],saved.item.refresh(),saved.item.calendar.calendarIdentifier==list.calendarIdentifier,
              saved.item.title==saved.title,saved.item.isCompleted==saved.completed,saved.item.lastModifiedDate==saved.modified,
              !saved.item.hasRecurrenceRules,list.allowsContentModifications else{return nil}
        return saved.item
    }
    // These are the only two mutation entry points. UI always presents an exact user confirmation before calling.
    func save(_ draft:GRemDraft){
        #if os(watchOS)
        message="Watch поддерживает только чтение; меняй задачу в штатных Напоминаниях."
        #else
        guard !demo,!busy,EKEventStore.authorizationStatus(for:.reminder) == .fullAccess,selected==draft.list,
          let ek=store,let list=listsByID[draft.list],list.allowsContentModifications,let title=GRemDraftRules.title(draft.title) else{message="Сохранение недоступно. Проверь список и разрешение.";return}
        do{
            let r:EKReminder
            if let id=draft.existing{
                guard let checked=checkedItem(id,list:list) else{message="Задача изменилась или недоступна. Обнови список.";return}
                r=checked;r.title=title
            }else{
                r=EKReminder(eventStore:ek);r.calendar=list;r.title=title
                if draft.hasDue{let due=GRemDraftRules.due(draft.due);r.startDateComponents=due;r.dueDateComponents=due}
            }
            try ek.save(r,commit:true)
            rows=[];records=[:];message="Сохранено в Напоминаниях. Нажми «Показать задачи»."
        }catch{rows=[];records=[:];message="Сохранение не подтверждено (код \((error as NSError).code)). Обнови список перед повтором."}
        #endif
    }
    func complete(_ row:GRemRow){
        #if os(watchOS)
        message="Watch поддерживает только чтение; меняй задачу в штатных Напоминаниях."
        #else
        guard !demo,!busy,row.editable,EKEventStore.authorizationStatus(for:.reminder) == .fullAccess,let selected,let ek=store,let list=listsByID[selected],let r=checkedItem(row.id,list:list),r.isCompleted==row.completed else{message="Задача изменилась или недоступна. Обнови список.";return}
        do{r.isCompleted = !row.completed;try ek.save(r,commit:true);rows=[];records=[:];message="Статус сохранён. Нажми «Показать задачи»."}catch{rows=[];records=[:];message="Изменение не подтверждено (код \((error as NSError).code)). Обнови список."}
        #endif
    }
}
private enum GRemColors{static let canvas=Color(white:0.80),paper=Color(white:0.93),ink=Color(white:0.09),dim=Color(white:0.4)}
private struct GRemButton:ButtonStyle{
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration)->some View{configuration.label.font(.system(.caption,design:.monospaced).weight(.bold)).foregroundStyle(Color(white:enabled ? 1:0.14)).padding(.horizontal,6).frame(maxWidth:.infinity,minHeight:40).background(Rectangle().fill(Color(white:enabled ? (configuration.isPressed ? 0.25:0.11):0.82))).overlay(Rectangle().stroke(GRemColors.ink,lineWidth:1)).contentShape(Rectangle())}
}
private struct GRemPanel<Content:View>:View{
    let title:String;@ViewBuilder var content:Content
    var body:some View{VStack(alignment:.leading,spacing:0){HStack{Rectangle().stroke(GRemColors.ink,lineWidth:1).frame(width:8,height:8);Text(title).font(.system(.caption,design:.monospaced).weight(.bold));Spacer();Image(systemName:"line.3.horizontal").accessibilityHidden(true)}.padding(6).background(Color(white:0.76));Rectangle().fill(GRemColors.ink).frame(height:1);content.padding(7)}.foregroundStyle(GRemColors.ink).background(GRemColors.paper).overlay(Rectangle().stroke(GRemColors.ink,lineWidth:1))}
}
private struct GRemDraftView:View{
    @State var draft:GRemDraft
    let confirm:(GRemDraft)->Void;let cancel:()->Void
    @State private var review=false
    var body:some View {
        ScrollView{VStack(alignment:.leading,spacing:8){
            Text(draft.existing==nil ? "НОВАЯ ЗАДАЧА":"ИЗМЕНИТЬ НАЗВАНИЕ").font(.system(.caption,design:.monospaced).weight(.bold))
            Text(draft.listName).font(.caption2)
            #if os(watchOS)
            TextField("Название",text:$draft.title)
            #else
            TextField("Название",text:$draft.title).textFieldStyle(.roundedBorder)
            #endif
            if draft.existing==nil{
                Toggle("Указать срок",isOn:$draft.hasDue)
                if draft.hasDue{DatePicker("Срок",selection:$draft.due,displayedComponents:[.date,.hourAndMinute])}
            }else{Text("Другие поля не меняются.").font(.caption2)}
            Button("Сохранить…"){review=true}.buttonStyle(GRemButton()).disabled(GRemDraftRules.title(draft.title)==nil)
            Button("Отмена",role:.cancel){cancel()}.buttonStyle(.bordered)
        }.padding(9)}.background(GRemColors.paper).foregroundStyle(GRemColors.ink)
        .alert(draft.existing==nil ? "Добавить задачу?":"Изменить название?",isPresented:$review){Button("Отмена",role:.cancel){};Button("Подтвердить"){confirm(draft)}}message:{Text((GRemDraftRules.title(draft.title) ?? "")+" · Список: "+draft.listName+(draft.existing==nil && draft.hasDue ? " · "+draft.due.formatted(date:.abbreviated,time:.shortened):"")+". Если список общий, изменение видно его участникам.")}
    }
}
/// Portable neutral Reminder UI for the host app. Opening does not access EventKit.
struct GraphiteRemindersView:View {
    @StateObject private var model:GRemModel
    @Environment(\.scenePhase) private var phase
    @State private var completed=false
    @State private var draft:GRemDraft?
    @State private var pending:GRemRow?
    @State private var confirmStatus=false
    @State private var help=false
    init(demo:Bool=false){_model=StateObject(wrappedValue:GRemModel(demo:demo))}
    var body:some View {
        ScrollView{VStack(alignment:.leading,spacing:8){
            Text("НАПОМИНАНИЯ").font(.system(.caption,design:.monospaced).weight(.bold))
            if model.demo{Text("ДЕМО · ВЫМЫШЛЕННЫЕ ЗАДАЧИ").font(.caption2)}
            GRemPanel(title:"СПИСКИ"){
                VStack(alignment:.leading,spacing:5){
                    if !model.demo{Button{Task{await model.requestAccess()}}label:{Label("Подключить",systemImage:"link")}.buttonStyle(.bordered).disabled(model.busy)}
                    Button{model.loadLists()}label:{Label("Показать списки",systemImage:"list.bullet")}.buttonStyle(GRemButton()).disabled(model.busy)
                    ForEach(model.lists){list in Button{model.select(list.id)}label:{HStack{Image(systemName:model.selected==list.id ? "checkmark.square":"square");Text(list.name).multilineTextAlignment(.leading);Spacer();if !list.writable{Image(systemName:"lock")}}.font(.system(.caption,design:.monospaced)).frame(minHeight:30)}.buttonStyle(.plain).disabled(model.busy).accessibilityAddTraits(model.selected==list.id ? .isSelected:[])}
                }
            }
            if let selected=model.selectedList{
                GRemPanel(title:"ЗАДАЧИ"){
                    VStack(alignment:.leading,spacing:6){
                        Text(selected.name).font(.system(.caption,design:.monospaced).weight(.bold))
                        Toggle("Включая выполненные",isOn:$completed).font(.caption)
                        Button{Task{await model.loadSelected(includeCompleted:completed)}}label:{Label("Показать задачи",systemImage:"arrow.clockwise")}.buttonStyle(GRemButton()).disabled(model.busy)
                        if selected.writable && !model.demo{Button{draft=model.newDraft()}label:{Label("Новая задача",systemImage:"plus")}.buttonStyle(.bordered).disabled(model.busy)}
                        ForEach(model.rows){row in
                            VStack(alignment:.leading,spacing:4){
                                HStack(alignment:.top){Image(systemName:row.completed ? "checkmark.square":"square");Text(row.title).font(.system(.caption,design:.monospaced).weight(.semibold));Spacer(minLength:0)}
                                if let due=row.due{Text(due.formatted(date:.abbreviated,time:row.dueAllDay ? .omitted:.shortened)).font(.caption2)}
                                if row.editable && !model.demo{
                                    Button(row.completed ? "Вернуть…":"Выполнить…"){pending=row;confirmStatus=true}.buttonStyle(.bordered).disabled(model.busy)
                                    Button("Название…"){draft=model.editDraft(row)}.buttonStyle(.bordered).disabled(model.busy)
                                }else if !model.demo{Text("Для повторяющихся и закрытых задач используй штатное приложение.").font(.caption2)}
                            }.padding(5).frame(maxWidth:.infinity,alignment:.leading).overlay(Rectangle().stroke(GRemColors.dim,lineWidth:0.5))
                        }
                    }
                }
            }
            if model.busy{ProgressView().accessibilityLabel("Ожидаем")}
            if !model.message.isEmpty{Text(model.message).font(.caption2)}
            Button("Скрыть списки и задачи"){model.hide();draft=nil;pending=nil;confirmStatus=false}.buttonStyle(.bordered)
            #if os(watchOS)
            if !model.demo{Text("На Watch только чтение. Создание и изменения — в штатных Напоминаниях или на iPhone/Mac.").font(.caption2)}
            #endif
            if !model.demo{Button(help ? "Меньше":"О доступе"){help.toggle()}.buttonStyle(.plain);if help{Text("Apple предоставляет полный доступ на чтение и запись. Здесь чтение списков и выбранного списка только по кнопкам. Создание, название и статус меняются лишь после отдельного подтверждения. Нет удаления, автоматизации, экспорта и копий данных.").font(.caption2)}}
        }.padding(9)}.foregroundStyle(GRemColors.ink).background(GRemColors.canvas.ignoresSafeArea()).preferredColorScheme(.light).privacySensitive()
        .onChange(of:phase){_,value in if value == .background{model.hide();draft=nil;pending=nil;confirmStatus=false}}
        .onDisappear{if draft==nil && !confirmStatus{model.hide();pending=nil}}
        .sheet(item:$draft){value in GRemDraftView(draft:value,confirm:{model.save($0);draft=nil},cancel:{draft=nil})}
        .alert("Изменить статус задачи?",isPresented:$confirmStatus){Button("Отмена",role:.cancel){pending=nil};Button("Подтвердить"){if let row=pending{model.complete(row)};pending=nil}}message:{if let row=pending{Text((row.completed ? "Вернуть: ":"Выполнить: ")+row.title+". Если список общий, изменение видно его участникам.")}}
    }
}
