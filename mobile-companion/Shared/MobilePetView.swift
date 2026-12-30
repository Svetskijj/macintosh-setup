import SwiftUI
import Foundation
import CoreGraphics
import ImageIO
import CryptoKit
#if os(iOS)
import UIKit
#endif

/// Optional local owner-supplied atlas. No linked private image bytes are included
/// in the public build. The fixed bundle resource names are never network paths.
@MainActor final class MobilePetArtwork: ObservableObject {
    private struct Frame: Decodable, Hashable {
        let x:Int, y:Int, w:Int, h:Int, durationMs:Int
        func valid(width:Int,height:Int)->Bool {
            x>=0 && y>=0 && w>0 && h>0 && w<=width && h<=height &&
            x<=width-w && y<=height-h && (50...10_000).contains(durationMs)
        }
    }
    private struct Sequence: Decodable { let loop:Bool; let frames:[Frame] }
    private struct LookFrame:Decodable {
        let degrees:Double
        let x:Int,y:Int,w:Int,h:Int,durationMs:Int
        var frame:Frame{Frame(x:x,y:y,w:w,h:h,durationMs:durationMs)}
    }
    private struct Manifest: Decodable {
        let schemaVersion:Int, atlas:String, atlasSHA256:String, frameWidth:Int, frameHeight:Int, coordinateOrigin:String
        let states:[String:Sequence]
        let look:[LookFrame]?
    }
    private var atlas: CGImage?
    private var poses:[String:Sequence]=[:]
    private var cache:[Frame:CGImage]=[:]
    private var gaze:[Frame]=[]
    init(bundle:Bundle = .main) {
        guard let root=bundle.resourceURL?.appendingPathComponent("PrivateMascotAssets",isDirectory:true) else{return}
        let imageURL=root.appendingPathComponent("atlas.png")
        let manifestURL=root.appendingPathComponent("manifest.json")
        guard let manifestSize=(try? manifestURL.resourceValues(forKeys:[.fileSizeKey]))?.fileSize,
              (1...128_000).contains(manifestSize),
              let imageSize=(try? imageURL.resourceValues(forKeys:[.fileSizeKey]))?.fileSize,
              (1...16_000_000).contains(imageSize),
              let json=try? Data(contentsOf:manifestURL),
              let manifest=try? JSONDecoder().decode(Manifest.self,from:json),
              manifest.schemaVersion==1,manifest.atlas=="atlas.png",
              ["top-left","topLeft"].contains(manifest.coordinateOrigin),
              (1...512).contains(manifest.frameWidth),(1...512).contains(manifest.frameHeight),
              let data=try? Data(contentsOf:imageURL,options:.mappedIfSafe),
              SHA256.hash(data:data).map({String(format:"%02x",$0)}).joined()==manifest.atlasSHA256.lowercased(),
              let source=CGImageSourceCreateWithData(data as CFData,nil),CGImageSourceGetCount(source)==1,
              let properties=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let width=properties[kCGImagePropertyPixelWidth] as? Int,
              let height=properties[kCGImagePropertyPixelHeight] as? Int,
              (1...4096).contains(width),(1...4096).contains(height),width*height<=4_000_000,
              let image=CGImageSourceCreateImageAtIndex(source,0,nil) else{return}
        let keys=Set(["rest","sleep","lowBattery","celebrate","running","waiting","review","idle","static","jump","wave","sad","runLeft","runRight"])
        let chosen=manifest.states.filter{keys.contains($0.key)}
        guard chosen["static"] != nil,chosen["rest"] != nil,chosen.values.allSatisfy({seq in
            (1...16).contains(seq.frames.count) && seq.frames.allSatisfy{f in
                f.w==manifest.frameWidth && f.h==manifest.frameHeight && f.valid(width:width,height:height)
            }
        }) else{return}
        self.atlas=image; self.poses=chosen
        if let look=manifest.look,look.count==16 {
            let sorted=look.sorted{$0.degrees<$1.degrees}
            if sorted.enumerated().allSatisfy({i,item in
                item.degrees==Double(i)*22.5 && item.frame.w==manifest.frameWidth &&
                item.frame.h==manifest.frameHeight && item.frame.valid(width:width,height:height)
            }) {gaze=sorted.map(\.frame)}
        }
    }
    func frameCount(_ pose:MobilePetPose)->Int {frameCount(key:pose.atlasKey)}
    func loop(_ pose:MobilePetPose)->Bool {loop(key:pose.atlasKey,fallback:pose != .happy && pose != .jump && pose != .wave)}
    func interval(_ pose:MobilePetPose,index:Int)->Double {interval(key:pose.atlasKey,index:index,fallback:pose == .rest || pose == .idle ? 1.4:0.7)}
    func frame(_ pose:MobilePetPose,index:Int)->CGImage? {frame(key:pose.atlasKey,index:index)}
    func frameCount(key:String)->Int {(poses[key] ?? poses["static"])?.frames.count ?? 0}
    func loop(key:String,fallback:Bool=true)->Bool {(poses[key] ?? poses["static"])?.loop ?? fallback}
    func interval(key:String,index:Int,fallback:Double=0.7)->Double {
        if let seq=poses[key] ?? poses["static"],seq.frames.indices.contains(index) {
            return max(0.10,Double(seq.frames[index].durationMs)/1000)
        }
        return fallback
    }
    func frame(key:String,index:Int)->CGImage? {
        guard let atlas,let sequence=poses[key] ?? poses["static"],sequence.frames.indices.contains(index) else{return nil}
        return crop(sequence.frames[index],from:atlas)
    }
    func lookFrame(index:Int)->CGImage? {
        guard let atlas,gaze.indices.contains(index) else{return nil}
        return crop(gaze[index],from:atlas)
    }
    private func crop(_ f:Frame,from atlas:CGImage)->CGImage?{
        if let cached=cache[f] {return cached}
        guard let crop=atlas.cropping(to:CGRect(x:f.x,y:f.y,width:f.w,height:f.h)) else{return nil}
        if cache.count<24 {cache[f]=crop}
        return crop
    }

}

