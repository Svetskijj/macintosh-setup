import Foundation
import AppKit
import SwiftUI

// Intentionally NOT a remote desktop, MDM, installer, shell, debugger or screen recorder.
// This fixed allowlist covers only our three approved iPhone apps. Watch has read-only info.
enum OwnApp: String, CaseIterable, Identifiable {
    case timer, health, care
    var id:String{rawValue}
    var label:String { switch self {case .timer:return "Macintosh Timer";case .health:return "Macintosh Health";case .care:return "System Care"} }
    var phoneID:String {switch self{case .timer:return "local.macintoshtimer.phone";case .health:return "local.macintosh.health.publicjournal.iphone";case .care:return "local.macintosh.systemcare.public.iphone"}}
    var watchID:String {switch self{case .timer:return "local.macintoshtimer.watch";case .health:return "local.macintosh.health.publicjournal.watch";case .care:return "local.macintosh.systemcare.public.watch"}}
    var glyph:String {switch self{case .timer:return "clock";case .health:return "macintosh-health";case .care:return "macintosh-system-care"}}
    func bundle(for platform:DevicePlatform)->String {platform == .phone ? phoneID : watchID}
}
enum DevicePlatform: String {case phone="iPhone",watch="Apple Watch"}
struct PhysicalDevice:Identifiable,Equatable {
    let id:UUID // Internal connection selector, not exposed to UI or messages.
    let platform:DevicePlatform;let model:String;let os:String
    let pairing:String;let tunnel:String;let transport:String;let developer:String;let ddi:Bool?
    var readyForRead:Bool{pairing=="paired" && tunnel=="connected" && developer=="enabled" && ddi==true}
    var readyToLaunch:Bool{platform == .phone && readyForRead && model.hasPrefix("iPhone ")}
    var readStatus:String{readyForRead ? "Доступно" : "Недоступно"}
}
enum OwnVersion:Equatable {
    case notChecked,installed(String,String),absent,unavailable
    var text:String {switch self {case .notChecked:return "Не проверено";case .installed(let v,let b):return b.isEmpty ? v : "\(v) · build \(b)";case .absent:return "Не установлено";case .unavailable:return "Нет подтверждения"}}
    var isInstalled:Bool{if case .installed=self{return true};return false}
}
enum WorkbenchError:Error,Equatable {case malformed,unavailable,timeout,denied,stale,notInstalled}

