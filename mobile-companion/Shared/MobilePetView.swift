import SwiftUI
import Foundation
import CoreGraphics
import ImageIO
import CryptoKit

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
    private struct Manifest: Decodable {
        let schemaVersion:Int, atlas:String, atlasSHA256:String, frameWidth:Int, frameHeight:Int, coordinateOrigin:String
        let states:[String:Sequence]
    }
    private var atlas: CGImage?
    private var poses:[String:Sequence]=[:]
    private var cache:[Frame:CGImage]=[:]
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
    }
    func frameCount(_ pose:MobilePetPose)->Int {frameCount(key:pose.atlasKey)}
    func loop(_ pose:MobilePetPose)->Bool {loop(key:pose.atlasKey,fallback:pose != .happy)}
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
        let f=sequence.frames[index]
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
                pixel(5,5);pixel(10,5);pixel(5,6);pixel(10,6)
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

struct MobilePetView: View {
    let pose:MobilePetPose
    let animationAllowed:Bool
    let tapShowsMode:Bool
    let action:()->Void
    @StateObject private var artwork=MobilePetArtwork()
    @State private var visible=false
    @State private var frame=0
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("petMotionEnabled") private var petMotion=true
    private var animate:Bool {visible && phase == .active && !reduceMotion && petMotion && pose != .sleep && pose != .lowBattery && animationAllowed}
    private struct AnimationKey:Hashable { let pose:String; let enabled:Bool }
    var body: some View {
        Button(action:action) {
            VStack(spacing:4) {
                Group {
                    if let image=artwork.frame(pose,index:frame) {
                        Image(decorative:image,scale:1).resizable().interpolation(.none).scaledToFit()
                    } else {
                        GenericPixelPet(pose:pose,blink:animate && frame==1)
                            .offset(y:animate && (pose == .happy || pose == .exercise || pose == .focus) && frame==1 ? -2:0)
                    }
                }
                #if os(watchOS)
                .frame(width:89,height:96)
                #else
                .frame(width:180,height:195)
                #endif
                .accessibilityHidden(true)
                #if !os(watchOS)
                Text(tapShowsMode ? "Коснись для выбора режима":"Коснись для игр").font(.caption2).foregroundStyle(.secondary)
                #endif
            }
            .frame(minWidth:44,minHeight:44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Питомец · "+pose.label)
        .accessibilityHint(tapShowsMode ? "Открыть выбор режима":"Открыть уход, игры и сценарии питомца")
        .onAppear {visible=true}
        .onDisappear {visible=false;frame=0}
        .task(id:AnimationKey(pose:pose.rawValue,enabled:animate)) {
            frame=0
            guard animate else{return}
            let supplied=artwork.frameCount(pose)
            let count=supplied>0 ? supplied:2
            guard count>1 else{return}
            while !Task.isCancelled {
                let ms=UInt64(artwork.interval(pose,index:frame)*1_000_000_000)
                do {try await Task.sleep(nanoseconds:ms)}catch{break}
                guard !Task.isCancelled else{break}
                let next=frame+1
                if next>=count && !artwork.loop(pose){ break }
                frame=next%count
            }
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
    let openGames:()->Void
    let openTimer:()->Void
    let openClock:()->Void
    @State private var mode:MobilePetMode = .automatic
    @State private var petMenu=false
    @AppStorage("petShowStatusStrip") private var statusStrip=true
    @AppStorage("pet-default-mode-v1") private var defaultModeRaw="automatic"
    @AppStorage("pet-tap-action-v1") private var tapRaw="games"
    @AppStorage("home-clock-visible-v1") private var homeClock=true
    @AppStorage("macintosh-welcome-dismissed-v1") private var welcomeDismissed=false
    private var defaultMode:MobilePetMode{MacintoshPreferenceSnapshot.mode(defaultModeRaw)}
    private var tapShowsMode:Bool{MacintoshPreferenceSnapshot.tap(tapRaw)=="mode"}
    @Environment(\.scenePhase) private var phase
    private var pose:MobilePetPose {
        .choose(active:phase == .active,level:status.batteryLevel,
                charging:status.charge == .charging || status.charge == .full,
                noNetwork:status.connection == .unavailable,session:model.state,mode:mode)
    }
    var body:some View {
        VStack(spacing:8) {
            PetFirstHero(poseLabel:pose.label,modeLabel:mode.label,openGames:openGames,openMode:{petMenu=true}) {
                MobilePetView(pose:pose,animationAllowed:foregroundVisible,tapShowsMode:tapShowsMode,
                    action:{if tapShowsMode{petMenu=true}else{openGames()}})
            }
            if statusStrip && foregroundVisible {DeviceStatusStrip(model:status)}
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
        .onChange(of:foregroundVisible){_,visible in if visible {model.refresh()}}
        .onChange(of:phase){_,value in
            if value == .active {model.refresh()}
            else if mode == .exercise {mode = defaultMode}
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
