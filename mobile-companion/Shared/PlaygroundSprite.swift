import SwiftUI

/// The playground asks for a real pose; only the app-owned visible artwork is
/// animated, never a global touch monitor or media/health-derived activity.
struct PlaygroundSprite:View {
    let mood:HMPMood
    var replay:Int=0
    var gazeIndex:Int?=nil
    @StateObject private var artwork=MobilePetArtwork()
    @State private var frame=0
    @State private var visible=false
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("petMotionEnabled") private var petMotion=true
    private var key:String {
        switch mood {
        case .idle:return "idle"
        case .wave:return "wave"
        case .jump:return "jump"
        case .sad:return "sad"
        case .sleep:return "sleep"
        case .runLeft:return "runLeft"
        case .runRight:return "runRight"
        case .waiting:return "waiting"
        case .eating:return "running"
        case .rest:return "rest"
        case .work:return "review"
        case .stretch:return "jump"
        case .focus:return "running"
        }
    }
    private var fallback:MobilePetPose {
        switch mood {
        case .sleep:return .sleep
        case .sad,.waiting:return .waiting
        case .jump,.wave,.eating:return .happy
        case .rest:return .rest
        case .work:return .work
        case .stretch,.focus:return .focus
        case .runLeft,.runRight:return .exercise
        case .idle:return .idle
        }
    }
    private var animate:Bool {PetMotionPolicy.allowed(visible:visible,active:phase == .active,userEnabled:petMotion,reduceMotion:reduceMotion) && mood != .sleep && gazeIndex==nil}
    private struct Key:Hashable {let pose:String;let animate:Bool;let replay:Int}
    var body:some View {
        Group {
            if let gazeIndex,let img=artwork.lookFrame(index:gazeIndex){
                Image(decorative:img,scale:1).resizable().interpolation(.none).scaledToFit()
            }else if let img=artwork.frame(key:key,index:frame) {
                Image(decorative:img,scale:1).resizable().interpolation(.none).scaledToFit()
            } else {
                GenericPixelPet(pose:fallback,blink:animate && frame==1,gazeIndex:gazeIndex)
                    .offset(y:animate && frame==1 && fallback == .happy ? -2:0)
            }
        }
        .onAppear{visible=true}
        .onDisappear{visible=false;frame=0}
        .task(id:Key(pose:key,animate:animate,replay:replay)) {
            frame=0
            guard animate else{return}
            let supplied=artwork.frameCount(key:key)
            let count=supplied>0 ? supplied:2
            guard count>1 else{return}
            while !Task.isCancelled {
                let ms=UInt64(artwork.interval(key:key,index:frame)*1_000_000_000)
                do{try await Task.sleep(nanoseconds:ms)}catch{return}
                guard !Task.isCancelled else{return}
                let next=frame+1
                if next>=count && !artwork.loop(key:key,fallback:mood == .idle || mood == .runLeft || mood == .runRight){return}
                frame=next%count
            }
        }
    }
}