/// Independently authored 16x16 monochrome fallback; does not encode the supplied art.
struct GenericPixelPet: View {
    let pose:MobilePetPose
    let blink:Bool
    var gazeIndex:Int?=nil
    private let outline = [
        "................","...##########...","..#..........#..","..#.########.#..",
        "..#.#......#.#..","..#.#......#.#..","..#.#......#.#..","..#.#......#.#..",
        "..#.#......#.#..","..#.########.#..","..#..........#..","..#....####..#..",
        "..############..",".....##..##.....","....###..###....","................"
    ]
    var body: some View {
        Canvas { context,size in
            let cell=min(size.width,size.height)/16
            let originX=(size.width-16*cell)/2,originY=(size.height-16*cell)/2
            func pixel(_ x:Int,_ y:Int) {
                context.fill(Path(CGRect(x:originX+CGFloat(x)*cell,y:originY+CGFloat(y)*cell,width:cell,height:cell)),with:.color(.white))
            }
            for (y,row) in outline.enumerated() {
                for (x,value) in row.enumerated() where value=="#" {pixel(x,y)}
            }
            if pose == .sleep || blink {
                pixel(5,6);pixel(6,6);pixel(9,6);pixel(10,6)
            } else {
                let offset=PetGaze.pixelOffset(index:gazeIndex)
                pixel(5+offset.x,5+offset.y);pixel(10+offset.x,5+offset.y);pixel(5+offset.x,6+offset.y);pixel(10+offset.x,6+offset.y)
            }
            if pose == .lowBattery || pose == .waiting {
                pixel(6,8);pixel(7,7);pixel(8,7);pixel(9,8)
            } else {
                pixel(6,7);pixel(7,8);pixel(8,8);pixel(9,7)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Native exclusive gesture surface, scoped to the pet only. Reaction-time
/// games deliberately use their existing immediate Button instead.
struct PetGestureSurface<Content:View>:View {
    let single:()->Void
    let double:()->Void
    let long:()->Void
    let dragChanged:(CGSize)->Void
    let dragEnded:(CGSize)->Void
    let cancelDrag:()->Void
    @GestureState private var trackingDrag=false
    @ViewBuilder let content:()->Content
    var body:some View {
        #if os(watchOS)
        content().contentShape(Rectangle())
            .gesture(LongPressGesture(minimumDuration:0.6,maximumDistance:12).exclusively(before:TapGesture()).onEnded{result in
                switch result{case .first(true):long();case .second:single();default:break}
            })
        #else
        content().contentShape(Rectangle())
            .gesture(LongPressGesture(minimumDuration:0.6,maximumDistance:12).exclusively(before:TapGesture(count:2).exclusively(before:TapGesture())).onEnded{result in
                switch result{case .first(true):long();case .second(.first):double();case .second(.second):single();default:break}
            })
            .simultaneousGesture(DragGesture(minimumDistance:12,coordinateSpace:.local)
                .updating($trackingDrag){_,state,_ in state=true}
                .onChanged{dragChanged($0.translation)}.onEnded{dragEnded($0.translation)})
            .onChange(of:trackingDrag){_,tracking in
                if !tracking {Task{@MainActor in
                    // Native end normally arrives first; a canceled scroll has
                    // no end callback, so clear the remaining local gaze.
                    await Task.yield()
                    if !trackingDrag{cancelDrag()}
                }}
            }
        #endif
    }
}
struct MobilePetView: View {
    let pose:MobilePetPose
    let animationAllowed:Bool
    let tapShowsMode:Bool
    let replay:Int
    let canFollow:Bool
    let action:()->Void
    let feedback:(PetLocalGesture)->Void
    let season:PetSeasonSnapshot?
    @AppStorage("pet-snow-v1") private var seasonalSnow=true
    @StateObject private var artwork=MobilePetArtwork()
    @State private var visible=false
    @State private var frame=0
    @State private var gazeIndex:Int?
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("petMotionEnabled") private var petMotion=true
    private var animate:Bool {PetMotionPolicy.allowed(visible:visible && animationAllowed,active:phase == .active,userEnabled:petMotion,reduceMotion:reduceMotion) && pose != .sleep && pose != .lowBattery && gazeIndex==nil}
    private struct AnimationKey:Hashable { let pose:String; let enabled:Bool;let replay:Int }
    private var gazeAllowed:Bool{
        canFollow && PetMotionPolicy.allowed(visible:animationAllowed,active:phase == .active,userEnabled:petMotion,reduceMotion:reduceMotion)
    }
    private func dragChanged(_ translation:CGSize) {
        guard gazeAllowed else{return}
        gazeIndex=PetGaze.index(x:Double(translation.width),y:Double(translation.height))
    }
    private func dragEnded(_ translation:CGSize) {
        if gazeIndex != nil {gazeIndex=nil;feedback(.dragEnd)}
    }
    private func clearGaze(){gazeIndex=nil}
    private func disappear(){visible=false;frame=0;clearGaze()}
    @ViewBuilder private var petImage:some View {
        if let gazeIndex,let image=artwork.lookFrame(index:gazeIndex) {
            Image(decorative:image,scale:1).resizable().interpolation(.none).scaledToFit()
        }else if let image=artwork.frame(pose,index:frame) {
            Image(decorative:image,scale:1).resizable().interpolation(.none).scaledToFit()
        }else {
            GenericPixelPet(pose:pose,blink:animate && frame==1,gazeIndex:gazeIndex)
                .offset(y:animate && (pose == .happy || pose == .exercise || pose == .focus || pose == .jump) && frame==1 ? -2:0)
        }
    }
    private var artworkBody:some View {
        VStack(spacing:4) {
            petImage
                #if os(watchOS)
                .frame(width:89,height:96)
                #else
                .frame(width:180,height:195)
                #endif
                .overlay {if let season {PetSeasonDecoration(snapshot:season,snowEnabled:seasonalSnow,animate:animate && canFollow)}}
                .accessibilityHidden(true)
            #if !os(watchOS)
            Text(tapShowsMode ? "Касание — режим":"Касание — питомец").font(.caption2).foregroundStyle(.secondary)
            if canFollow {Text("Дважды — прыжок · удержание — отдых").font(.caption2).multilineTextAlignment(.center).foregroundStyle(.secondary)}
            #endif
        }.frame(minWidth:44,minHeight:44)
    }
    private var interactive:some View {
        PetGestureSurface(single:action,double:{feedback(.double)},long:{feedback(.long)},
            dragChanged:dragChanged,dragEnded:dragEnded,cancelDrag:clearGaze){artworkBody}
    }
    private var accessiblePet:some View {
        interactive
            .accessibilityElement(children:.ignore).accessibilityAddTraits(.isButton)
            .accessibilityLabel("Питомец · "+pose.label)
            .accessibilityHint(tapShowsMode ? "Открыть выбор режима":"Открыть уход, игры и сценарии питомца")
            .accessibilityAction(.default){action()}
            .accessibilityAction(named:Text("Прыжок")){feedback(.double)}
            .accessibilityAction(named:Text("Отдых")){feedback(.long)}
    }
    var body: some View {
        accessiblePet
            .onAppear {visible=true}
            .onDisappear(perform:disappear)
            .onChange(of:gazeAllowed){_,enabled in if !enabled{clearGaze()}}
            .task(id:AnimationKey(pose:pose.rawValue,enabled:animate,replay:replay)) { await animateFrames() }
    }
    @MainActor private func animateFrames()async{
        frame=0
        guard animate else{return}
        let supplied=artwork.frameCount(pose)
        let count=supplied>0 ? supplied:2
        guard count>1 else{return}
        while !Task.isCancelled {
            let duration:Double=artwork.interval(pose,index:frame)
            let nanoseconds=UInt64(duration*1_000_000_000.0)
            do {try await Task.sleep(nanoseconds:nanoseconds)}catch{break}
            guard !Task.isCancelled else{break}
            let next=frame+1
            if next>=count && !artwork.loop(pose){ break }
            frame=next%count
        }
    }
}

/// Pet-first dashboard. The timer is a secondary entry with real state only;
/// tapping the mascot opens its interactive playground, never toggles a timer.
struct PetFirstHero<Artwork:View>:View {
    let poseLabel:String
    let modeLabel:String
    let openGames:()->Void
    let openMode:()->Void
    @ViewBuilder let artwork:()->Artwork
    private var titleSize:CGFloat {
        #if os(watchOS)
        15
        #else
        25
        #endif
    }
    var body:some View {
        VStack(spacing:5) {
            Text("HAPPY MAC")
                .font(.custom("GraphitePixelDisplay-Regular",size:titleSize,relativeTo:.title))
                .lineLimit(1).minimumScaleFactor(0.65)
            artwork()
            Text(poseLabel).font(.system(.caption,design:.monospaced).weight(.medium))
                .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            Button(action:openGames) {
                Label("Питомец и игры",systemImage:"gamecontroller")
                    .font(.system(.caption,design:.monospaced).weight(.semibold))
                    .frame(maxWidth:.infinity,minHeight:44)
            }.buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black)
             .accessibilityHint("Уход, игры и свои сценарии")
            Button(action:openMode) {
                HStack(spacing:4){Text("Режим: "+modeLabel).lineLimit(2);Image(systemName:"chevron.down")}
                    .font(.caption2).frame(maxWidth:.infinity,minHeight:44)
            }.buttonStyle(.plain)
             .accessibilityLabel("Режим питомца: "+modeLabel)
             .accessibilityHint("Выбрать другой режим")
        }.frame(maxWidth:.infinity)
    }
}
struct MobilePetScreen: View {
    @ObservedObject var model:TimerModel
    @StateObject private var status=DeviceStatusModel()
    let foregroundVisible:Bool
    @Binding var homeInteractionBusy:Bool
    let openGames:()->Void
    let openTimer:()->Void
    let openClock:()->Void
    @State private var mode:MobilePetMode = .automatic
    @State private var reaction=MobilePetReactionMachine()
    @AppStorage("pet-season-v1") private var seasonEnabled=true
    @AppStorage("pet-hemisphere-v1") private var hemisphereRaw="north"
    @AppStorage("pet-weather-v1") private var weatherRaw="calendar"
    @AppStorage("pet-holiday-v1") private var holidayEnabled=true
    @AppStorage("pet-last-holiday-v1") private var lastHoliday=""
    @AppStorage("pet-brightness-v1") private var brightnessEnabled=false
    @State private var seasonDate=Date()
    @State private var holidayGreetingKey:String?
    @State private var holidayGreetingReplay:Int?
    @State private var brightnessGate=PetBrightnessGate()
    private var seasonSnapshot:PetSeasonSnapshot? {
        guard seasonEnabled else{return nil}
        return PetSeasonSnapshot.at(seasonDate,hemisphere:PetHemisphere(rawValue:hemisphereRaw) ?? .north,weather:PetWeather(rawValue:weatherRaw) ?? .calendar,enabled:true,calendar:PetSeasonSnapshot.calendar())
    }
    private func localSeasonCheck(){
        guard signals.active else{return};seasonDate=Date()
        guard holidayEnabled,let key=seasonSnapshot?.holidayKey,key != lastHoliday,!signals.critical else{return}
        if reaction.seasonal(now:now,greeting:true){holidayGreetingKey=key;holidayGreetingReplay=reaction.replay}
    }
    #if os(iOS)
    private func observeBrightness(_ note:Notification){
        guard brightnessEnabled,signals.active,let screen=note.object as? UIScreen,
              UIApplication.shared.connectedScenes.compactMap({$0 as? UIWindowScene}).contains(where:{$0.activationState == .foregroundActive && $0.screen === screen}) else{brightnessGate.reset();return}
        if brightnessGate.observe(Double(screen.brightness),active:true,critical:signals.critical,now:now){_ = reaction.seasonal(now:now)}
    }
    #endif

    @State private var hapticToken=0
    @AppStorage("pet-haptics-v1") private var petHaptics=false
    @State private var petMenu=false
    @State private var ownEventsOpen=false
    private func openPetMode(){
        homeInteractionBusy=true;petMenu=true
    }
    private func toggleOwnEvents(){
        ownEventsOpen.toggle()
        homeInteractionBusy=petMenu || ownEventsOpen
    }
    @AppStorage("petShowStatusStrip") private var statusStrip=true
    @AppStorage("pet-default-mode-v1") private var defaultModeRaw="automatic"
    @AppStorage("pet-tap-action-v1") private var tapRaw="games"
    @AppStorage("home-clock-visible-v1") private var homeClock=true
    @AppStorage("macintosh-welcome-dismissed-v1") private var welcomeDismissed=false
    private var defaultMode:MobilePetMode{MacintoshPreferenceSnapshot.mode(defaultModeRaw)}
    private var tapShowsMode:Bool{MacintoshPreferenceSnapshot.tap(tapRaw)=="mode"}
    @Environment(\.scenePhase) private var phase
    private var now:Int64 {Int64(ProcessInfo.processInfo.systemUptime*1000)}
    private var signals:MobilePetSignals {
        .init(active:phase == .active && foregroundVisible,
              level:statusStrip ? status.batteryLevel:nil,
              charging:statusStrip ? (status.charge == .unknown ? nil:status.charge == .charging || status.charge == .full):nil,
              noNetwork:statusStrip && status.connection == .unavailable,session:model.state,mode:mode)
    }
    private var pose:MobilePetPose{reaction.signals==nil ? signals.baseline:reaction.pose}
    private func receiveGesture(_ kind:PetLocalGesture){
        // No real-world event inferred; feedback is optional, foreground only.
        if reaction.gesture(kind,now:now),petHaptics{hapticToken &+= 1}
    }
    var body:some View {
        VStack(spacing:8) {
            PetFirstHero(poseLabel:pose.label,modeLabel:mode.label,openGames:openGames,openMode:openPetMode) {
                MobilePetView(pose:pose,animationAllowed:foregroundVisible,tapShowsMode:tapShowsMode,
                    replay:reaction.replay,canFollow:!signals.critical,
                    action:{if tapShowsMode{openPetMode()}else{openGames()}},feedback:receiveGesture,season:seasonSnapshot)
            }
            if let key=holidayGreetingKey,holidayGreetingReplay==reaction.replay,
               reaction.transient == .wave,signals.active,!signals.critical {
                Text(Locale.preferredLanguages.first?.hasPrefix("ru")==true ? "С Новым годом!":"Happy New Year!")
                    .font(.caption.weight(.semibold)).foregroundStyle(.primary)
                    .accessibilityAddTraits(.isStaticText)
                    .onAppear {
                        // Mark only after the actual greeting is presented, not merely accepted by the machine.
                        if signals.active,!signals.critical,holidayGreetingReplay==reaction.replay {lastHoliday=key}
                    }
            }
            if statusStrip && foregroundVisible {DeviceStatusStrip(model:status)}
            if foregroundVisible {
                Button(action:toggleOwnEvents) {
                    HStack{
                        Label("События питомца",systemImage:"bell").font(.caption.weight(.semibold))
                        Spacer(minLength:2)
                        Image(systemName:ownEventsOpen ? "chevron.up":"chevron.down").font(.caption)
                    }.frame(maxWidth:.infinity,minHeight:44)
                }.buttonStyle(.bordered).accessibilityLabel("События питомца")
                 .accessibilityValue(ownEventsOpen ? "Развёрнуто":"Свёрнуто")
                if ownEventsOpen {
                    VStack(alignment:.leading,spacing:6){
                        ForEach(PetOwnEvents.current(active:signals.active,session:model.state,
                            charging:signals.charging,level:signals.level,
                            holidayToday:holidayEnabled && seasonSnapshot?.holidayKey != nil,
                            pose:pose,transient:reaction.transient)){item in
                            Label(item.title,systemImage:item.symbol).font(.caption)
                                .frame(maxWidth:.infinity,alignment:.leading)
                        }
                        Text("Только свои текущие события").font(.caption2).foregroundStyle(.secondary)
                    }.padding(7).overlay(Rectangle().stroke(.foreground.opacity(0.3),lineWidth:1))
                    .accessibilityElement(children:.contain)
                }
            }
            if homeClock {
                Button(action:openClock) {
                    VStack(spacing:3) {
                        HStack(spacing:6) {
                            Label("Часы",systemImage:"clock").font(.caption.weight(.semibold))
                            Spacer(minLength:2)
                            Image(systemName:"chevron.right").font(.caption2)
                        }
                        GraphiteLiveClock(compact:true,showSettings:false)
                    }.frame(minHeight:44)
                }.buttonStyle(.plain).accessibilityHint("Открыть часы")
            }
            Button(action:openTimer) {timerSummary}
                .buttonStyle(.plain).accessibilityHint("Открыть управление таймером")
            if !welcomeDismissed {
                MacintoshWelcomeCard(openPet:{
                    welcomeDismissed=true;openGames()
                },skip:{welcomeDismissed=true})
            }
        }
        .onChange(of:signals,initial:true){_,value in reaction.update(value,now:now);if value.active{localSeasonCheck()}else{brightnessGate.reset()}}
        .task(id:signals.active){
            guard signals.active else{return}
            localSeasonCheck()
            while !Task.isCancelled {do{try await Task.sleep(nanoseconds:60_000_000_000)}catch{return};guard !Task.isCancelled else{return};localSeasonCheck()}
        }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for:UIScreen.brightnessDidChangeNotification),perform:observeBrightness)
        .onChange(of:brightnessEnabled){_,_ in brightnessGate.reset()}
        #endif
        .task(id:reaction.replay){
            guard let deadline=reaction.deadline else{return}
            let token=reaction.replay
            do{try await Task.sleep(nanoseconds:UInt64(max(0,deadline-now))*1_000_000)}catch{return}
            guard !Task.isCancelled else{return}
            reaction.expire(expectedReplay:token,now:max(now,deadline))
        }
        .sensoryFeedback(.selection,trigger:hapticToken){_,_ in petHaptics && signals.active}
        .confirmationDialog("Режим питомца",isPresented:$petMenu,titleVisibility:.visible) {
            ForEach(MobilePetMode.allCases) { choice in
                Button(choice.label){mode=choice}
            }
            Button("Отмена",role:.cancel){}
        } message:{
            Text("В автоматическом режиме питомец реагирует на реальное состояние устройства и таймера. Активный фокус и низкий заряд имеют приоритет.")
        }
        .onChange(of:defaultModeRaw,initial:true){_,_ in mode=defaultMode}
        .task(id:mode) {
            guard mode == .exercise else{return}
            do {try await Task.sleep(nanoseconds:30_000_000_000)} catch {return}
            guard !Task.isCancelled,mode == .exercise else{return}
            mode = defaultMode
        }
        .onChange(of:petMenu){_,open in homeInteractionBusy=open || ownEventsOpen}
        .onDisappear{ownEventsOpen=false;homeInteractionBusy=false}
        .onChange(of:foregroundVisible){_,visible in
            if visible {model.refresh();homeInteractionBusy=petMenu || ownEventsOpen}
            else{ownEventsOpen=false;homeInteractionBusy=false}
        }
        .onChange(of:phase){_,value in
            if value == .active {model.refresh();homeInteractionBusy=petMenu || ownEventsOpen}
            else {
                ownEventsOpen=false;homeInteractionBusy=petMenu
                if mode == .exercise {mode = defaultMode}
            }
        }
    }
    private var timerSummary:some View {
        HStack(spacing:6) {
            Image(systemName:"timer").font(.caption)
            Text("Таймер").font(.system(.caption,design:.monospaced).weight(.semibold))
            Spacer(minLength:2)
            if model.state.phase == .running && phase == .active && foregroundVisible {
                TimelineView(.periodic(from:.now,by:1)) { context in
                    let seconds=model.state.seconds(at:context.date)
                    Text(String(format:"%02d:%02d",seconds/60,seconds%60))
                        .font(.system(.caption,design:.monospaced)).monospacedDigit()
                        .accessibilityLabel("Осталось \(seconds/60) мин \(seconds%60) сек")
                        .onChange(of:seconds,initial:true){_,value in if value==0 {model.refresh()}}
                }
            } else if model.state.phase == .paused {
                let seconds=model.state.seconds(at:Date())
                Text("Пауза "+String(format:"%02d:%02d",seconds/60,seconds%60))
                    .font(.caption2.monospaced()).lineLimit(1).minimumScaleFactor(0.7)
            } else if model.state.phase == .finished {
                Text("Готово").font(.caption2)
            } else if model.state.phase == .running {
                Text("Работает").font(.caption2)
            } else {
                Text("Открыть").font(.caption2).foregroundStyle(.secondary)
            }
            Image(systemName:"chevron.right").font(.caption2)
        }.padding(7).frame(minHeight:44)
            .overlay(Rectangle().stroke(.foreground.opacity(0.28),lineWidth:1))
            .accessibilityElement(children:.combine)
    }
}


// Optional inline introduction: no modal, permission request, account setup,
// auto navigation, or changes to pet/timer preferences.
struct MacintoshWelcomeCard:View {
    let openPet:()->Void
    let skip:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:5){
            Label("Начало",systemImage:"hand.wave").font(.caption.weight(.semibold))
            Text("Питомец — для игр и сценариев. Часы и таймер работают отдельно.").font(.caption2)
            Button("Попробовать питомца",action:openPet)
                .font(.caption2.weight(.semibold)).buttonStyle(.bordered).frame(maxWidth:.infinity,minHeight:44)
                .accessibilityHint("Закрыть подсказку и открыть питомца")
            Button("Пропустить",action:skip).font(.caption2).buttonStyle(.plain)
                .frame(maxWidth:.infinity,minHeight:44).accessibilityHint("Закрыть только эту подсказку")
        }.padding(7).overlay(Rectangle().stroke(.foreground.opacity(0.3),lineWidth:1))
         .accessibilityElement(children:.contain)
    }
}
