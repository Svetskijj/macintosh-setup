import SwiftUI
import Foundation

// Artwork is injected by the host. This file contains no mascot images and
// reads no Photos, health, camera, notification or system input.
struct HappyMacPlayground<Pet:View>: View {
    private let pet: (HMPMood,Int,Int?)->Pet
    private let openModule:(MobileRoute)->Void
    private let chooseTimer:(Session.Kind)->Bool
    @AppStorage("happyMac-custom-scenarios-v1") private var scenarioData=Data()
    @State private var showCustom=false
    @State private var editingScenario:HMPUserScenario?
    @State private var deleteScenario:HMPUserScenario?
    @State private var showDeleteConfirmation=false
    @State private var scenarioNotice=""
    @State private var runner=HMPScenarioRunner()
    @AppStorage("petMotionEnabled") private var petMotion=true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("happyMac.play.records.enabled.v1") private var saveRecords=false
    @AppStorage("happyMac.play.record.reaction.v1") private var bestReaction=0
    @AppStorage("happyMac.play.record.memory.v1") private var bestMemory=0
    @AppStorage("happyMac.play.record.feedHits.v1") private var bestHits=0
    @AppStorage("happyMac.play.record.feedTime.v1") private var bestFeedTime=0
    @State private var game=HMPGame(seed:UInt64.random(in:UInt64.min...UInt64.max))
    @State private var readyTask:Task<Void,Never>?
    @State private var careTask:Task<Void,Never>?
    @State private var care=HMPCareState()
    @State private var showPresets=false
    @State private var showRecords=false
    @State private var dropProgress:CGFloat=0
    @State private var dragX:CGFloat=0
    @State private var dragY:CGFloat=0
    @State private var dragMood:HMPMood?
    @State private var gazeIndex:Int?
    @State private var showGestures=false
    @State private var gestureGate=PetGestureGate()
    @State private var hapticToken=0
    @State private var gameTouchReplay=0
    @AppStorage("pet-haptics-v1") private var petHaptics=false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var careColumns:[GridItem]{Array(repeating:GridItem(.flexible(),spacing:5),count:dynamicTypeSize.isAccessibilitySize ? 1:2)}
    private var actionHeight:CGFloat{
        #if os(watchOS)
        38
        #else
        44
        #endif
    }

    init(openModule:@escaping (MobileRoute)->Void = {_ in},chooseTimer:@escaping (Session.Kind)->Bool = {_ in false},@ViewBuilder pet:@escaping (HMPMood,Int,Int?)->Pet) {
        self.openModule=openModule;self.chooseTimer=chooseTimer;self.pet=pet
    }

    private var now:Int64 { Int64(ProcessInfo.processInfo.systemUptime*1000) }
    private var puppetMood:HMPMood { dragMood ?? (game.mode == .care ? care.mood:game.mood) }
    private var replay:Int{game.mode == .care ? care.replay:game.attempts+game.entered+game.memoryLevel+gameTouchReplay}
    private var animateEffects:Bool{PetMotionPolicy.allowed(visible:true,active:scenePhase == .active,userEnabled:petMotion,reduceMotion:reduceMotion)}
    private var petSize:CGFloat {
        #if os(watchOS)
        77
        #else
        122
        #endif
    }