// Typed invocation, with no arbitrary strings, shell, install, pair, reset, debugger or env injection.
enum Command:Equatable {
    case devices
    case appInfo(UUID,DevicePlatform,OwnApp)
    case launchPhone(UUID,OwnApp)
    var arguments:[String]{
        let output=["--quiet","--timeout","15","--json-output","-"]
        switch self{
        case .devices:return ["devicectl","list","devices"]+output
        case .appInfo(let id,let platform,let app):return ["devicectl","device","info","apps","--device",id.uuidString,"--bundle-id",app.bundle(for:platform)]+output
        case .launchPhone(let id,let app):return ["devicectl","device","process","launch","--device",id.uuidString]+output+[app.phoneID]
        }
    }
}
struct RunOutput {let status:Int32;let data:Data;let timedOut:Bool}
protocol ProcessRunning {func run(_ command:Command) async -> RunOutput}
private final class CappedOutput:@unchecked Sendable {
    private var data=Data();private var overflow=false;private let lock=NSLock();private let cap=1024*1024
    func append(_ bytes:Data){lock.lock();defer{lock.unlock()};if data.count+bytes.count<=cap{data.append(bytes)}else{overflow=true}}
    func result()->Data{lock.lock();defer{lock.unlock()};return overflow ? Data() : data}
}
struct OfficialRunner:ProcessRunning {
    func run(_ command:Command) async -> RunOutput {
        await withCheckedContinuation{continuation in
            DispatchQueue.global(qos:.utility).async {
                let p=Process();p.executableURL=URL(fileURLWithPath:"/usr/bin/xcrun");p.arguments=command.arguments
                // Avoid inheriting tokens, DEVICECTL_CHILD_ environment or shell settings.
                p.environment=["PATH":"/usr/bin:/bin:/usr/sbin:/sbin","HOME":FileManager.default.homeDirectoryForCurrentUser.path,"LANG":"en_US.UTF-8"]
                let pipe=Pipe();p.standardOutput=pipe;p.standardError=FileHandle.nullDevice
                let output=CappedOutput(),reader=DispatchGroup();reader.enter()
                DispatchQueue.global(qos:.utility).async {defer{reader.leave()};while true{let data=pipe.fileHandleForReading.readData(ofLength:8192);if data.isEmpty{break};output.append(data)}}
                do{try p.run()}catch{try? pipe.fileHandleForWriting.close();continuation.resume(returning:RunOutput(status:-1,data:Data(),timedOut:false));return}
                try? pipe.fileHandleForWriting.close()
                let end=Date().addingTimeInterval(23)
                while p.isRunning && Date()<end{Thread.sleep(forTimeInterval:0.08)}
                let timeout=p.isRunning
                if timeout {p.terminate()} // Only our command subprocess, never a remote/third-party app.
                let deadline=Date().addingTimeInterval(2)
                while p.isRunning && Date()<deadline{Thread.sleep(forTimeInterval:0.05)}
                _=reader.wait(timeout:.now()+2)
                let code=p.isRunning ? -1:p.terminationStatus
                continuation.resume(returning:RunOutput(status:code,data:timeout ? Data():output.result(),timedOut:timeout))
            }
        }
    }
}
struct DeviceParser {
    static func json(_ out:RunOutput)throws->[String:Any]{
        if out.timedOut{throw WorkbenchError.timeout};guard out.status==0,!out.data.isEmpty else{throw WorkbenchError.unavailable}
        guard let j=try? JSONSerialization.jsonObject(with:out.data) as? [String:Any],let r=j["result"] as? [String:Any] else{throw WorkbenchError.malformed}
        if let info=j["info"] as? [String:Any],let outcome=info["outcome"] as? String,outcome.lowercased() != "success"{throw WorkbenchError.unavailable}
        return r
    }
    static func cleanVersion(_ value:Any?)->String {
        guard let s=value as? String,s.count<=25,!s.isEmpty,s.utf8.allSatisfy({(48...57).contains($0)||$0==46||$0==45||$0==43||$0==95||(65...90).contains($0)||(97...122).contains($0)}) else{return ""};return s
    }
    static func safeModel(_ hw:[String:Any],_ platform:DevicePlatform)->String {
        if let m=hw["marketingName"] as? String,m.hasPrefix(platform.rawValue),m.count<=80,m.unicodeScalars.allSatisfy({($0.isASCII && (CharacterSet.alphanumerics.contains($0)||" ()-.,".unicodeScalars.contains($0)))}){return m}
        if let p=hw["productType"] as? String,p.count<30,p.range(of:platform == .phone ? "^iPhone[0-9]+,[0-9]+$":"^Watch[0-9]+,[0-9]+$",options:.regularExpression) != nil{return p}
        return "Модель не определена"
    }
    static func known(_ val:Any?,_ allowed:[String])->String {guard let s=val as? String,allowed.contains(s) else{return "unknown"};return s}
    static func parseDevices(_ out:RunOutput)throws->[PhysicalDevice]{
        let r=try json(out);guard let rows=r["devices"] as? [[String:Any]],rows.count<=100 else{throw WorkbenchError.malformed}
        var result=[PhysicalDevice](),seen=Set<UUID>()
        for row in rows {
            guard let raw=row["identifier"] as? String,let id=UUID(uuidString:raw),let hw=row["hardwareProperties"] as? [String:Any],let props=row["deviceProperties"] as? [String:Any],let conn=row["connectionProperties"] as? [String:Any] else{continue}
            let platform:DevicePlatform
            switch hw["deviceType"] as? String{case "iPhone":platform = .phone;case "appleWatch":platform = .watch;default:continue}
            // Paired physical devices only; no discovery/pairing/wake attempt performed here.
            let pairing=known(conn["pairingState"],["paired","unpaired","pairing"]);guard pairing=="paired",seen.insert(id).inserted else{continue}
            result.append(PhysicalDevice(id:id,platform:platform,model:safeModel(hw,platform),os:cleanVersion(props["osVersionNumber"]),pairing:pairing,tunnel:known(conn["tunnelState"],["connected","disconnected","connecting"]),transport:known(conn["transportType"],["wired","localNetwork","sameMachine","wireless"]),developer:known(props["developerModeStatus"],["enabled","disabled"]),ddi:props["ddiServicesAvailable"] as? Bool))
        }
        return result.sorted{($0.platform.rawValue,$0.model)<($1.platform.rawValue,$1.model)}
    }
    static func parseVersion(_ out:RunOutput,_ exactBundleID:String)throws->OwnVersion {
        let r=try json(out);guard let rows=r["apps"] as? [[String:Any]],rows.count<=1 else{throw WorkbenchError.malformed}
        guard let one=rows.first else{return .absent};guard one["bundleIdentifier"] as? String==exactBundleID else{throw WorkbenchError.denied}
        let v=cleanVersion(one["version"]),b=cleanVersion(one["bundleVersion"]);guard !v.isEmpty else{throw WorkbenchError.malformed};return .installed(v,b)
    }
}
struct LaunchConfirmation:Equatable {
    let deviceID:UUID;let model:String;let app:OwnApp
}
struct DeviceService {
    let runner:ProcessRunning
    func devices()async throws->[PhysicalDevice]{try DeviceParser.parseDevices(await runner.run(.devices))}
    func version(_ device:PhysicalDevice,_ app:OwnApp)async throws->OwnVersion {
        guard device.readyForRead else{throw WorkbenchError.unavailable}
        return try DeviceParser.parseVersion(await runner.run(.appInfo(device.id,device.platform,app)),app.bundle(for:device.platform))
    }
    static func prepare(_ selected:PhysicalDevice?,_ app:OwnApp,_ version:OwnVersion)throws->LaunchConfirmation {
        guard let d=selected,d.readyToLaunch else{throw WorkbenchError.denied};guard version.isInstalled else{throw WorkbenchError.notInstalled};return LaunchConfirmation(deviceID:d.id,model:d.model,app:app)
    }
    // Called exclusively after an explicit user confirmation identifying the physical model + app.
    func confirmedLaunch(_ confirmed:LaunchConfirmation,_ currentSelection:PhysicalDevice?)async throws {
        guard let selected=currentSelection,selected.id==confirmed.deviceID,selected.model==confirmed.model,selected.readyToLaunch else{throw WorkbenchError.stale}
        let fresh=try await devices()
        guard fresh.filter({$0.platform == .phone && $0.model==confirmed.model}).count==1,let d=fresh.first(where:{$0.id==confirmed.deviceID}),d.model==confirmed.model,d.readyToLaunch else{throw WorkbenchError.stale}
        let verifiedVersion=try await version(d,confirmed.app);guard verifiedVersion.isInstalled else{throw WorkbenchError.notInstalled}
        // Exactly 3 compiled iPhone IDs; never launches Watch or other apps. No --terminate-existing.
        _ = try DeviceParser.json(await runner.run(.launchPhone(d.id,confirmed.app)))
    }
}

