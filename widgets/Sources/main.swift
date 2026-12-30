import AppKit
import SwiftUI
import IOKit.ps
import Darwin

struct Reading {
    let battery:Int?
    let charging:Bool
    let cpu:Double?
    static let missing=Reading(battery:nil,charging:false,cpu:nil)
}
struct CPUCounter {
    var previous:[UInt32]?
    mutating func sample()->Double? {
        var info=host_cpu_load_info()
        var count=mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size/MemoryLayout<integer_t>.size)
        let result=withUnsafeMutablePointer(to:&info){ ptr in
            ptr.withMemoryRebound(to:integer_t.self,capacity:Int(count)){host_statistics(mach_host_self(),HOST_CPU_LOAD_INFO,$0,&count)}
        }
        guard result==KERN_SUCCESS else{return nil}
        let ticks=[info.cpu_ticks.0,info.cpu_ticks.1,info.cpu_ticks.2,info.cpu_ticks.3]
        defer{previous=ticks}
        return Self.delta(previous,ticks)
    }
    static func delta(_ old:[UInt32]?,_ next:[UInt32])->Double? {
        guard let old,old.count==4,next.count==4 else{return nil}
        let d=zip(old,next).map{UInt64($1 &- $0)}
        let total=d.reduce(0,+)
        guard total>0 else{return nil}
        return 100*Double(total-d[Int(CPU_STATE_IDLE)])/Double(total)
    }
}
enum Links:String,CaseIterable,Identifiable {
    case work,pet,care
    var id:String{rawValue}
    var title:String {switch self{case .work:return "Работа";case .pet:return "Питомец";case .care:return "Уход"}}
    var symbol:String {switch self{case .work:return "rectangle.grid.2x2";case .pet:return "desktopcomputer";case .care:return "wrench.and.screwdriver"}}
    var bundle:String? {switch self{case .work:return "local.macintosh.workspace-panel";case .pet:return "local.happymac.companion.public";case .care:return "local.macintosh.systemcare.public"}}
    var relativePath:String? {switch self{case .work:return "workspace-panel/Macintosh Workspace Panel.app";case .pet:return "companion/Happy Mac Companion.app";case .care:return "system-care/Macintosh System Care.app"}}
    func accepts(_ identifier:String?)->Bool {guard let bundle else{return false};return identifier==bundle}
    func open() {
        guard let bundle else{return}
        if let app=NSRunningApplication.runningApplications(withBundleIdentifier:bundle).first(where:{!$0.isTerminated}) {app.activate(options:[]);return}
        let known=NSWorkspace.shared.urlForApplication(withBundleIdentifier:bundle)
        let ownFolder=Bundle.main.bundleURL.deletingLastPathComponent()
        let root=ownFolder.lastPathComponent=="widgets" ? ownFolder.deletingLastPathComponent() : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Macintosh Setup",isDirectory:true)
        let fallback=relativePath.map{root.appendingPathComponent($0)}
        if let url=[known,fallback].compactMap({$0}).first(where:{accepts(Bundle(url:$0)?.bundleIdentifier)}){NSWorkspace.shared.openApplication(at:url,configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil)}
    }
}
final class Model:ObservableObject {
    @Published var reading=Reading.missing
    @Published var clock=false {didSet{prefs?.set(clock,forKey:"showRetroClock")}}
    @Published var now=Date()
    private var cpu=CPUCounter()
    private var t:Timer?
    private let prefs:UserDefaults?
    init(prefs:UserDefaults? = .standard){self.prefs=prefs;clock=prefs?.bool(forKey:"showRetroClock") ?? false}
    func update() {
        var percent:Int?;var charging=false
        if let blob=IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),let list=IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]{
            for source in list {
                guard let dict=IOPSGetPowerSourceDescription(blob,source)?.takeUnretainedValue() as? [String:Any],dict[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                let cap=dict[kIOPSCurrentCapacityKey] as? Int,let capacity=dict[kIOPSMaxCapacityKey] as? Int,capacity>0 else{continue}
                percent=min(100,max(0,Int(Double(cap)*100/Double(capacity))))
                charging=dict[kIOPSIsChargingKey] as? Bool ?? false;break
            }
        }
        reading=Reading(battery:percent,charging:charging,cpu:cpu.sample())
        now=Date()
    }
    func start(){guard t==nil else{return};cpu.previous=nil;update();let timer=Timer(timeInterval:5,repeats:true){[weak self] _ in self?.update()};timer.tolerance=1;RunLoop.main.add(timer,forMode:.common);t=timer}
    func stop(){t?.invalidate();t=nil;cpu.previous=nil}
    var time:String{now.formatted(date:.omitted,time:.shortened)}
}
let charcoal=Color(red:0.11,green:0.12,blue:0.13)
let graphite=Color(red:0.19,green:0.20,blue:0.21)
let paper=Color(red:0.88,green:0.89,blue:0.86)
let steel=Color(red:0.57,green:0.59,blue:0.58)
struct Meter:View {
    let title:String,icon:String,value:Double?
    var body:some View {
        VStack(alignment:.leading,spacing:6){
            HStack{Image(systemName:icon);Text(title);Spacer();Text(value.map{String(format:"%.0f%%",$0)} ?? "—").monospacedDigit()}.font(.system(size:12,weight:.semibold,design:.monospaced))
            HStack(spacing:3){ForEach(0..<12){i in Rectangle().fill((value ?? 0)>=Double(i+1)*100/12 ? paper:steel.opacity(0.20)).frame(height:8)}}
        }.padding(9).background(graphite).overlay(Rectangle().stroke(steel.opacity(0.35),lineWidth:1))
    }
}
struct Dashboard:View {
    @ObservedObject var model:Model
    let hide:()->Void
    let open:(Links)->Void
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack{Image(systemName:"desktopcomputer").font(.system(size:15,weight:.bold));Text("MACINTOSH").font(.system(size:12,weight:.heavy,design:.monospaced));Spacer()
                Button(action:hide){Image(systemName:"minus.square")}.buttonStyle(.plain).help("Скрыть виджет").accessibilityLabel("Скрыть виджет")}
            Rectangle().fill(steel.opacity(0.5)).frame(height:1)
            Meter(title:"CPU",icon:"cpu",value:model.reading.cpu)
            Meter(title:"ЗАРЯД",icon:model.reading.charging ? "bolt.fill":"battery.75percent",value:model.reading.battery.map(Double.init))
            if model.clock {Text(model.time).font(.system(size:24,weight:.bold,design:.monospaced)).monospacedDigit().frame(maxWidth:.infinity)}
            HStack(spacing:6){ForEach(Links.allCases){link in Button{open(link)} label:{VStack(spacing:4){Image(systemName:link.symbol).font(.system(size:13));Text(link.title).font(.system(size:9,weight:.medium,design:.monospaced))}.frame(maxWidth:.infinity).padding(6).background(graphite).overlay(Rectangle().stroke(steel.opacity(0.35),lineWidth:1))}.buttonStyle(.plain)}}
            Text("ЛОКАЛЬНЫЕ ПОКАЗАТЕЛИ").font(.system(size:7,design:.monospaced)).foregroundStyle(steel)
        }.padding(12).background(charcoal).foregroundStyle(paper).overlay(Rectangle().stroke(steel,lineWidth:1)).frame(width:248)
    }
}
final class Delegate:NSObject,NSApplicationDelegate,NSMenuDelegate {
    let model=Model()
    var panel:NSPanel?,status:NSStatusItem?
    var observer:NSObjectProtocol?
    var clockObserver:NSObjectProtocol?
    var showItem:NSMenuItem?, clockItem:NSMenuItem?
    func applicationDidFinishLaunching(_ note:Notification) {
        let others=NSRunningApplication.runningApplications(withBundleIdentifier:"local.macintosh.widgets.public").filter{$0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated}
        guard others.isEmpty else{NSApp.terminate(nil);return}
        NSApp.setActivationPolicy(.accessory)
        let p=NSPanel(contentRect:NSRect(x:0,y:0,width:248,height:215),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        p.isReleasedWhenClosed=false;p.backgroundColor=NSColor(calibratedWhite:0.12,alpha:1);p.hasShadow=true
        p.level=NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopIconWindow))-1)
        p.collectionBehavior=[.canJoinAllSpaces,.stationary,.ignoresCycle,.fullScreenNone]
        p.hidesOnDeactivate=false
        panel=p;setContent()
        let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image=NSImage(systemSymbolName:"rectangle.grid.1x2",accessibilityDescription:"Macintosh Widgets")
        item.button?.toolTip="Macintosh Widgets"
        let menu=NSMenu();menu.delegate=self;menu.autoenablesItems=false
        let show=NSMenuItem(title:"Скрыть виджет",action:#selector(toggle(_:)),keyEquivalent:"");show.target=self;menu.addItem(show);showItem=show
        let clock=NSMenuItem(title:"Ретро-часы",action:#selector(toggleClock(_:)),keyEquivalent:"");clock.target=self;menu.addItem(clock);clockItem=clock
        for link in Links.allCases{let entry=NSMenuItem(title:link.title,action:#selector(openLink(_:)),keyEquivalent:"");entry.target=self;entry.representedObject=link.rawValue;menu.addItem(entry)}
        menu.addItem(.separator());menu.addItem(withTitle:"Завершить виджеты",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"")
        item.menu=menu;status=item
        observer=NotificationCenter.default.addObserver(forName:NSWindow.didChangeOcclusionStateNotification,object:p,queue:.main){[weak self] _ in self?.updatePolling()}
        clockObserver=NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,object:NSApp,queue:.main){[weak self] _ in self?.place()}
        place();p.orderFrontRegardless();updatePolling()
        print("Macintosh Widgets ready, desktop level, visible=\(p.isVisible), clock=\(model.clock)")
    }
    func setContent(){
        guard let panel else{return}
        let host=NSHostingController(rootView:Dashboard(model:model,hide:{[weak self] in self?.hide()},open:{$0.open()}))
        host.sizingOptions=[]
        panel.contentViewController=host
        host.view.layoutSubtreeIfNeeded()
        panel.setContentSize(NSSize(width:248,height:max(200,host.view.fittingSize.height)))
    }
    func place(){guard let panel,let s=NSScreen.main else{return};let v=s.visibleFrame;panel.setFrameOrigin(NSPoint(x:v.maxX-panel.frame.width-18,y:v.minY+30))}
    func updatePolling(){guard let panel else{return}
        let visible=panel.isVisible, unoccluded=panel.occlusionState.contains(.visible)
        let d=UserDefaults.standard
        d.set(visible,forKey:"widgetPanelVisible");d.set(unoccluded,forKey:"widgetPanelUnoccluded")
        d.set(panel.level.rawValue,forKey:"widgetPanelLevel")
        d.set(status != nil,forKey:"widgetMenuRegistered")
        if visible && unoccluded{model.start()}else{model.stop()}
    }
    func hide(){panel?.orderOut(nil);updatePolling()}
    @objc func toggle(_ sender:Any?){if panel?.isVisible==true{hide()}else{place();panel?.orderFrontRegardless();updatePolling()}}
    @objc func toggleClock(_ sender:Any?){model.clock.toggle();setContent();place()}
    @objc func openLink(_ sender:NSMenuItem){if let raw=sender.representedObject as? String,let target=Links(rawValue:raw){target.open()}}
    func menuWillOpen(_ menu:NSMenu){showItem?.title=panel?.isVisible==true ? "Скрыть виджет":"Показать виджет";clockItem?.state=model.clock ? .on:.off}
    func applicationWillTerminate(_ note:Notification){model.stop();if let observer{NotificationCenter.default.removeObserver(observer)};if let clockObserver{NotificationCenter.default.removeObserver(clockObserver)}}
}
if CommandLine.arguments.contains("--self-test"){
    guard CPUCounter.delta([100,100,100,100],[120,120,160,100])==40, CPUCounter.delta(nil,[0,0,0,0])==nil,
          CPUCounter.delta([1,1,1,1],[1,1,1,1])==nil,Model(prefs:nil).clock==false, Links.allCases.count==3, Links.work.title=="Работа", Links.work.accepts("local.macintosh.workspace-panel"), !Links.work.accepts(nil), !Links.work.accepts("com.example.other") else{exit(1)}
    _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
    let model=Model(prefs:nil);model.reading=Reading(battery:62,charging:true,cpu:27)
    let host=NSHostingController(rootView:Dashboard(model:model,hide:{},open:{_ in}))
    host.sizingOptions=[]
    let panel=NSWindow(contentRect:NSRect(x:0,y:0,width:248,height:230),styleMask:[.borderless],backing:.buffered,defer:false)
    panel.isReleasedWhenClosed=false;panel.contentViewController=host;panel.setContentSize(NSSize(width:248,height:230));host.view.layoutSubtreeIfNeeded()
    guard let rep=host.view.bitmapImageRepForCachingDisplay(in:host.view.bounds),!panel.isVisible else{exit(1)}
    host.view.cacheDisplay(in:host.view.bounds,to:rep);panel.close()
    print("PASS: real dashboard hidden render, CPU counter delta/missing data, clock default off, generic workspace exact ID, no links opened.")
    exit(0)
}
let app=NSApplication.shared;let delegate=Delegate();app.delegate=delegate;app.run()