    var body: some View {
        ScrollView {
            VStack(spacing:8) {
                HStack {
                    Text("Happy Mac").font(.headline)
                    Spacer(minLength:2)
                    Text(game.mode.title).font(.caption2).foregroundStyle(.secondary)
                }.accessibilityElement(children:.combine)
                modePicker
                petStage
                Text(status).font(.caption).multilineTextAlignment(.center)
                    .frame(maxWidth:.infinity,minHeight:31)
                    .accessibilityLabel("Статус: "+status)
                controls
                if let result=game.result { resultCard(result) }
                Button{showRecords.toggle()}label:{HStack{Text("Рекорды игр");Spacer();Image(systemName:showRecords ? "chevron.up":"chevron.down")}}.font(.caption2).buttonStyle(.plain)
                if showRecords {
                    if saveRecords { records }
                    Toggle("Хранить рекорды",isOn:$saveRecords).font(.caption)
                        .onChange(of:saveRecords){ _,enabled in if !enabled {clearRecords()} }
                        .accessibilityHint("По умолчанию выключено. Только локальные рекорды на этом устройстве. Отключение стирает рекорды.")
                }
            }.padding(.horizontal,6).padding(.bottom,8)
        }
        .sensoryFeedback(.selection,trigger:hapticToken){_,_ in petHaptics && scenePhase == .active}
        .sheet(item:$editingScenario){item in
            HMPScenarioEditor(scenario:item){edited in
                saveScenario(edited)
            }
        }
        .confirmationDialog("Удалить свой сценарий?",isPresented:$showDeleteConfirmation,titleVisibility:.visible){
            Button("Удалить",role:.destructive){if let item=deleteScenario{removeScenario(item)};deleteScenario=nil}
            Button("Отмена",role:.cancel){deleteScenario=nil}
        }message:{Text("Удаляется только выбранный пользовательский сценарий. Остальные данные не меняются.")}
        .onDisappear { pause() }
        .onChange(of:editingScenario?.id){_,id in if id != nil{pause()}}
        .onChange(of:scenePhase){_,phase in if phase != .active { pause() }}
        .onChange(of:reduceMotion){_,enabled in if enabled{gazeIndex=nil;dragX=0;dragY=0}}
        .onChange(of:petMotion){_,enabled in if !enabled{gazeIndex=nil;dragX=0;dragY=0}}
        .onChange(of:game.result){_,result in if let result {remember(result)}}
    }