@MainActor final class WorkbenchModel:ObservableObject {
    @Published var devices:[PhysicalDevice]=[]
    @Published var selection:UUID?
    @Published var versions:[OwnApp:OwnVersion]=[:]
    @Published var busy=false
    @Published var status="Готов к ручному обновлению. Никаких автоматических подключений."
    @Published var pending:LaunchConfirmation?
    @Published var showConfirmation=false
    let service:DeviceService;let demo:Bool
    init(service:DeviceService,demo:Bool=false){self.service=service;self.demo=demo}
    var selected:PhysicalDevice?{devices.first{$0.id==selection}}
    func choose(_ d:PhysicalDevice){guard !busy else{return};selection=d.id;versions=[:];pending=nil;status="Выбрано: \(d.model). Для версий нажмите кнопку проверки."}
    func refresh()async {guard !busy,!demo else{return};busy=true;defer{busy=false};pending=nil;versions=[:];do{devices=try await service.devices();if !devices.contains(where:{$0.id==selection}){selection=nil};status=devices.isEmpty ? "Нет доступных сопряжённых iPhone/Watch." : "Список устройств обновлён. Выберите физическое устройство."}catch{devices=[];selection=nil;status="Не удалось получить подтверждённый список: \(friendly(error))"}}
    func checkVersions()async {guard !busy,!demo,let device=selected,device.readyForRead else{return};busy=true;defer{busy=false};versions=[:];pending=nil
        for a in OwnApp.allCases{do{versions[a]=try await service.version(device,a)}catch{versions[a] = .unavailable}}
        status="Проверка только трёх наших приложений завершена."
    }
    func requestLaunch(_ a:OwnApp){guard !busy,!demo else{return};guard let d=selected,devices.filter({$0.platform==d.platform && $0.model==d.model}).count==1 else{status="Одинаковые физические модели. Запуск заблокирован до однозначного выбора.";return};do{pending=try DeviceService.prepare(selected,a,versions[a] ?? .notChecked);showConfirmation=true}catch{status=friendly(error)}}
    func confirm()async{guard !busy,!demo,let p=pending else{return};let current=selected;pending=nil;showConfirmation=false;busy=true;defer{busy=false};do{try await service.confirmedLaunch(p,current);status="Команда открытия \(p.app.label) принята. Фактический экран iPhone не проверяется."}catch{status="Запуск не подтверждён: \(friendly(error))"}}
    func cancel(){pending=nil;showConfirmation=false;status="Запуск отменён. Ничего не открыто."}
    func friendly(_ error:Error)->String {switch error as? WorkbenchError{case .timeout:return "Время ожидания истекло.";case .malformed:return "Неожиданный формат официального ответа.";case .stale:return "Устройство изменилось или связь потеряна.";case .denied:return "Запуск запрещён этой конфигурацией.";case .notInstalled:return "Приложение не подтверждено установленным.";default:return "Недоступно. Проверьте штатное подключение в Xcode."}}
}

