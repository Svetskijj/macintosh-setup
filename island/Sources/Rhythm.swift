import AppKit
import CoreAudio
import AudioToolbox
import QuartzCore
import Foundation

// No audio buffers are copied, saved, routed or returned. Only coarse, short-lived
// scalar energy/onset is retained, independently of track metadata.
enum RhythmActivation:Equatable {case idle,start,validate,suspend,disable}
enum RhythmActivationPolicy {
    static func action(enabled:Bool,sourceAvailable:Bool,playing:Bool,active:Bool)->RhythmActivation {
        guard enabled else{return active ? .disable : .idle}
        guard sourceAvailable else{return .disable}
        if playing {return active ? .validate : .start}
        return active ? .suspend : .idle
    }
}
struct RhythmEstimate {
    private(set) var baseline:Double=0
    private(set) var onset:Double=0
    private(set) var level:Double=0
    mutating func update(rms:Double) {
        let v=rms.isFinite ? max(0,min(1,rms)) : 0
        let delta=max(0,v-baseline)
        onset=max(onset*0.76,min(1,delta*8))
        baseline=baseline*0.94+v*0.06
        level=max(onset,min(1,v*3))*0.85
        if v<0.0001 && level<0.02 {level=0}
    }
    static func rms(_ samples:UnsafePointer<Float>,count:Int)->Double {
        guard count>0 else{return 0}
        var sum=0.0, used=0
        let stride=max(1,count/256)
        var i=0
        while i<count {let x=Double(samples[i]);if x.isFinite {let y=max(-1,min(1,x));sum+=y*y;used+=1};i+=stride}
        return used>0 ? sqrt(sum/Double(used)):0
    }
}
final class RhythmScalar:@unchecked Sendable {
    private let lock=NSLock()
    private var estimate=RhythmEstimate()
    private var last:Double=0
    private var audible:Double=0
    func feed(_ rms:Double,now:Double) {
        // Do not block a real-time callback; drop scalar update under contention.
        guard lock.try() else{return}
        defer{lock.unlock()}
        estimate.update(rms:rms);last=now
        if rms>0.0005 {audible=now}
    }
    func snapshot(now:Double)->(Double,Bool) {
        guard lock.try() else{return(0,false)}
        defer{lock.unlock()}
        guard last>0,now-last<0.6,audible>0,now-audible<0.6 else{return(0,false)}
        return(estimate.level,true)
    }
}
enum RhythmCleanupStep:Equatable {case stopDevice,destroyProc,destroyAggregate,destroyTap}
enum RhythmCleanupPlan {
    static func run(startAttempted:Bool,hasProc:Bool,hasAggregate:Bool,hasTap:Bool,perform:(RhythmCleanupStep)->Void){
        if hasAggregate && hasProc {
            if startAttempted {perform(.stopDevice)}
            perform(.destroyProc)
        }
        if hasAggregate {perform(.destroyAggregate)}
        if hasTap {perform(.destroyTap)}
    }
}
@available(macOS 14.2,*)
final class MusicRhythmTap:@unchecked Sendable {
    enum Failure:Error {case source,format,tap,aggregate,proc,start}
    let scalar=RhythmScalar()
    private(set) var pid:pid_t=0
    private var source=AudioObjectID(kAudioObjectUnknown)
    private var tap=AudioObjectID(kAudioObjectUnknown)
    private var aggregate=AudioObjectID(kAudioObjectUnknown)
    private var ioProc:AudioDeviceIOProcID?
    private var startAttempted=false
    private let audioQueue=DispatchQueue(label:"local.macintosh.island.rhythm.audio",qos:.userInitiated)
    // All HAL lifecycle methods run on the coordinator's single worker queue.
    static func processObject(pid:pid_t)->AudioObjectID? {
        var pid=pid, id=AudioObjectID(kAudioObjectUnknown)
        var addr=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyTranslatePIDToProcessObject,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var length=UInt32(MemoryLayout<AudioObjectID>.size)
        let result=AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&addr,UInt32(MemoryLayout<pid_t>.size),&pid,&length,&id)
        guard result==noErr,id != kAudioObjectUnknown else{return nil}
        var reportedPID:pid_t=0
        addr.mSelector=kAudioProcessPropertyPID;length=UInt32(MemoryLayout<pid_t>.size)
        guard AudioObjectGetPropertyData(id,&addr,0,nil,&length,&reportedPID)==noErr,reportedPID==pid else{return nil}
        return id
    }
    static func runningMusic()->NSRunningApplication? {
        let candidates=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.Music").filter{!$0.isTerminated}
        guard candidates.count==1,let app=candidates.first,app.processIdentifier>0 else{return nil}
        return app
    }
    func sourceValid()->Bool {
        guard pid>0,let app=Self.runningMusic(),app.processIdentifier==pid,Self.processObject(pid:pid)==source else{return false}
        return true
    }
    static func validFormat(_ f:AudioStreamBasicDescription)->Bool {
        f.mFormatID==kAudioFormatLinearPCM &&
        (f.mFormatFlags & kAudioFormatFlagIsFloat) != 0 &&
        (f.mFormatFlags & kAudioFormatFlagIsBigEndian) == 0 &&
        f.mBitsPerChannel==32 && f.mBytesPerFrame==4 && f.mChannelsPerFrame==1
    }
    func start() throws {
        var completed=false
        defer{if !completed {stop()}}
        guard let app=Self.runningMusic(),let source=Self.processObject(pid:app.processIdentifier) else{throw Failure.source}
        pid=app.processIdentifier;self.source=source
        // Explicit inclusion only. Never global/exclusive, never any microphone.
        let description=CATapDescription(monoMixdownOfProcesses:[source])
        description.name="Macintosh Island Music rhythm"
        description.isPrivate=true
        description.isExclusive=false
        description.muteBehavior = .unmuted
        if #available(macOS 26.0,*) {description.isProcessRestoreEnabled=false}
        guard sourceValid(),AudioHardwareCreateProcessTap(description,&tap)==noErr,tap != kAudioObjectUnknown else{throw Failure.tap}
        var fmt=AudioStreamBasicDescription()
        var property=AudioObjectPropertyAddress(mSelector:kAudioTapPropertyFormat,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var length=UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioObjectGetPropertyData(tap,&property,0,nil,&length,&fmt)==noErr,Self.validFormat(fmt) else{throw Failure.format}
        var uid:Unmanaged<CFString>?
        property.mSelector=kAudioTapPropertyUID;length=UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(tap,&property,0,nil,&length,&uid)==noErr,let uid else{throw Failure.tap}
        let tapUID=uid.takeRetainedValue() as String
        guard !tapUID.isEmpty else{throw Failure.tap}
        // Private, ephemeral tap-only input. No subdevices, output, or default device change.
        let config:[String:Any]=[
            kAudioAggregateDeviceNameKey:"Macintosh Island private rhythm input",
            kAudioAggregateDeviceUIDKey:UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey:1,
            kAudioAggregateDeviceTapListKey:[[kAudioSubTapUIDKey:tapUID]],
            kAudioAggregateDeviceTapAutoStartKey:0
        ]
        guard AudioHardwareCreateAggregateDevice(config as CFDictionary,&aggregate)==noErr,aggregate != kAudioObjectUnknown else{throw Failure.aggregate}
        // Check the aggregate's actual input format too; do not interpret an unsupported format.
        property=AudioObjectPropertyAddress(mSelector:kAudioDevicePropertyStreamFormat,mScope:kAudioDevicePropertyScopeInput,mElement:kAudioObjectPropertyElementMain)
        length=UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var actual=AudioStreamBasicDescription()
        guard AudioObjectGetPropertyData(aggregate,&property,0,nil,&length,&actual)==noErr,Self.validFormat(actual) else{throw Failure.format}
        let scalar=self.scalar
        guard AudioDeviceCreateIOProcIDWithBlock(&ioProc,aggregate,audioQueue,{_,input,_,_,_ in
            guard input.pointee.mNumberBuffers==1 else{return}
            let b=input.pointee.mBuffers
            guard b.mNumberChannels==1,b.mDataByteSize>=4,b.mDataByteSize%4==0,let data=b.mData else{return}
            let n=Int(b.mDataByteSize)/MemoryLayout<Float>.size
            guard n<=65536 else{return}
            let rms=RhythmEstimate.rms(UnsafePointer(data.assumingMemoryBound(to:Float.self)),count:n)
            scalar.feed(rms,now:CACurrentMediaTime())
        })==noErr,let ioProc else{throw Failure.proc}
        guard sourceValid() else{throw Failure.source}
        startAttempted=true
        guard AudioDeviceStart(aggregate,ioProc)==noErr else{throw Failure.start}
        completed=true
    }
    func stop() {
        RhythmCleanupPlan.run(startAttempted:startAttempted,hasProc:ioProc != nil,hasAggregate:aggregate != kAudioObjectUnknown,hasTap:tap != kAudioObjectUnknown){step in
            switch step {
            case .stopDevice:if let ioProc {_=AudioDeviceStop(aggregate,ioProc)}
            case .destroyProc:if let ioProc {_=AudioDeviceDestroyIOProcID(aggregate,ioProc)}
            case .destroyAggregate:_=AudioHardwareDestroyAggregateDevice(aggregate)
            case .destroyTap:_=AudioHardwareDestroyProcessTap(tap)
            }
        }
        ioProc=nil;startAttempted=false
        aggregate=kAudioObjectUnknown;tap=kAudioObjectUnknown
        pid=0;source=kAudioObjectUnknown
    }
    deinit{stop()}
}
@available(macOS 14.2,*)
final class MusicRhythmCoordinator:@unchecked Sendable {
    private let worker=DispatchQueue(label:"local.macintosh.island.rhythm.lifecycle",qos:.utility)
    private let intent=NSLock()
    private var desired=false
    private var lease:MusicRhythmTap?
    private var generation=0
    private func enabled()->Bool {intent.lock();defer{intent.unlock()};return desired}
    func request(_ on:Bool,completion:@escaping(Bool,RhythmScalar?)->Void) {
        intent.lock();desired=on;generation+=1;let token=generation;intent.unlock()
        worker.async { [self] in
            lease?.stop();lease=nil
            intent.lock();let current=(token==generation && desired);intent.unlock()
            guard on,current else{return}
            let candidate=MusicRhythmTap()
            do {
                try candidate.start()
                intent.lock();let stillCurrent=(token==generation && desired);intent.unlock()
                guard stillCurrent else{candidate.stop();return}
                lease=candidate
                DispatchQueue.main.async{completion(true,candidate.scalar)}
            } catch {
                candidate.stop()
                DispatchQueue.main.async{completion(false,nil)}
            }
        }
    }
    func validate(completion:@escaping(Bool)->Void) {
        worker.async{[self] in
            guard enabled(),let lease else{return}
            if !lease.sourceValid(){lease.stop();self.lease=nil;DispatchQueue.main.async{completion(false)}}
        }
    }
}