    private var modePicker:some View {
        LazyVGrid(columns:careColumns,spacing:5) {
            ForEach(HMPMode.allCases) { mode in
                Button {
                    cancelTasks();care.cancel();runner.cancel();dragMood=nil;gazeIndex=nil;gestureGate.reset();game.select(mode)
                } label: {
                    Text(mode.title).font(.caption2.weight(.semibold))
                        .frame(maxWidth:.infinity,minHeight:actionHeight)
                }
                .buttonStyle(.bordered)
                .tint(game.mode==mode ? Color.gray : Color.secondary)
                .accessibilityAddTraits(game.mode==mode ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var petStage:some View {
        if game.mode == .care {
            PetGestureSurface(single:{handleCareGesture(.single)},double:{handleCareGesture(.double)},long:{handleCareGesture(.long)},dragChanged:{translation in
                guard !care.asleep,scenePhase == .active else{return}
                if dragMood==nil{careTask?.cancel();care.cancel(toIdle:false);gestureGate.reset();dragMood=care.mood}
                gazeIndex=animateEffects ? PetGaze.index(x:translation.width,y:translation.height):nil
                dragX=animateEffects ? min(23,max(-23,translation.width)):0
                dragY=animateEffects ? min(9,max(-9,translation.height)):0
            },dragEnded:{translation in
                let direction=PetGaze.index(x:translation.width,y:translation.height)
                let didDrag=dragMood != nil
                dragMood=nil;gazeIndex=nil;dragX=0;dragY=0
                if didDrag {handleCareGesture(.dragEnd,direction:direction)}
            },cancelDrag:{
                if dragMood != nil{dragMood=nil;gazeIndex=nil;dragX=0;dragY=0;care.cancel()}
            }){petArt}
            .accessibilityElement(children:.ignore).accessibilityAddTraits(.isButton)
            .accessibilityLabel("Питомец")
            .accessibilityHint("Коснись для приветствия; удержи для сна. Доступны команды через действия.")
            .accessibilityAction(.default){handleCareGesture(.single)}
            .accessibilityAction(named:Text("Играть")){handleCareGesture(.double)}
            .accessibilityAction(named:Text("Спать")){handleCareGesture(.long)}
            #if !os(watchOS)
            .accessibilityAction(named:Text("Бежать влево")){handleCareGesture(.dragEnd,direction:12)}
            .accessibilityAction(named:Text("Бежать вправо")){handleCareGesture(.dragEnd,direction:4)}
            #endif
            .frame(maxWidth:.infinity)
        }else{
            // The real reaction game must never wait for double-tap detection.
            Button(action:touchPet){petArt}.buttonStyle(.plain)
                .accessibilityLabel(game.mode == .reaction ? "Нажать в игре Реакция":"Питомец")
        }
    }
    private var petArt:some View {
        pet(puppetMood,replay,gazeIndex)
            .frame(width:petSize,height:petSize)
            .overlay(alignment:.topLeading){
                if game.mode == .care && care.mood == .eating && animateEffects {
                    Text("◆").font(.system(.caption2,design:.monospaced).weight(.bold))
                        .offset(x:petSize*(0.1+dropProgress*0.4),y:petSize*(0.03+dropProgress*0.35))
                        .opacity(1-dropProgress*0.7).accessibilityHidden(true)
                }
            }
            .offset(x:animateEffects ? dragX:0,y:animateEffects ? dragY:0)
            .frame(width:petSize+46).frame(minHeight:petSize+10)
    }
    private func handleCareGesture(_ gesture:PetLocalGesture,direction:Int?=nil){
        guard game.mode == .care,gestureGate.accept(now:now,active:scenePhase == .active) else{return}
        if petHaptics{hapticToken &+= 1}
        beginCare(PetCareGesturePolicy.action(gesture,asleep:care.asleep,direction:direction))
    }
    private var status:String {
        switch game.mode {
        case .care: return care.text
        case .reaction:
            switch game.phase {
            case .reactionWaiting: return "Жди сигнала. Не нажимай!"
            case .reactionReady: return "ЖМИ!"
            case .finished: return "Раунд завершён."
            default: return "Нажми старт и жди сигнала."
            }
        case .memory:
            switch game.phase {
            case .memoryShow: return "Запомни ряд. Уровень \(game.memoryLevel+1)."
            case .memoryInput: return "Повтори ряд: \(game.entered)/\(game.sequence.count)"
            default: return "Повтори ряд из трёх символов."
            }
        case .feed:
            switch game.phase {
            case .feed: return "Лови пиксель: \(game.attempts)/\(HMPGame.feedRounds). Попадания: \(game.hits)"
            default: return "Поймай 10 пикселей. И точность, и время."
            }
        }
    }

    @ViewBuilder private var controls:some View {
        switch game.mode {
        case .care:
            careControls
        case .reaction:
            if game.phase == .reactionWaiting || game.phase == .reactionReady {
                Button {
                    game.reactionTap(now:now);readyTask?.cancel();readyTask=nil
                } label: {
                    Text(game.phase == .reactionReady ? "ЖМИ!" : "Жди")
                        .font(.headline).frame(maxWidth:.infinity,minHeight:44)
                }.buttonStyle(.borderedProminent).tint(game.phase == .reactionReady ? .green : .gray)
                    .accessibilityHint("Нажатие до сигнала завершит раунд.")
            } else { startButton }
        case .memory:
            if game.phase == .memoryShow {
                HStack(spacing:3) {
                    ForEach(Array(game.sequence.enumerated()),id:\.offset) { _,sym in
                        Text(sym.glyph).font(.headline.monospaced()).accessibilityLabel(sym.label)
                    }
                }.accessibilityElement(children:.combine)
                Button("Скрыть и повторить"){game.hideMemory()}.font(.caption2).buttonStyle(.borderedProminent).tint(.gray)
            } else if game.phase == .memoryInput {
                HStack(spacing:3) {
                    ForEach(HMPSymbol.allCases) { s in
                        Button { game.memoryTap(s) } label: {Text(s.glyph).font(.title3).frame(maxWidth:.infinity,minHeight:actionHeight)}
                            .buttonStyle(.bordered)
                            .accessibilityLabel(s.label)
                    }
                }
            } else {startButton}
        case .feed:
            if game.phase == .feed {
                HStack(spacing:3) {
                    ForEach(0..<3) {slot in
                        Button { game.feedTap(slot,now:now) } label: {
                            Text(slot==game.target ? "◆" : "·")
                                .font(.title3.monospaced().weight(.bold))
                                .frame(maxWidth:.infinity,minHeight:40)
                        }.buttonStyle(.bordered)
                            .accessibilityLabel(slot==game.target ? "Пиксель, позиция \(slot+1)" : "Пусто, позиция \(slot+1)")
                    }
                }
            } else {startButton}
        }
    }

    private var careControls:some View {
        VStack(spacing:6){
            LazyVGrid(columns:careColumns,spacing:5){
                ForEach([HMPCareAction.feed,.stretch,.play,.work,.rest,care.asleep ? .wake:.sleep]) { action in
                    Button{beginCare(action)}label:{
                        Label(action.title,systemImage:action.symbol).font(.caption2)
                            .lineLimit(1).minimumScaleFactor(0.65)
                            .frame(maxWidth:.infinity,minHeight:actionHeight)
                    }.buttonStyle(.bordered)
                }
            }
            Button{showGestures.toggle()}label:{HStack{Label("Жесты питомца",systemImage:"hand.tap");Spacer();Image(systemName:showGestures ? "chevron.up":"chevron.down")}.font(.caption2.weight(.semibold)).frame(minHeight:actionHeight)}
                .buttonStyle(.plain).accessibilityValue(showGestures ? "Развёрнуто":"Свёрнуто")
            if showGestures{
                #if os(watchOS)
                Text("Касание — приветствие. Удержание — сон.").font(.caption2)
                #else
                Text("Касание — приветствие. Два касания — игра. Удержание — сон. Перетащи питомца — взгляд и движение.").font(.caption2)
                #endif
                Button(care.asleep ? "Разбудить":"Погладить"){handleCareGesture(.single)}
                    .buttonStyle(.bordered).frame(minHeight:actionHeight)
                #if !os(watchOS)
                HStack{
                    Button("Влево"){handleCareGesture(.dragEnd,direction:12)}.buttonStyle(.bordered)
                    Button("Вправо"){handleCareGesture(.dragEnd,direction:4)}.buttonStyle(.bordered)
                }.frame(minHeight:actionHeight)
                #endif
            }
            if care.fedPixels>0 {Text("Пиксельных угощений: \(care.fedPixels)").font(.caption2).foregroundStyle(.secondary)}
            Button{showPresets.toggle()}label:{
                HStack{Label("Сценарии",systemImage:"square.grid.2x2");Spacer();Image(systemName:showPresets ? "chevron.up":"chevron.down")}.font(.caption2.weight(.semibold))
            }.buttonStyle(.plain)
            if showPresets {
                LazyVGrid(columns:careColumns,spacing:5){
                    ForEach(HMPCarePreset.allCases){preset in
                        Button{choosePreset(preset)}label:{
                            Label(preset.title,systemImage:preset.symbol).font(.caption2)
                                .lineLimit(1).minimumScaleFactor(0.65)
                                .frame(maxWidth:.infinity,minHeight:actionHeight)
                        }.buttonStyle(.bordered)
                         .accessibilityAddTraits(care.preset==preset ? .isSelected:[])
                    }
                }
            }
            if let preset=care.preset {
                Button("Копировать сценарий"){editingScenario=HMPUserScenario.copy(of:preset)}
                    .font(.caption2).buttonStyle(.bordered)
                if let route=preset.destination{
                    Button(route == .timer ? "Открыть таймер":"Открыть инструменты"){
                        openModule(route)
                    }.font(.caption2).buttonStyle(.borderedProminent).tint(.gray)
                    Text("Сценарий сам не запускает таймер или другие действия.").font(.caption2).foregroundStyle(.secondary)
                }
            }
            customScenarioControls
        }
    }
    private var scenarioStore:HMPScenarioStore?{try? HMPScenarioStore.decode(scenarioData)}
    @ViewBuilder private var customScenarioControls:some View{
        Button{showCustom.toggle()}label:{HStack{Label("Мои сценарии",systemImage:"list.bullet.rectangle");Spacer();Image(systemName:showCustom ? "chevron.up":"chevron.down")}.font(.caption2.weight(.semibold))}
            .buttonStyle(.plain)
        if showCustom{
            if let store=scenarioStore{
                Button("Новый сценарий"){
                    editingScenario=HMPUserScenario(name:"",steps:[.init(kind:.petAction,value:HMPCareAction.greet.rawValue)])
                }.buttonStyle(.bordered).font(.caption2).disabled(store.scenarios.count>=HMPScenarioStore.maxScenarios)
                ForEach(Array(store.scenarios.enumerated()),id:\.element.id){i,item in
                    VStack(alignment:.leading,spacing:3){
                        Button(item.name){runner.cancel();_ = runner.start(item)}
                            .buttonStyle(.borderedProminent).tint(.gray).font(.caption2)
                        HStack{
                            Button{moveScenario(item,-1)}label:{Image(systemName:"arrow.up")}.accessibilityLabel("Поднять сценарий").disabled(i==0)
                            Button{moveScenario(item,1)}label:{Image(systemName:"arrow.down")}.accessibilityLabel("Опустить сценарий").disabled(i==store.scenarios.count-1)
                            Spacer(minLength:0)
                            Button{editingScenario=item}label:{Image(systemName:"pencil")}.accessibilityLabel("Редактировать сценарий")
                            Button(role:.destructive){deleteScenario=item;showDeleteConfirmation=true}label:{Image(systemName:"trash")}.accessibilityLabel("Удалить сценарий")
                        }.font(.caption2).buttonStyle(.bordered)
                    }.padding(3).overlay(Rectangle().stroke(.foreground.opacity(0.25),lineWidth:1))
                }
            }else{
                Text("Не удалось прочитать сценарии. Сохранённые данные не изменены.").font(.caption2)
            }
            if !scenarioNotice.isEmpty{Text(scenarioNotice).font(.caption2).foregroundStyle(.secondary)}
        }
        if let scenario=runner.scenario{
            VStack(alignment:.leading,spacing:4){
                Text(scenario.name).font(.caption2.weight(.bold)).lineLimit(1)
                if let next=runner.next {
                    Text("Шаг \(runner.index+1)/\(scenario.steps.count): "+next.title).font(.caption2)
                    Button(care.pending ? "Подожди":"Выполнить шаг"){executeScenarioStep()}.buttonStyle(.borderedProminent).tint(.gray).font(.caption2).disabled(care.pending)
                    Button("Отмена"){runner.cancel();careTask?.cancel();care.cancel()}.font(.caption2)
                }else{Text("Сценарий завершён").font(.caption2);Button("Закрыть"){runner.cancel()}.font(.caption2)}
            }.padding(5).overlay(Rectangle().stroke(.foreground.opacity(0.3),lineWidth:1))
        }
    }
    private func saveScenario(_ item:HMPUserScenario)->Bool{
        guard var store=scenarioStore else{scenarioNotice="Сохранённые данные повреждены; не изменены.";return false}
        do{try store.save(item);scenarioData=try store.encode();editingScenario=nil;scenarioNotice="Сохранено.";return true}
        catch{scenarioNotice="Не удалось сохранить: проверь имя и шаги.";return false}
    }
    private func moveScenario(_ item:HMPUserScenario,_ delta:Int){
        guard var store=scenarioStore else{return}
        store.move(id:item.id,delta:delta)
        if let data=try? store.encode(){scenarioData=data}
    }
    private func removeScenario(_ item:HMPUserScenario){
        guard var store=scenarioStore else{return}
        if runner.scenario?.id==item.id{runner.cancel()}
        store.delete(id:item.id)
        if let data=try? store.encode(){scenarioData=data;scenarioNotice="Сценарий удалён."}
    }
    private func executeScenarioStep(){
        guard !care.pending,let step=runner.executeNext() else{return}
        if let action=step.action{beginCare(action)}
        else if let preset=step.preset{choosePreset(preset)}
        else if let kind=step.timer{
            let selected=chooseTimer(kind)
            scenarioNotice=selected ? "Выбран режим таймера. Запуск — в таймере.":"Действующий таймер не изменён."
            openModule(.timer)
        }else if let module=step.module{openModule(module.route)}
    }

    private var startButton:some View {
        Button(game.phase == .finished ? "Ещё раз" : "Старт") {
            cancelTasks();game.begin(now:now)
            if game.mode == .reaction {
                let ms=max(Int64(0),game.reactionDue-now)
                readyTask=Task { @MainActor in
                    do {try await Task.sleep(nanoseconds:UInt64(ms)*1_000_000)} catch {return}
                    guard !Task.isCancelled,game.mode == .reaction,game.phase == .reactionWaiting else{return}
                    // Rounded uptime can very occasionally yield one ms early.
                    let remaining=game.reactionDue-now
                    if remaining>0 {
                        do{try await Task.sleep(nanoseconds:UInt64(remaining)*1_000_000)}catch{return}
                    }
                    guard !Task.isCancelled else{return}
                    game.showReady(now:max(now,game.reactionDue))
                }
            }
        }.buttonStyle(.borderedProminent).tint(.gray).font(.caption)
    }

    private func resultCard(_ r:HMPResult)->some View {
        let text:String
        switch r {
        case .tooEarly:text="Рановато. Попробуй ещё."
        case .reaction(let ms):text="Реакция: \(ms) мс"
        case .memory(let level):text="Пройдено уровней: \(level)/4"
        case .pixels(let hits,let attempts,let ms):
            text="Поймано \(hits)/\(attempts) за \(String(format:"%.1f",Double(ms)/1000)) с"
        }
        return Text(text).font(.caption.weight(.bold)).multilineTextAlignment(.center)
            .frame(maxWidth:.infinity).padding(5).background(.quaternary,in:RoundedRectangle(cornerRadius:8))
    }
    private var records:some View {
        VStack(alignment:.leading,spacing:2) {
            if bestReaction>0 {Text("Реакция: \(bestReaction) мс")}
            if bestMemory>0 {Text("Память: \(bestMemory)/4")}
            if bestHits>0 {Text("Пиксели: \(bestHits)/10")}
            if bestReaction==0 && bestMemory==0 && bestHits==0 {Text("Пока нет рекордов")}
        }.font(.caption2).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading)
    }
    private func clearRecords(){bestReaction=0;bestMemory=0;bestHits=0;bestFeedTime=0}
    private func remember(_ r:HMPResult){
        guard saveRecords else{return}
        switch r {
        case .reaction(let ms): if ms>0 && (bestReaction==0 || ms<bestReaction){bestReaction=ms}
        case .memory(let l): bestMemory=max(bestMemory,l)
        case .pixels(let hits,_,let ms):
            if hits>bestHits || (hits==bestHits && hits>0 && (bestFeedTime==0 || ms<bestFeedTime)){bestHits=hits;bestFeedTime=ms}
        case .tooEarly:break
        }
    }
    private func touchPet(){
        if game.mode == .reaction {game.reactionTap(now:now);if game.phase == .finished {readyTask?.cancel();readyTask=nil};return}
        if game.mode == .care{handleCareGesture(.single)}
        else if scenePhase == .active,gestureGate.accept(now:now,active:true){
            // Preserve the actual game state; replay its current authored pose.
            gameTouchReplay &+= 1
            if petHaptics{hapticToken &+= 1}
        }
    }
    private func beginCare(_ action:HMPCareAction){
        careTask?.cancel();dragMood=nil;gazeIndex=nil;dragX=0;dragY=0
        let token=care.begin(action,now:now)
        runCare(token)
    }
    private func choosePreset(_ preset:HMPCarePreset){
        careTask?.cancel();dragMood=nil;gazeIndex=nil;dragX=0;dragY=0
        let token=care.choose(preset,now:now)
        runCare(token)
    }
    private func runCare(_ token:Int){
        dropProgress=0
        if care.mood == .eating && animateEffects{
            withAnimation(.easeInOut(duration:0.65)){dropProgress=1}
        }
        guard care.pending else{return}
        careTask=Task { @MainActor in
            while !Task.isCancelled,game.mode == .care,scenePhase == .active {
                guard let delay=care.advance(token:token,now:now) else{return}
                do{try await Task.sleep(nanoseconds:UInt64(delay)*1_000_000)}catch{return}
            }
        }
    }
    private func cancelTasks(){readyTask?.cancel();readyTask=nil;careTask?.cancel();careTask=nil}
    private func pause(){
        cancelTasks();game.reset();care.cancel();runner.cancel();dragX=0;dragY=0;dragMood=nil;gazeIndex=nil;gestureGate.reset();dropProgress=0
    }
}


// MARK: - Local scenario editor; staging until explicit Save
struct HMPScenarioEditor:View {
    @State private var draft:HMPUserScenario
    let onSave:(HMPUserScenario)->Bool
    @State private var saveFailed=false
    @Environment(\.dismiss) private var dismiss
    @State private var selection=HMPScenarioStep.choices[0].id
    init(scenario:HMPUserScenario,onSave:@escaping(HMPUserScenario)->Bool){
        _draft=State(initialValue:scenario);self.onSave=onSave
    }
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:8) {
                    Text("СЦЕНАРИЙ").font(.custom("GraphitePixelDisplay-Regular",size:15,relativeTo:.headline))
                    TextField("Название",text:$draft.name)
                        .onChange(of:draft.name){_,value in
                            let cleaned=String(value.unicodeScalars.filter{!CharacterSet.controlCharacters.contains($0)})
                            if cleaned.count>HMPUserScenario.maxNameCharacters{draft.name=String(cleaned.prefix(HMPUserScenario.maxNameCharacters))}
                            else if cleaned != value{draft.name=cleaned}
                        }
                    Text("Шаги: \(draft.steps.count)/\(HMPUserScenario.maxSteps)").font(.caption2)
                    ForEach(Array(draft.steps.enumerated()),id:\.offset){i,step in
                        VStack(alignment:.leading,spacing:2){
                            Text("\(i+1). "+step.title).font(.caption2)
                            HStack{
                                Button{move(i,-1)}label:{Image(systemName:"arrow.up")}.accessibilityLabel("Поднять шаг").disabled(i==0)
                                Button{move(i,1)}label:{Image(systemName:"arrow.down")}.accessibilityLabel("Опустить шаг").disabled(i==draft.steps.count-1)
                                Spacer(minLength:0)
                                Button(role:.destructive){draft.steps.remove(at:i)}label:{Image(systemName:"minus.circle")}.accessibilityLabel("Убрать шаг")
                            }.font(.caption).buttonStyle(.bordered)
                        }.padding(4).overlay(Rectangle().stroke(.foreground.opacity(0.25),lineWidth:1))
                    }
                    Picker("Добавить шаг",selection:$selection){
                        ForEach(HMPScenarioStep.choices){step in Text(step.title).tag(step.id)}
                    }
                    #if os(watchOS)
                    .pickerStyle(.navigationLink)
                    #else
                    .pickerStyle(.menu)
                    #endif
                    Button("Добавить"){
                        if let choice=HMPScenarioStep.choices.first(where:{$0.id==selection}),draft.steps.count<HMPUserScenario.maxSteps{draft.steps.append(choice)}
                    }.buttonStyle(.bordered).disabled(draft.steps.count>=HMPUserScenario.maxSteps)
                    Text("До 6 шагов. Переход в модуль или выбор таймера — только последний шаг. Каждый шаг выполняется вручную.").font(.caption2).foregroundStyle(.secondary)
                    if !draft.valid {Text("Проверь имя и порядок шагов.").font(.caption2).foregroundStyle(.secondary)}
                    if saveFailed{Text("Не удалось сохранить. Проверь лимит сценариев.").font(.caption2)}
                    Button("Сохранить"){if draft.valid{saveFailed = !onSave(draft)}}.buttonStyle(.borderedProminent).tint(.gray).disabled(!draft.valid)
                    Button("Отмена"){dismiss()}.buttonStyle(.plain)
                }.padding(8)
            }.navigationTitle("Сценарий")
        }.preferredColorScheme(.dark)
    }
    private func move(_ from:Int,_ delta:Int){
        let to=from+delta
        guard draft.steps.indices.contains(from),draft.steps.indices.contains(to) else{return}
        draft.steps.swapAt(from,to)
    }
}
