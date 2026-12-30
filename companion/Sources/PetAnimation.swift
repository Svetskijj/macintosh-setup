import AppKit
import Foundation
import ImageIO
import SwiftUI

struct PetAtlasFrame:Decodable,Hashable {
    let x:Int,y:Int,w:Int,h:Int,durationMs:Int
    func valid(width:Int,height:Int)->Bool {
        x>=0 && y>=0 && w>0 && h>0 && w<=width && h<=height &&
        x<=width-w && y<=height-h && durationMs>=50 && durationMs<=10_000
    }
    var rect:CGRect {CGRect(x:x,y:y,width:w,height:h)}
}
struct PetAtlasLook:Decodable {
    let degrees:Double
    let x:Int,y:Int,w:Int,h:Int,durationMs:Int
    var frame:PetAtlasFrame {PetAtlasFrame(x:x,y:y,w:w,h:h,durationMs:durationMs)}
}
struct PetAtlasSequence:Decodable {
    let loop:Bool
    let frames:[PetAtlasFrame]
}
struct PetAtlasManifest:Decodable {
    let schemaVersion:Int
    let atlas:String
    let frameWidth:Int
    let frameHeight:Int
    let coordinateOrigin:String
    let states:[String:PetAtlasSequence]
    let look:[PetAtlasLook]?
    static let allowed=Set(["idle","runRight","runLeft","wave","jump","sad","waiting","running","review","rest","sleep","lowBattery","celebrate","trashEmpty","draggingRight","draggingLeft","dragging","static"])
    func valid(width:Int,height:Int)->Bool {
        guard schemaVersion==1,atlas=="atlas.png",frameWidth>0,frameHeight>0,frameWidth<=512,frameHeight<=512,
              (coordinateOrigin=="top-left" || coordinateOrigin=="topLeft"),states.count<=Self.allowed.count,
              states["static"] != nil,states["rest"] != nil else{return false}
        if let look {
            guard look.count==16,look.enumerated().allSatisfy({i,item in item.degrees==Double(i)*22.5 && item.frame.valid(width:width,height:height) && item.w==frameWidth && item.h==frameHeight}) else{return false}
        }
        return states.allSatisfy {key,seq in
            Self.allowed.contains(key) && !seq.frames.isEmpty && seq.frames.count<=16 &&
            seq.frames.allSatisfy{$0.w==frameWidth && $0.h==frameHeight && $0.valid(width:width,height:height)}
        }
    }
}
final class PetAtlas {
    let manifest:PetAtlasManifest
    private let image:CGImage
    private struct Key:Hashable {let x:Int,y:Int,w:Int,h:Int}
    private var cache:[Key:NSImage]=[:]
    init?(folder:URL) {
        let manifestURL=folder.appendingPathComponent("manifest.json")
        let atlasURL=folder.appendingPathComponent("atlas.png")
        guard let manifestSize=(try? manifestURL.resourceValues(forKeys:[.fileSizeKey]))?.fileSize,
              manifestSize>0,manifestSize<=128_000,
              let atlasSize=(try? atlasURL.resourceValues(forKeys:[.fileSizeKey]))?.fileSize,atlasSize>0,atlasSize<=16_000_000,
              let data=try? Data(contentsOf:manifestURL,options:.mappedIfSafe),
              let manifest=try? JSONDecoder().decode(PetAtlasManifest.self,from:data),
              let source=CGImageSourceCreateWithURL(atlasURL as CFURL,nil),
              CGImageSourceGetCount(source)==1,
              let image=CGImageSourceCreateImageAtIndex(source,0,nil),image.width<=4096,image.height<=4096,
              manifest.valid(width:image.width,height:image.height) else{return nil}
        self.manifest=manifest;self.image=image
    }
    func sequence(_ name:String)->PetAtlasSequence? {
        let mapped=name=="musicIdle" ? "idle":(name=="training" ? "running":(name=="working" ? "review":name))
        return manifest.states[mapped] ?? manifest.states["static"]
    }
    func frame(_ frame:PetAtlasFrame)->NSImage? {
        let rect=frame.rect
        let key=Key(x:frame.x,y:frame.y,w:frame.w,h:frame.h)
        if let result=cache[key] {return result}
        guard frame.valid(width:image.width,height:image.height),let crop=image.cropping(to:rect) else{return nil}
        let result=NSImage(cgImage:crop,size:NSSize(width:frame.w,height:frame.h))
        if cache.count<96 {cache[key]=result}
        return result
    }
    func lookFrame(_ index:Int)->NSImage? {
        guard let look=manifest.look,look.indices.contains(index) else{return nil}
        return frame(look[index].frame)
    }
    var stateCount:Int {manifest.states.count}
    func hasState(_ name:String)->Bool {manifest.states[name] != nil}
}
enum PetRoutine:String,CaseIterable,Identifiable,Codable {
    case greeting="Утро",desk="Работа",focus="Фокус",breakTime="Перерыв",exercise="Спорт",nap="Отдых",evening="Вечер"
    var id:String{rawValue}
    // Authored atlas poses only. A routine is play, not a sensor or actual user activity.
    var phases:[(name:String,seconds:TimeInterval)] {
        switch self{
        case .exercise:return [("wave",1),("running",3),("jump",1),("rest",4)]
        case .desk:return [("waiting",2),("review",12),("celebrate",1),("rest",3)]
        case .nap:return [("rest",4),("sleep",20),("wave",1)]
        case .greeting:return [("wave",1),("jump",1),("celebrate",1)]
        case .focus:return [("waiting",2),("review",15),("rest",3)]
        case .breakTime:return [("wave",1),("rest",12),("jump",1)]
        case .evening:return [("wave",1),("rest",5),("sleep",20)]
        }
    }
    var timerPreset:SessionPreset? {
        switch self{case .desk:return .deepWork;case .focus:return .focus;case .breakTime:return .shortBreak;default:return nil}
    }
    var duration:TimeInterval{phases.reduce(0){$0+$1.seconds}}
    func pose(at elapsed:TimeInterval)->String? {
        guard elapsed.isFinite,elapsed>=0 else{return nil}
        var remaining=elapsed
        for phase in phases{if remaining<phase.seconds{return phase.name};remaining-=phase.seconds}
        return nil
    }
}
enum PetDragDirection {case left,right,stationary}
enum PetPosePolicy {
    // Movement > low battery > actual local alert > sleep/Focus > calm rest.
    static func pose(drag:PetDragDirection?,lowBattery:Bool,reaction:String?,sleep:Bool,musicPlaying:Bool=false,training:Bool=false,working:Bool=false,breakActive:Bool=false,roam:PetDragDirection?=nil,routine:String?=nil)->String {
        if let drag {
            switch drag {case .left:return "draggingLeft";case .right:return "draggingRight";case .stationary:return "dragging"}
        }
        if lowBattery{return "lowBattery"}
        if let reaction{return reaction}
        if sleep{return "sleep"}
        if training{return "training"}
        if working{return "working"}
        if breakActive{return "rest"}
        if let routine{return routine}
        if let roam{switch roam{case .left:return "runLeft";case .right,.stationary:return "runRight"}}
        return musicPlaying ? "musicIdle":"idle"
    }
    static func lookIndex(dx:CGFloat,dy:CGFloat)->Int? {
        guard dx.isFinite,dy.isFinite,hypot(dx,dy)>6 else{return nil}
        let angle=atan2(Double(dx),Double(dy))*180/Double.pi
        return Int(((angle+360)/22.5).rounded())%16
    }
    static func interval(state:String,durationMs:Int)->Double {
        if state.hasPrefix("dragging") || state.hasPrefix("run") || state=="training" {
            return Double(max(85,min(110,Int(Double(durationMs)*0.82))))/1000
        }
        // Keep authored timing, especially short true blink frames and long rest holds.
        return Double(max(100,min(10_000,durationMs)))/1000
    }
}
enum TrashTransition {
    static func emptied(previous:Bool?,current:Bool?)->Bool {previous==true && current==false}
}

enum PetRoamPolicy {
    static func distance(origin:CGRect,visible:CGRect)->CGFloat {
        let right=max(0,visible.maxX-origin.maxX-12),left=max(0,origin.minX-visible.minX-12)
        return right>=left ? min(160,right):-min(160,left)
    }
    static func offset(elapsed:CGFloat,distance:CGFloat)->CGFloat {
        guard elapsed.isFinite,distance.isFinite else{return 0}
        let t=max(0,min(6,elapsed))
        return distance*(t<=3 ? t/3:(6-t)/3)
    }
}
