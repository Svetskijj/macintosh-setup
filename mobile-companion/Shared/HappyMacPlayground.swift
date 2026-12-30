import SwiftUI
import Foundation

// Artwork is injected by the host. This file contains no mascot images and
// reads no Photos, health, camera, notification or system input.
struct HappyMacPlayground<Pet:View>: View {
    private let pet: (HMPMood)->Pet
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("happyMac.play.records.enabled.v1") private var saveRecords=false
    @AppStorage("happyMac.play.record.reaction.v1") private var bestReaction=0
    @AppStorage("happyMac.play.record.memory.v1") private var bestMemory=0
    @AppStorage("happyMac.play.record.feedHits.v1") private var bestHits=0
    @AppStorage("happyMac.play.record.feedTime.v1") private var bestFeedTime=0
    @State private var game=HMPGame(seed:UInt64.random(in:UInt64.min...UInt64.max))
    @State private var readyTask:Task<Void,Never>?
    @State private var moodTask:Task<Void,Never>?
    @State private var dragX:CGFloat=0
    @State private var dragY:CGFloat=0
    @State private var dragMood:HMPMood?
    @State private var asleep=false

    init(@ViewBuilder pet:@escaping (HMPMood)->Pet) { self.pet=pet }

    private var now:Int64 { Int64(ProcessInfo.processInfo.systemUptime*1000) }
    private var puppetMood:HMPMood { dragMood ?? game.mood }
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
                if saveRecords { records }
                Toggle("Рекорды",isOn:$saveRecords).font(.caption)
                    .onChange(of:saveRecords){ _,enabled in if !enabled {clearRecords()} }
                    .accessibilityHint("По умолчанию выключено. Только локальные рекорды на этом устройстве.")
            }.padding(.horizontal,6).padding(.bottom,8)
        }
        .onDisappear { pause() }
        .onChange(of:scenePhase){_,phase in if phase != .active { pause() }}
        .onChange(of:game.result){_,result in if let result {remember(result)}}
    }

    private var modePicker:some View {
        LazyVGrid(columns:[GridItem(.flexible(),spacing:5),GridItem(.flexible(),spacing:5)],spacing:5) {
            ForEach(HMPMode.allCases) { mode in
                Button {
                    cancelTasks();asleep=false;dragMood=nil;game.select(mode)
                } label: {
                    Text(mode.title).font(.caption2.weight(.semibold))
                        .frame(maxWidth:.infinity,minHeight:30)
                }
                .buttonStyle(.bordered)
                .tint(game.mode==mode ? Color.gray : Color.secondary)
                .accessibilityAddTraits(game.mode==mode ? .isSelected : [])
            }
        }
    }

    private var petStage:some View {
        Button(action:touchPet) {
            pet(puppetMood)
                .frame(width:petSize,height:petSize)
                .offset(x:reduceMotion ? 0 : dragX,y:reduceMotion ? 0 : dragY)
                .frame(maxWidth:.infinity,minHeight:petSize+10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(game.mode == .reaction ? "Нажать в игре Реакция" : "Погладить питомца")
        .accessibilityHint(game.mode == .care ? "Можно также перетаскивать питомца внутри этой области." : "")
        .simultaneousGesture(DragGesture(minimumDistance:12,coordinateSpace:.local)
            .onChanged { v in
                guard game.mode == .care,!asleep else { return }
                moodTask?.cancel()
                dragX=min(23,max(-23,v.translation.width))
                dragY=min(9,max(-9,v.translation.height))
                if abs(v.translation.width)>4 {dragMood=v.translation.width>=0 ? .runRight : .runLeft }
                else { dragMood = .idle }
            }.onEnded {_ in
                guard game.mode == .care else { return }
                if reduceMotion {dragX=0;dragY=0} else {withAnimation(.easeOut(duration:0.18)){dragX=0;dragY=0}}
                dragMood=nil
                if !asleep {respond(.wave)}
            })
    }

    private var status:String {
        switch game.mode {
        case .care: return asleep ? "Спит. Коснись, чтобы разбудить." : "Погладь, перетащи или дай отдохнуть."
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
            HStack(spacing:5) {
                Button(asleep ? "Будить" : "Спать"){toggleSleep()}.frame(maxWidth:.infinity)
                Button("Играть"){
                    if asleep {asleep=false};respond(.jump)
                }.frame(maxWidth:.infinity)
            }.font(.caption2).buttonStyle(.bordered)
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
                        Button { game.memoryTap(s) } label: {Text(s.glyph).font(.title3).frame(maxWidth:.infinity,minHeight:37)}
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
        guard game.mode == .care else{return}
        if asleep {asleep=false;respond(.wave)} else {respond(.wave)}
    }
    private func toggleSleep(){
        moodTask?.cancel();asleep.toggle()
        game.setCareMood(asleep ? .sleep : .idle)
    }
    private func respond(_ mood:HMPMood){
        moodTask?.cancel();game.setCareMood(mood)
        if asleep{return}
        moodTask=Task { @MainActor in
            do{try await Task.sleep(nanoseconds:720_000_000)}catch{return}
            guard !Task.isCancelled,!asleep else{return}
            game.setCareMood(.idle)
        }
    }
    private func cancelTasks(){readyTask?.cancel();readyTask=nil;moodTask?.cancel();moodTask=nil}
    private func pause(){
        cancelTasks();game.reset();asleep=false;dragX=0;dragY=0;dragMood=nil
    }
}