struct WorkbenchView:View {
    @ObservedObject var model:WorkbenchModel
    let icons:URL
    private let surface=Color(white:0.15)
    func glyph(_ key:String,_ size:CGFloat=40)->some View {Group{if let im=NSImage(contentsOf:icons.appendingPathComponent(key+".png")){Image(nsImage:im).resizable().interpolation(.none).scaledToFit()}else{Image(systemName:"square.dashed")}}.frame(width:size,height:size)}
    func flag(_ label:String,_ okay:Bool)->some View {HStack(spacing:4){Image(systemName:okay ? "checkmark.circle.fill":"circle").font(.system(size:10));Text(label).font(.system(size:10,design:.monospaced))}.foregroundStyle(okay ? Color(white:0.9):Color(white:0.5))}
    @ViewBuilder func deviceCard(_ d:PhysicalDevice)->some View{Button(action:{model.choose(d)}){VStack(alignment:.leading,spacing:9){HStack{glyph(d.platform == .phone ? "phone":"watch",36);VStack(alignment:.leading,spacing:4){Text(d.model).font(.system(size:12,weight:.bold,design:.monospaced));Text("\(d.os.isEmpty ? "OS ?":d.os) · \(d.transport=="wired" ? "Кабель":d.transport=="unknown" ? "Связь ?":"Локально")").font(.system(size:10,design:.monospaced)).foregroundStyle(.secondary)};Spacer();Image(systemName:model.selection==d.id ? "circle.inset.filled":"circle").font(.system(size:15))};HStack(spacing:10){flag("PAR",d.pairing=="paired");flag("LINK",d.tunnel=="connected");flag("DEV",d.developer=="enabled");flag("DDI",d.ddi==true)}}.padding(9).background(model.selection==d.id ? Color(white:0.24):surface,in:RoundedRectangle(cornerRadius:10))}.buttonStyle(.plain).disabled(model.busy).accessibilityLabel("Выбрать \(d.model), \(d.readStatus)")}
    @ViewBuilder func deviceList()->some View{VStack(spacing:7){ForEach(model.devices){deviceCard($0)};if model.devices.isEmpty{Text("Нет проверенных устройств.\nНажмите «Обновить».").font(.system(size:12,design:.monospaced)).foregroundStyle(.secondary).frame(maxWidth:.infinity,minHeight:120)}}}
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack{glyph("phone",42);VStack(alignment:.leading,spacing:4){Text("MACINTOSH DEVICE WORKBENCH").font(.system(size:21,weight:.bold,design:.monospaced));Text("Официальный Xcode • собственные устройства").font(.system(size:11,design:.monospaced)).foregroundStyle(.secondary)};Spacer();Button(action:{Task{await model.refresh()}}){Text(model.busy ? "Проверяем…":"Обновить").font(.system(size:12,design:.monospaced)).padding(8).background(surface,in:RoundedRectangle(cornerRadius:7))}.buttonStyle(.plain).disabled(model.busy)}
            HStack(alignment:.top,spacing:14){VStack(alignment:.leading,spacing:8){Text("СОПРЯЖЁННЫЕ УСТРОЙСТВА").font(.system(size:11,weight:.bold,design:.monospaced)).foregroundStyle(.secondary);if model.demo{deviceList()}else{ScrollView{deviceList()}};Spacer(minLength:0)}.frame(width:330)
                VStack(alignment:.leading,spacing:10){Text("НАШИ ПРИЛОЖЕНИЯ").font(.system(size:11,weight:.bold,design:.monospaced)).foregroundStyle(.secondary)
                    if let d=model.selected {Text(d.model).font(.system(size:16,weight:.bold,design:.monospaced));Text(d.readyForRead ? "Официальная связь подтверждена":"Нет подтверждённой связки DEV/DDI/TUNNEL").font(.system(size:11,design:.monospaced)).foregroundStyle(.secondary)} else{Text("Выберите физическое устройство").font(.system(size:14,design:.monospaced)).foregroundStyle(.secondary)}
                    ForEach(OwnApp.allCases){a in HStack(spacing:9){glyph(a.glyph,37);VStack(alignment:.leading,spacing:3){Text(a.label).font(.system(size:13,weight:.semibold,design:.monospaced));Text((model.versions[a] ?? .notChecked).text).font(.system(size:11,design:.monospaced)).foregroundStyle(.secondary)};Spacer();Button(action:{model.requestLaunch(a)}){Text("Открыть").font(.system(size:10,design:.monospaced)).padding(7).background(Color.white.opacity(0.1),in:RoundedRectangle(cornerRadius:5))}.buttonStyle(.plain).disabled(model.busy || model.selected?.readyToLaunch != true || model.versions[a]?.isInstalled != true)}.padding(9).background(surface,in:RoundedRectangle(cornerRadius:10))}
                    Button(action:{Task{await model.checkVersions()}}){Text("Проверить версии только 3 приложений").font(.system(size:11,weight:.medium,design:.monospaced)).padding(9).frame(maxWidth:.infinity).background(surface,in:RoundedRectangle(cornerRadius:7))}.buttonStyle(.plain).disabled(model.busy || model.selected?.readyForRead != true)
                    if model.selected?.platform == .watch{Text("Watch: только чтение версий, без запуска.").font(.system(size:10,design:.monospaced)).foregroundStyle(.secondary)}
                    Spacer(minLength:0)
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
            VStack(alignment:.leading,spacing:5){Text("СОСТОЯНИЕ").font(.system(size:10,weight:.bold,design:.monospaced)).foregroundStyle(.secondary);Text(model.status).font(.system(size:12,design:.monospaced)).fixedSize(horizontal:false,vertical:true);Text("PAR — сопряжение · LINK — связь · DEV — Developer Mode · DDI — поддержка Xcode") .font(.system(size:10,design:.monospaced)).foregroundStyle(.secondary);Text("Не видеоповтор • без паролей, экрана, общего управления, MDM, установки и перезапуска").font(.system(size:10,design:.monospaced)).foregroundStyle(.secondary)}.padding(11).frame(maxWidth:.infinity,alignment:.leading).background(surface,in:RoundedRectangle(cornerRadius:10))
        }.padding(16).foregroundStyle(Color(white:0.94)).background(Color(white:0.09)).frame(width:800,height:520)
        .alert("Подтверждение физического iPhone",isPresented:$model.showConfirmation){
            Button("Отмена",role:.cancel){model.cancel()};Button("Подтверждаю — открыть"){Task{await model.confirm()}}
        }message:{if let c=model.pending{Text("Устройство: \(c.model)\nОткрыть только \(c.app.label)? Убедитесь, что выбрано ваше физическое устройство. Установка и другие операции не выполняются.")}}
    }
}
@MainActor final class WorkbenchDelegate:NSObject,NSApplicationDelegate {
    var window:NSWindow?;let model=WorkbenchModel(service:DeviceService(runner:OfficialRunner()));let icons:URL
    init(icons:URL){self.icons=icons}
    func applicationDidFinishLaunching(_ notification:Notification){let w=NSWindow(contentRect:NSRect(x:0,y:0,width:800,height:520),styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false);w.title="Macintosh Device Workbench";w.isReleasedWhenClosed=false;w.contentView=NSHostingView(rootView:WorkbenchView(model:model,icons:icons));w.center();w.makeKeyAndOrderFront(nil);window=w}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
}

