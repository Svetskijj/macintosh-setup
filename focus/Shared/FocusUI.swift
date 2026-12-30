import SwiftUI
import Foundation
#if !os(watchOS)
import UniformTypeIdentifiers
#endif

struct FocusItemRoute:Hashable{
    let kind:FocusDraftKind;let id:UUID
}
typealias FocusOpenDraft=(FocusDraftKind,UUID?,UUID?)->Void
private struct FocusSurface:ViewModifier{
    @AppStorage("focus-contrast-v1") private var contrast=false
    func body(content:Content)->some View{
        content.frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(contrast ? Color.black:Color(red:0.075,green:0.08,blue:0.09))
    }
}
private extension View{func focusSurface()->some View{modifier(FocusSurface())}}

struct FocusCard<Content:View>:View{
    let title:String;let symbol:String
    @ViewBuilder let content:()->Content
    var body:some View{
        VStack(alignment:.leading,spacing:9){
            Label(title,systemImage:symbol)
                #if os(watchOS)
                .font(.custom("GraphitePixelDisplay-Regular",size:12,relativeTo:.headline))
                #else
                .font(.custom("GraphitePixelDisplay-Regular",size:15,relativeTo:.headline))
                #endif
                .fixedSize(horizontal:false,vertical:true)
                .accessibilityAddTraits(.isHeader)
            Rectangle().fill(.white.opacity(0.35)).frame(height:1)
            content()
        }.padding(9).frame(maxWidth:.infinity,alignment:.leading)
            .overlay(Rectangle().stroke(.white.opacity(0.35),lineWidth:1))
    }
}
struct FocusAction:View{
    let title:String;let icon:String;let action:()->Void
    var primary=false
    var body:some View{
        if primary{button.buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black)}
        else{button.buttonStyle(.bordered).tint(.white)}
    }
    private var button:some View{
        Button(action:action){Label(title,systemImage:icon)
            .font(.body).multilineTextAlignment(.leading)
            .frame(maxWidth:.infinity,minHeight:44,alignment:.center)}
    }
}
struct FocusLink:View{
    let title:String;let icon:String;let route:FocusRoute
    var body:some View{
        NavigationLink(value:route){
            HStack{Label(title,systemImage:icon);Spacer(minLength:4);Image(systemName:"chevron.right").font(.caption2)}
                .font(.body).frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
        }.buttonStyle(.bordered)
    }
}
struct FocusItemLink:View{
    let title:String;var subtitle:String?;let icon:String;let kind:FocusDraftKind;let id:UUID
    var body:some View{
        NavigationLink(value:FocusItemRoute(kind:kind,id:id)){
            HStack(alignment:.top){
                Image(systemName:icon).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:3){
                    Text(title).font(.body).multilineTextAlignment(.leading)
                    if let subtitle,!subtitle.isEmpty{Text(subtitle).font(.caption).foregroundStyle(.secondary)}
                };Spacer(minLength:2);Image(systemName:"chevron.right").font(.caption2).accessibilityHidden(true)
            }.frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
        }.buttonStyle(.bordered).accessibilityElement(children:.combine)
    }
}
struct FocusEmpty:View{
    let text:String
    var body:some View{Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)}
}
struct FocusRoot:View{
    @ObservedObject var store:FocusStore
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var phase
    @AppStorage("focus-contrast-v1") private var contrast=false
    @State private var path=NavigationPath()
    @State private var editor=false
    private struct DeadlineKey:Hashable{let active:Bool;let session:Session}
    private var l:FocusLanguage{.init(locale)}
    var body:some View{
        NavigationStack(path:$path){
            FocusHome(store:store,l:l,openDraft:openDraft,resumeDraft:{editor=true})
                .navigationDestination(for:FocusRoute.self){route in screen(route)}
                .navigationDestination(for:FocusItemRoute.self){item in FocusDetail(store:store,l:l,item:item,openDraft:openDraft)}
        }
        .background(contrast ? Color.black:Color(red:0.075,green:0.08,blue:0.09))
        .preferredColorScheme(.dark).tint(.white)
        .sheet(isPresented:$editor){
            FocusEditor(store:store,l:l)
                #if !os(watchOS)
                .interactiveDismissDisabled(store.draftDirty)
                #endif
        }
        .onChange(of:phase,initial:true){_,value in if value == .active{store.reconcile(at:Date())}}
        .task(id:DeadlineKey(active:phase == .active,session:store.book.cycle.session)){
            await reconcileDeadline(store.book.cycle.session)
        }
        .onOpenURL{url in
            guard let route=FocusRoute.parse(url) else{return}
            path=NavigationPath()
            if route != .home{path.append(route)} // Screen only; no actions start automatically.
        }
    }
    // One foreground deadline waiter covers all open modules, not just the
    // timer screen. No background task, alert, or repeated short polling.
    @MainActor private func reconcileDeadline(_ snapshot:Session)async{
        guard phase == .active,snapshot.phase == .running,let end=snapshot.end else{return}
        while !Task.isCancelled {
            let delay=end.timeIntervalSinceNow
            if delay<=0 {store.reconcile(at:Date());return}
            let bounded=max(0.1,min(delay,Double(snapshot.duration)))
            do{try await Task.sleep(nanoseconds:UInt64(bounded*1_000_000_000.0))}catch{return}
            guard !Task.isCancelled,phase == .active,store.book.cycle.session.id==snapshot.id,
                  store.book.cycle.session.phase == .running else{return}
        }
    }
    private func openDraft(_ kind:FocusDraftKind,_ id:UUID?,_ project:UUID?){
        if store.startDraft(kind,id:id,projectID:project){editor=true}
    }
    @ViewBuilder private func screen(_ route:FocusRoute)->some View{
        switch route{
        case .home:FocusHome(store:store,l:l,openDraft:openDraft,resumeDraft:{editor=true})
        case .inbox:FocusInbox(store:store,l:l,openDraft:openDraft)
        case .projects:FocusProjects(store:store,l:l,openDraft:openDraft)
        case .notes:FocusNotes(store:store,l:l,openDraft:openDraft)
        case .archive:FocusArchived(store:store,l:l)
        case .settings:FocusSettings(store:store,l:l)
        case .focus:ScrollView{FocusTimerCard(store:store,l:l).padding(10)}.focusSurface().navigationTitle(l.text("Focus","Фокус"))
        }
    }
}
struct FocusHome:View{
    @ObservedObject var store:FocusStore
    let l:FocusLanguage;let openDraft:FocusOpenDraft;let resumeDraft:()->Void
    @State private var more=false
    var body:some View{ScrollView{layout}.focusSurface()}
    var layout:some View{
            VStack(alignment:.leading,spacing:11){
                Text("MACINTOSH FOCUS").font(.custom("GraphitePixelDisplay-Regular",size:22,relativeTo:.title))
                    .accessibilityAddTraits(.isHeader)
                    .lineLimit(2).minimumScaleFactor(0.8)
                Text(Date(),format:.dateTime.weekday(.wide).day().month(.wide))
                    .font(.caption).foregroundStyle(.secondary)
                if let notice=store.notice{Text(notice.text(l)).font(.caption).accessibilityAddTraits(.updatesFrequently)}
                if store.bookBlocked{
                    FocusEmpty(text:l.text("Your saved file was preserved. Editing is unavailable until it can be recovered. Do not uninstall or reset this app.","Файл сохранён. Редактирование недоступно до восстановления. Не удаляй приложение и не сбрасывай его."))
                    FocusLink(title:l.text("Recovery & settings","Восстановление и настройки"),icon:"lock.shield",route:.settings)
                }else{
                    if store.draft != nil{
                        FocusAction(title:l.text("Continue draft","Продолжить черновик"),icon:"pencil",action:resumeDraft,primary:true)
                    }
                    nextCard
                    FocusTimerCard(store:store,l:l)
                    inboxCard
                    Button{more.toggle()}label:{
                        HStack{
                            Label(l.text("More","Ещё"),systemImage:"square.grid.2x2").font(.body)
                            Spacer();Image(systemName:more ? "chevron.up":"chevron.down")
                        }.frame(minHeight:44)
                    }.buttonStyle(.bordered)
                        .accessibilityValue(more ? l.text("Expanded","Развёрнуто"):l.text("Collapsed","Свёрнуто"))
                    if more{
                        VStack(spacing:5){
                            FocusLink(title:l.text("Projects","Проекты"),icon:"folder",route:.projects)
                            FocusLink(title:l.text("Notes","Заметки"),icon:"note.text",route:.notes)
                            FocusLink(title:l.text("Archive & completed","Архив и готовые"),icon:"archivebox",route:.archive)
                            FocusLink(title:l.text("Settings & transfer","Настройки и перенос"),icon:"gearshape",route:.settings)
                        }.padding(.top,5)
                    }
                }
            }.padding(10).frame(maxWidth:580)
    }
    private var nextCard:some View{
        FocusCard(title:l.text("NEXT STEP","СЛЕДУЮЩИЙ ШАГ"),symbol:"arrow.right.circle"){
            if let task=store.book.nextTask{
                Text(task.title).font(.headline).fixedSize(horizontal:false,vertical:true)
                if let project=store.book.projects.first(where:{$0.id==task.projectID}){Text(project.title).font(.caption).foregroundStyle(.secondary)}
                FocusAction(title:l.text("Mark done","Готово"),icon:"checkmark.circle",action:{store.taskState(task.id,.done)},primary:true)
                FocusLink(title:l.text("Change next step","Выбрать другой шаг"),icon:"arrow.triangle.swap",route:.inbox)
            }else{
                FocusEmpty(text:l.text("Choose one actionable task. Nothing is selected automatically.","Выбери одно конкретное действие. Автоматического выбора нет."))
                FocusLink(title:l.text("Choose next step","Выбрать следующий шаг"),icon:"arrow.right.circle",route:.inbox)
            }
        }
    }
    private var inboxCard:some View{
        FocusCard(title:l.text("INBOX","ВХОДЯЩИЕ"),symbol:"tray"){
            Text(l.text("\(store.book.inbox.count) unprocessed","Неразобранных: \(store.book.inbox.count)")).font(.caption)
            FocusAction(title:l.text("Capture task","Записать задачу"),icon:"plus",action:{openDraft(.task,nil,nil)},primary:true)
            FocusLink(title:l.text("Review inbox","Разобрать входящие"),icon:"tray.full",route:.inbox)
        }
    }
}
struct FocusTimerCard:View{
    @ObservedObject var store:FocusStore
    let l:FocusLanguage
    @Environment(\.scenePhase) private var phase
    @State private var confirmReset=false
    private var session:Session{store.book.cycle.session}
    private var canChoose:Bool{session.phase == .ready || session.phase == .finished}
    private var title:String{
        switch session.phase{
        case .ready:l.text("Start","Старт")
        case .running:l.text("Pause","Пауза")
        case .paused:l.text("Resume","Продолжить")
        case .finished:l.text("Start new session","Новая сессия")
        }
    }
    var body:some View{
        FocusCard(title:l.text("FOCUS SESSION","ФОКУС-СЕССИЯ"),symbol:"timer"){
            if canChoose{
                ViewThatFits(in:.horizontal){
                    HStack(spacing:5){timerType(.focus);timerType(.breakTime)}
                    VStack(spacing:5){timerType(.focus);timerType(.breakTime)}
                }.accessibilityLabel(l.text("Session type","Тип сессии"))
            }else{
                Text(session.kind == .focus ? l.text("Focus","Фокус"):l.text("Break","Перерыв")).font(.caption)
            }
            if let task=store.book.activeTask,session.phase == .running || session.phase == .paused{
                Text(l.text("Session task: ","Задача сессии: ")+task.title).font(.caption)
            }
            if session.phase == .running && phase == .active{
                TimelineView(.periodic(from:.now,by:1)){context in
                    let seconds=session.seconds(at:context.date)
                    clock(seconds)
                        .onChange(of:seconds,initial:true){_,value in if value==0{store.reconcile(at:context.date)}}
                }
            }else{clock(session.seconds(at:Date()))}
            if session.phase == .finished{
                Text(l.text("Session complete. Choose your next action.","Сессия завершена. Выбери следующее действие.")).font(.caption)
            }
            FocusAction(title:title,icon:session.phase == .running ? "pause.fill":"play.fill",action:{store.toggleTimer(at:Date())},primary:true)
            if session.phase == .running || session.phase == .paused{
                FocusAction(title:l.text("Reset session","Сбросить сессию"),icon:"arrow.counterclockwise",action:{confirmReset=true})
            }
            FocusEmpty(text:l.text("Deadline is saved. No background alert or claim of attention.","Срок сохраняется. Нет фонового сигнала или оценки внимания."))
        }.confirmationDialog(l.text("Reset this timer?","Сбросить этот таймер?"),isPresented:$confirmReset,titleVisibility:.visible){
            Button(l.text("Reset","Сбросить"),role:.destructive){store.resetTimer()}
            Button(l.text("Cancel","Отмена"),role:.cancel){}
        }message:{Text(l.text("Tasks and notes are kept.","Задачи и заметки сохраняются."))}
    }
    private func timerType(_ kind:Session.Kind)->some View{
        let selected=session.kind==kind
        return Button{store.chooseTimer(kind)}label:{
            HStack(spacing:4){
                if selected{Image(systemName:"checkmark")}
                Text(kind == .focus ? l.text("Focus 25 min","Фокус 25 мин"):l.text("Break 5 min","Перерыв 5 мин"))
                    .font(.caption).fixedSize(horizontal:true,vertical:false)
            }.frame(maxWidth:.infinity,minHeight:38)
        }.buttonStyle(.bordered).tint(.white).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private func clock(_ seconds:Int)->some View{
        Text(String(format:"%02d:%02d",seconds/60,seconds%60))
            .font(.custom("GraphitePixelDisplay-Regular",size:36,relativeTo:.largeTitle))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth:.infinity)
            .accessibilityLabel(l.text("Time remaining","Осталось"))
            .accessibilityValue(l.text("\(seconds/60) minutes \(seconds%60) seconds","\(seconds/60) мин \(seconds%60) сек"))
    }
}
struct FocusInbox:View{
    @ObservedObject var store:FocusStore;let l:FocusLanguage;let openDraft:FocusOpenDraft
    var body:some View{
        ScrollView{VStack(alignment:.leading,spacing:10){
            FocusAction(title:l.text("Capture task","Записать задачу"),icon:"plus",action:{openDraft(.task,nil,nil)},primary:true)
            if let notice=store.notice{Text(notice.text(l)).font(.caption)}
            FocusCard(title:l.text("READY","К РАБОТЕ"),symbol:"checklist"){
                if store.book.ready.isEmpty{FocusEmpty(text:l.text("Choose tasks from the inbox.","Выбери задачи из входящих."))}
                ForEach(store.book.ready){task in taskLink(task)}
            }
            FocusCard(title:l.text("INBOX","ВХОДЯЩИЕ"),symbol:"tray"){
               if store.book.inbox.isEmpty{FocusEmpty(text:l.text("Inbox is empty.","Входящие пусты."))}
               ForEach(store.book.inbox){task in taskLink(task)}
            }
        }.padding(10).frame(maxWidth:580)}.focusSurface().navigationTitle(l.text("Tasks","Задачи"))
    }
    private func taskLink(_ task:FocusTask)->some View{
        let selected=store.book.nextTaskID==task.id
        return FocusItemLink(title:task.title,subtitle:selected ? l.text("Selected next step","Выбранный следующий шаг"):store.book.projects.first{$0.id==task.projectID}?.title,
                             icon:selected ? "arrow.right.circle.fill":"circle",kind:.task,id:task.id)
    }
}
struct FocusProjects:View{
    @ObservedObject var store:FocusStore;let l:FocusLanguage;let openDraft:FocusOpenDraft
    var body:some View{
        ScrollView{VStack(alignment:.leading,spacing:8){
            FocusAction(title:l.text("New project","Новый проект"),icon:"plus",action:{openDraft(.project,nil,nil)},primary:true)
            if let notice=store.notice{Text(notice.text(l)).font(.caption)}
            let projects=store.book.projects.filter{!$0.archived}
            if projects.isEmpty{FocusEmpty(text:l.text("Projects are optional. Start with one task.","Проекты необязательны. Начни с одной задачи."))}
            ForEach(projects){project in
                let count=store.book.tasks.filter{$0.projectID==project.id && ($0.state == .ready || $0.state == .inbox)}.count
                FocusItemLink(title:project.title,subtitle:l.text("\(count) open tasks","Открытых задач: \(count)"),icon:"folder",kind:.project,id:project.id)
            }
        }.padding(10).frame(maxWidth:580)}.focusSurface().navigationTitle(l.text("Projects","Проекты"))
    }
}
struct FocusNotes:View{
    @ObservedObject var store:FocusStore;let l:FocusLanguage;let openDraft:FocusOpenDraft
    @State private var search=""
    var body:some View{
        ScrollView{VStack(alignment:.leading,spacing:8){
            FocusAction(title:l.text("New note","Новая заметка"),icon:"plus",action:{openDraft(.note,nil,nil)},primary:true)
            if let notice=store.notice{Text(notice.text(l)).font(.caption)}
            #if !os(watchOS)
            TextField(l.text("Find a note","Найти заметку"),text:$search).textFieldStyle(.roundedBorder)
            #endif
            let notes=store.book.notes.filter{!$0.archived && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.text.localizedCaseInsensitiveContains(search))}
                .sorted {a,b in if a.pinned != b.pinned{return a.pinned};return a.modified>b.modified}
            if notes.isEmpty{FocusEmpty(text:l.text("No notes here.","Здесь нет заметок."))}
            ForEach(notes){note in FocusItemLink(title:note.title,subtitle:store.book.projects.first{$0.id==note.projectID}?.title,icon:note.pinned ? "pin":"note.text",kind:.note,id:note.id)}
        }.padding(10).frame(maxWidth:580)}.focusSurface().navigationTitle(l.text("Notes","Заметки"))
    }
}
struct FocusArchived:View{
    @ObservedObject var store:FocusStore;let l:FocusLanguage
    var body:some View{
        ScrollView{VStack(alignment:.leading,spacing:10){
            FocusEmpty(text:l.text("Archive is reversible; no permanent deletion.","Архив обратим, без окончательного удаления."))
            FocusCard(title:l.text("COMPLETED","ГОТОВЫЕ"),symbol:"checkmark.circle"){
                let tasks=store.book.tasks.filter{$0.state == .done}
                if tasks.isEmpty{FocusEmpty(text:l.text("None yet.","Пока нет."))}
                ForEach(tasks){task in FocusItemLink(title:task.title,subtitle:nil,icon:"checkmark.circle",kind:.task,id:task.id)}
            }
            FocusCard(title:l.text("ARCHIVE","АРХИВ"),symbol:"archivebox"){
                let tasks=store.book.tasks.filter{$0.state == .archived}
                let projects=store.book.projects.filter(\.archived)
                let notes=store.book.notes.filter(\.archived)
                if tasks.isEmpty && projects.isEmpty && notes.isEmpty{FocusEmpty(text:l.text("Archive is empty.","Архив пуст."))}
                ForEach(tasks){task in FocusItemLink(title:task.title,subtitle:l.text("Task","Задача"),icon:"circle",kind:.task,id:task.id)}
                ForEach(projects){item in FocusItemLink(title:item.title,subtitle:l.text("Project","Проект"),icon:"folder",kind:.project,id:item.id)}
                ForEach(notes){item in FocusItemLink(title:item.title,subtitle:l.text("Note","Заметка"),icon:"note.text",kind:.note,id:item.id)}
            }
        }.padding(10).frame(maxWidth:580)}.focusSurface().navigationTitle(l.text("Archive","Архив"))
    }
}
struct FocusDetail:View{
    @ObservedObject var store:FocusStore;let l:FocusLanguage;let item:FocusItemRoute;let openDraft:FocusOpenDraft
    var body:some View{
        ScrollView{VStack(alignment:.leading,spacing:9){
            if let notice=store.notice{Text(notice.text(l)).font(.caption)}
            switch item.kind{
            case .task:if let task=store.book.tasks.first(where:{$0.id==item.id}){taskDetail(task)}
            case .note:if let note=store.book.notes.first(where:{$0.id==item.id}){noteDetail(note)}
            case .project:if let project=store.book.projects.first(where:{$0.id==item.id}){projectDetail(project)}
            }
        }.padding(10).frame(maxWidth:580)}.focusSurface().navigationTitle(l.text("Details","Подробности"))
    }
    private func header(_ title:String,_ detail:String)->some View{
        VStack(alignment:.leading,spacing:7){
            Text(title).font(.title2.weight(.semibold))
            if !detail.isEmpty{
                #if os(watchOS)
                Text(detail).font(.body)
                #else
                Text(detail).font(.body).textSelection(.enabled)
                #endif
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    @ViewBuilder private func taskDetail(_ task:FocusTask)->some View{
        header(task.title,task.detail)
        Text(task.state.label(l)).font(.caption).foregroundStyle(.secondary)
        if let project=store.book.projects.first(where:{$0.id==task.projectID}){Text(project.title).font(.caption)}
        if task.state == .inbox || task.state == .ready{
            FocusAction(title:l.text("Make next step","Сделать следующим шагом"),icon:"arrow.right.circle",action:{store.selectNext(task.id)},primary:true)
            FocusAction(title:l.text("Mark done","Готово"),icon:"checkmark.circle",action:{store.taskState(task.id,.done)})
            if task.state == .inbox{FocusAction(title:l.text("Mark ready","К работе"),icon:"checklist",action:{store.taskState(task.id,.ready)})}
        }
        if task.state != .inbox{FocusAction(title:l.text("Return to inbox","Вернуть во входящие"),icon:"tray",action:{store.taskState(task.id,.inbox)})}
        FocusAction(title:l.text("Edit task","Изменить задачу"),icon:"pencil",action:{openDraft(.task,task.id,nil)})
        if task.state != .archived{FocusAction(title:l.text("Archive task","В архив"),icon:"archivebox",action:{store.archive(.task,id:task.id,archived:true)})}
    }
    @ViewBuilder private func noteDetail(_ note:FocusNote)->some View{
        header(note.title,note.text)
        if !note.tags.isEmpty{Text(note.tags.joined(separator:" · ")).font(.caption).foregroundStyle(.secondary)}
        FocusAction(title:l.text("Edit note","Изменить заметку"),icon:"pencil",action:{openDraft(.note,note.id,nil)},primary:true)
        FocusAction(title:note.archived ? l.text("Restore note","Восстановить заметку"):l.text("Archive note","В архив"),icon:"archivebox",
                    action:{store.archive(.note,id:note.id,archived:!note.archived)})
    }
    @ViewBuilder private func projectDetail(_ project:FocusProject)->some View{
        header(project.title,project.detail)
        FocusAction(title:l.text("Edit project","Изменить проект"),icon:"pencil",action:{openDraft(.project,project.id,nil)})
        if !project.archived{
            FocusAction(title:l.text("Add task","Добавить задачу"),icon:"plus",action:{openDraft(.task,nil,project.id)},primary:true)
            FocusAction(title:l.text("Add note","Добавить заметку"),icon:"note.text",action:{openDraft(.note,nil,project.id)})
        }
        FocusCard(title:l.text("TASKS & NOTES","ЗАДАЧИ И ЗАМЕТКИ"),symbol:"folder"){
            ForEach(store.book.tasks.filter{$0.projectID==project.id && $0.state != .archived}){task in
                FocusItemLink(title:task.title,subtitle:task.state.label(l),icon:"circle",kind:.task,id:task.id)
            }
            ForEach(store.book.notes.filter{$0.projectID==project.id && !$0.archived}){note in
                FocusItemLink(title:note.title,subtitle:nil,icon:"note.text",kind:.note,id:note.id)
            }
        }
        FocusAction(title:project.archived ? l.text("Restore project","Восстановить проект"):l.text("Archive project","В архив"),icon:"archivebox",
            action:{store.archive(.project,id:project.id,archived:!project.archived)})
        FocusEmpty(text:l.text("Archiving a project keeps its tasks and notes.","Архив проекта сохраняет его задачи и заметки."))
    }
}
struct FocusEditor:View{
    @ObservedObject var store:FocusStore;let l:FocusLanguage
    @Environment(\.dismiss) private var dismiss
    @State private var discard=false
    var body:some View{
        NavigationStack{
            ScrollView{VStack(alignment:.leading,spacing:8){
                if let draft=store.draft{
                    Text(draft.kind == .task ? l.text("TASK","ЗАДАЧА"):draft.kind == .note ? l.text("NOTE","ЗАМЕТКА"):l.text("PROJECT","ПРОЕКТ"))
                        .font(.custom("GraphitePixelDisplay-Regular",size:17,relativeTo:.headline))
                    TextField(l.text("Title","Название"),text:Binding(get:{store.draft?.title ?? ""},set:{v in store.updateDraft{$0.title=String(v.prefix(FocusBook.maxTitle))}}))
                    #if !os(watchOS)
                    .textFieldStyle(.roundedBorder)
                    #endif
                    Text(l.text("Details (optional)","Подробности (необязательно)")).font(.caption)
                    #if os(watchOS)
                    TextField(l.text("Details","Подробности"),text:Binding(get:{store.draft?.body ?? ""},set:{v in store.updateDraft{$0.body=String(v.prefix(FocusBook.maxBody))}}))
                    #else
                    TextEditor(text:Binding(get:{store.draft?.body ?? ""},set:{v in store.updateDraft{$0.body=String(v.prefix(FocusBook.maxBody))}}))
                        .frame(minHeight:120).scrollContentBackground(.hidden).background(.white.opacity(0.08))
                        .accessibilityLabel(l.text("Details","Подробности"))
                    #endif
                    if draft.kind != .project{
                        Picker(l.text("Project","Проект"),selection:Binding<UUID?>(get:{store.draft?.projectID},set:{v in store.updateDraft{$0.projectID=v}})){
                            Text(l.text("No project","Без проекта")).tag(UUID?.none)
                            ForEach(store.book.projects.filter{!$0.archived || $0.id==draft.projectID}){p in Text(p.title).tag(Optional(p.id))}
                        }
                        #if os(watchOS)
                        .pickerStyle(.navigationLink)
                        #endif
                    }
                    if let notice=store.notice{Text(notice.text(l)).font(.caption)}
                    FocusEmpty(text:store.draftDirty ? l.text("Draft not yet saved to disk.","Черновик пока не записан."):l.text("Draft saved as you type. Close to continue later.","Черновик сохраняется при вводе. Можно продолжить позже."))
                    FocusAction(title:l.text("Save","Сохранить"),icon:"checkmark",action:{if store.saveDraft(){dismiss()}},primary:true)
                        .disabled(!draft.canSave)
                    FocusAction(title:l.text("Continue later","Продолжить позже"),icon:"square.and.arrow.down",action:{dismiss()})
                        .disabled(store.draftDirty)
                    Button(l.text("Discard draft","Удалить черновик"),role:.destructive){discard=true}
                        .frame(maxWidth:.infinity,minHeight:44)
                }else{FocusEmpty(text:l.text("No draft.","Нет черновика."))}
            }.padding(10).frame(maxWidth:580)}.focusSurface().navigationTitle(l.text("Draft","Черновик"))
            .confirmationDialog(l.text("Discard unsaved draft?","Удалить черновик?"),isPresented:$discard,titleVisibility:.visible){
                Button(l.text("Discard draft","Удалить черновик"),role:.destructive){if store.discardDraft(){dismiss()}}
                Button(l.text("Cancel","Отмена"),role:.cancel){}
            }message:{Text(l.text("Saved tasks and notes are not deleted.","Сохранённые задачи и заметки не удаляются."))}
        }.preferredColorScheme(.dark)
    }
}
#if !os(watchOS)
struct FocusDocument:FileDocument{
    static var readableContentTypes:[UTType]{[.json]}
    let data:Data
    init(_ data:Data){self.data=data}
    init(configuration:ReadConfiguration)throws{guard let bytes=configuration.file.regularFileContents,bytes.count<=FocusBook.maxBytes else{throw FocusProblem.limit};data=bytes}
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper{FileWrapper(regularFileWithContents:data)}
}
#endif
struct FocusSettings:View{
    @ObservedObject var store:FocusStore;let l:FocusLanguage
    @AppStorage("focus-contrast-v1") private var contrast=false
    #if !os(watchOS)
    @State private var exporting=false
    @State private var importing=false
    @State private var document:FocusDocument?
    @State private var recoveryExport=false
    @State private var pending:FocusArchive?
    @State private var preview=false
    #endif
    var body:some View{
        ScrollView{VStack(alignment:.leading,spacing:10){
            FocusCard(title:l.text("DISPLAY","ОФОРМЛЕНИЕ"),symbol:"circle.lefthalf.filled"){
                Toggle(l.text("Pure black background","Чёрный фон"),isOn:$contrast)
                FocusEmpty(text:l.text("Body text uses system accessibility sizes.","Основной текст использует системные размеры."))
            }
            FocusCard(title:l.text("SESSION RECORD","СЕССИИ"),symbol:"timer"){
                Text(l.text("Completed focus timers today: \(store.completedToday(at:Date()))","Завершённых таймеров сегодня: \(store.completedToday(at:Date()))"))
                FocusEmpty(text:l.text("Only timer deadlines, not measured attention.","Только сроки таймера, не измерение внимания."))
            }
            FocusCard(title:l.text("DATA & TRANSFER","ДАННЫЕ И ПЕРЕНОС"),symbol:"lock.shield"){
                FocusEmpty(text:l.text("Independent local data on this device. No account, sync, network, or access to other apps.","Отдельные локальные данные. Нет аккаунта, синхронизации, сети или доступа к другим приложениям."))
                #if !os(watchOS)
                FocusAction(title:l.text("Export projects, tasks, notes","Экспорт проектов, задач, заметок"),icon:"square.and.arrow.up",action:{
                    do{document=FocusDocument(try store.book.archive().data());recoveryExport=false;exporting=true}catch{store.notice = .limit}
                }).disabled(store.bookBlocked)
                FocusAction(title:l.text("Import chosen JSON","Импорт выбранного JSON"),icon:"square.and.arrow.down",action:{pending=nil;importing=true}).disabled(store.bookBlocked)
                FocusEmpty(text:l.text("Only a file you select. Focus v1 and legacy Notes v2 supported. Existing records are never overwritten. Active timer, history and draft excluded.","Только выбранный файл. Focus v1 и прежний блокнот v2. Записи не перезаписываются. Таймер, история и черновик исключены."))
                if store.bookBlocked{
                    FocusAction(title:l.text("Export preserved raw file","Экспорт сохранённого файла"),icon:"doc",action:{
                        if let bytes=store.recoveryCopy(){document=FocusDocument(bytes);recoveryExport=true;exporting=true}
                    })
                    FocusEmpty(text:l.text("This copies the unreadable file for recovery without repairing it. Keep the original app data; choose a private location.","Копия нечитаемого файла для восстановления без ремонта. Сохрани данные приложения и выбери личное расположение."))
                }
                #else
                FocusEmpty(text:l.text("File import/export is on iPhone or Mac. Watch data stays independent.","Импорт и экспорт на iPhone или Mac. Данные Watch независимы."))
                if store.bookBlocked{FocusEmpty(text:l.text("Keep the app installed; the unreadable file is retained. No reset is performed.","Не удаляй приложение: нечитаемый файл сохранён. Сброс не выполняется."))}
                #endif
            }
            if let notice=store.notice{Text(notice.text(l)).font(.caption)}
        }.padding(10).frame(maxWidth:580)}.focusSurface().navigationTitle(l.text("Settings","Настройки"))
        #if !os(watchOS)
        .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:recoveryExport ? "Macintosh-Focus-Recovery":"Macintosh-Focus"){
            if case .failure=$0{store.notice = .storage}
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json],allowsMultipleSelection:false){result in
            do{
                guard let url=try result.get().first else{throw FocusProblem.malformed}
                pending=try FocusArchive.decode(FocusDisk.readChosenFile(url));preview=true
            }catch{store.notice = .invalid}
        }
        .confirmationDialog(l.text("Merge imported records?","Объединить импортированные записи?"),isPresented:$preview,titleVisibility:.visible){
            Button(l.text("Merge","Объединить")){if let pending{store.importArchive(pending)};pending=nil}
            Button(l.text("Cancel","Отмена"),role:.cancel){pending=nil}
        }message:{
            if let pending{Text(l.text("Projects: \(pending.projects.count), tasks: \(pending.tasks.count), notes: \(pending.notes.count). A conflict preserves existing data.","Проекты: \(pending.projects.count), задачи: \(pending.tasks.count), заметки: \(pending.notes.count). При конфликте данные сохраняются."))}
        }
        #endif
    }
}