private func fixture(_ object:[String:Any])->RunOutput{RunOutput(status:0,data:(try! JSONSerialization.data(withJSONObject:object)),timedOut:false)}
private func fakeDevice(_ id:UUID,_ phone:Bool=true,_ ready:Bool=true,_ model:String?=nil)->[String:Any]{["identifier":id.uuidString,"name":"PRIVATE NAME FIXTURE","hardwareProperties":["deviceType":phone ? "iPhone":"appleWatch","marketingName":model ?? (phone ? "iPhone Demo":"Apple Watch Demo")],"deviceProperties":["osVersionNumber":"27.3","developerModeStatus":"enabled","ddiServicesAvailable":ready],"connectionProperties":["pairingState":"paired","tunnelState":ready ? "connected":"disconnected","transportType":phone ? "wired":"sameMachine"]]}
private final class MockRunner:ProcessRunning {
    var calls=[Command]();var answers=[RunOutput]()
    func run(_ command:Command)async->RunOutput{calls.append(command);return answers.isEmpty ? RunOutput(status:1,data:Data(),timedOut:false):answers.removeFirst()}
}
@main struct WorkbenchMain {
    static func arg(_ flag:String)->String?{let a=CommandLine.arguments;guard let i=a.firstIndex(of:flag),a.count>i+1 else{return nil};return a[i+1]}
    @MainActor static func main()async{
        let icons=Bundle.main.resourceURL!.appendingPathComponent("Icons")
        if CommandLine.arguments.contains("--self-test"){do{try await tests();print("SELF TEST PASS")}catch{fputs("SELF TEST FAIL\n",stderr);exit(1)};return}
        if CommandLine.arguments.contains("--audit-readiness") {do{let svc=DeviceService(runner:OfficialRunner());let rows=try await svc.devices();print("Paired physical devices: \(rows.count)");for row in rows{print("\(row.platform.rawValue) modelReady=\(row.model != "Модель не определена") readReady=\(row.readyForRead) phoneLaunchReady=\(row.readyToLaunch)");if row.readyForRead {for own in OwnApp.allCases{do{let version=try await svc.version(row,own);print("  \(own.label): \(version.text)")}catch{print("  \(own.label): not verified")}}}};print("READ ONLY AUDIT; no launches")}catch{fputs("READINESS UNAVAILABLE\n",stderr);exit(1)};return}
        let app=NSApplication.shared
        if let path=arg("--render-demo"){app.setActivationPolicy(.accessory);let model=WorkbenchModel(service:DeviceService(runner:MockRunner()),demo:true);let id=UUID();let list=fixture(["result":["devices":[fakeDevice(id),fakeDevice(UUID(),false,false)]]]);model.devices=(try? DeviceParser.parseDevices(list)) ?? [];model.selection=id;model.versions=[.timer:.installed("1.2.3","4"),.health:.installed("2.0","1"),.care:.notChecked];model.status="ДЕМО: синтетические устройства и версии; ни один запуск не производится.";let r=ImageRenderer(content:WorkbenchView(model:model,icons:icons));r.scale=2;guard let image=r.nsImage,let t=image.tiffRepresentation,let rep=NSBitmapImageRep(data:t),let png=rep.representation(using:.png,properties:[:]) else{exit(1)};do{try png.write(to:URL(fileURLWithPath:path),options:.withoutOverwriting);print("PREVIEW PASS")}catch{exit(1)};return}
        app.setActivationPolicy(.regular);let d=WorkbenchDelegate(icons:icons);app.delegate=d;withExtendedLifetime(d){app.run()}
    }
    static func tests()async throws{
        func require(_ value:Bool)throws{if !value{throw WorkbenchError.malformed}}
        func reject(_ action:()throws->Void)throws{do{try action()}catch{return};throw WorkbenchError.denied}
        let id=UUID(),watchID=UUID();let list=fixture(["result":["devices":[fakeDevice(id),fakeDevice(watchID,false,false)]]]);let ds=try DeviceParser.parseDevices(list);guard let phone=ds.first(where:{$0.id==id}),let watch=ds.first(where:{$0.id==watchID}) else{throw WorkbenchError.malformed};try require(phone.model=="iPhone Demo" && !phone.model.contains("PRIVATE") && phone.readyToLaunch && !watch.readyToLaunch)
        let ver=fixture(["result":["apps":[["bundleIdentifier":OwnApp.timer.phoneID,"version":"1.2.3","bundleVersion":"4"]]]]);let status=try DeviceParser.parseVersion(ver,OwnApp.timer.phoneID);try require(status == .installed("1.2.3","4"));try reject{_=try DeviceParser.parseVersion(ver,OwnApp.health.phoneID)};try reject{_=try DeviceService.prepare(watch,.timer,status)};try reject{_=try DeviceService.prepare(phone,.timer,.absent)}
        let c=try DeviceService.prepare(phone,.timer,status);let mock=MockRunner();let service=DeviceService(runner:mock);try require(mock.calls.isEmpty);mock.answers=[list,ver,fixture(["result":["process":["status":"started"]]])];try await service.confirmedLaunch(c,phone);try require(mock.calls==[.devices,.appInfo(id,.phone,.timer),.launchPhone(id,.timer)])
        let launches=OwnApp.allCases.map{Command.launchPhone(id,$0).arguments};try require(Set(launches.compactMap{$0.last})==Set(OwnApp.allCases.map{ $0.phoneID }));try require(launches.allSatisfy{!$0.contains("--terminate-existing") && !$0.contains("--console") && !$0.contains("--environment-variables") && $0.contains("--device")})
        let bad=MockRunner();bad.answers=[fixture(["result":["devices":[fakeDevice(id,true,false)]]])];let badService=DeviceService(runner:bad);do{try await badService.confirmedLaunch(c,phone);throw WorkbenchError.denied}catch WorkbenchError.stale{};try require(bad.calls==[.devices]);let duplicate=MockRunner();duplicate.answers=[fixture(["result":["devices":[fakeDevice(id),fakeDevice(UUID())]]])];let duplicateService=DeviceService(runner:duplicate);do{try await duplicateService.confirmedLaunch(c,phone);throw WorkbenchError.denied}catch WorkbenchError.stale{};try require(duplicate.calls==[.devices]);try require(Command.appInfo(watchID,.watch,.care).arguments.contains(OwnApp.care.watchID));print("Fixtures: device privacy/model only; disconnected Watch blocked; exact bundle filter; explicit confirmation gating; stale disconnect rejected; 3 fixed launch IDs; mock runner only. No physical commands.")
    }
}
