import AppKit
import SwiftUI
import Security
@MainActor final class ManualModel:ObservableObject {
    @Published private(set) var state=ManualState()
    @Published private(set) var eligible:Set<String>=[]
    @Published private(set) var feedback="Не проверено. Обновляется только по кнопке."
    private struct ReviewedBundle:Equatable {let url:URL;let cdHash:Data}
    private var verified:[String:ReviewedBundle]=[:]
    private var generation=UUID()
    private func exact(_ spec:ManualSpec)->ReviewedBundle? {
        // Only fixed, reviewed app identifiers and fixed relative bundle URLs.
        let u=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(spec.relativePath,isDirectory:true).standardizedFileURL
        guard u.resolvingSymlinksInPath()==u,Bundle(url:u)?.bundleIdentifier==spec.id else{return nil}
        var code:SecStaticCode?
        guard SecStaticCodeCreateWithPath(u as CFURL,[],&code)==errSecSuccess,let code,
              SecStaticCodeCheckValidity(code,SecCSFlags(rawValue:kSecCSStrictValidate),nil)==errSecSuccess else{return nil}
        var info:CFDictionary?
        guard SecCodeCopySigningInformation(code,SecCSFlags(rawValue:kSecCSSigningInformation),&info)==errSecSuccess,
              let values=info as? [String:Any],let hash=values[kSecCodeInfoUnique as String] as? Data,
              [20,32].contains(hash.count) else{return nil}
        return ReviewedBundle(url:u,cdHash:hash)
    }
    private func running(_ spec:ManualSpec,_ url:URL)->Bool? {
        let matches=NSRunningApplication.runningApplications(withBundleIdentifier:spec.id).filter{!$0.isTerminated}
        guard matches.allSatisfy({$0.bundleURL?.standardizedFileURL==url}) else{return nil}
        return !matches.isEmpty
    }
    func refresh(){
        guard !state.hasPending else{return}
        var e:Set<String>=[]
        var checked=0
        for spec in ManualSpec.allowed {
            guard let u=exact(spec),let r=running(spec,u.url) else{state.markUnknown(spec.id);continue}
            checked+=1
            if r && !state.selected.contains(spec.id) {e.insert(spec.id);verified[spec.id]=u}
            if state.selected.contains(spec.id) {
                guard verified[spec.id]==u else{state.markUnknown(spec.id);continue}
                if r {state.observedRunning(spec.id)} else {_=state.confirmedClosed(spec.id,exactAbsent:true)}
            }
        }
        eligible=e;feedback=checked == 0 ? "Не удалось безопасно проверить пакеты. App Sandbox может блокировать доступ. Ручной режим недоступен; разрешения не запрашиваются." : "Проверено пакетов: \(checked) из 3. Остальные не подтверждены. Другие приложения не просматриваются."
    }
    func select(_ id:String){
        guard !state.hasPending,let spec=ManualSpec.allowed.first(where:{$0.id==id}),let u=exact(spec),
              verified[id]==u,running(spec,u.url)==true else{feedback="Состояние изменилось. Обновите список.";return}
        if state.select(id,eligible:eligible){eligible.remove(id);feedback="Выйдите из выбранной утилиты её обычным меню «Завершить», самостоятельно сохраните работу. Затем нажмите «Проверить»."}
    }
    func reopen(_ id:String){
        guard !state.hasPending,let spec=ManualSpec.allowed.first(where:{$0.id==id}),let u=exact(spec),
              verified[id]==u,running(spec,u.url)==false,
              state.requestReopen(id,verified:true) else{feedback="Не открыто: приложение, путь или состояние изменились.";return}
        let gen=generation
        let config=NSWorkspace.OpenConfiguration();config.activates=false;config.addsToRecentItems=false
        feedback="Запрос на открытие отправлен; отменить его нельзя. Дождитесь подтверждения."
        NSWorkspace.shared.openApplication(at:u.url,configuration:config){[weak self] app,error in
            Task{@MainActor in
                guard let self,gen==self.generation else{return}
                let ok=error==nil && app?.bundleIdentifier==spec.id && app?.bundleURL?.standardizedFileURL==u.url && self.exact(spec)==u && self.running(spec,u.url)==true
                self.state.completed(id,exactRunning:ok);self.feedback=ok ? "Приложение запущено. Документы и окна не восстанавливались." : "Запуск не подтверждён."
            }
        }
    }
    func reset(){guard state.reset() else{feedback="Запрос уже отправлен. Очистка его не отменяет.";return};generation=UUID();eligible=[];verified=[:];feedback="Сеанс очищен. Никаких приложений не открыто или закрыто автоматически."}
}
struct PixelIcon:View {
    let name:String; let fallback:String; let size:CGFloat
    var body:some View {
        if let url=Bundle.main.url(forResource:name,withExtension:"png"),let icon=NSImage(contentsOf:url){Image(nsImage:icon).resizable().interpolation(.none).scaledToFit().frame(width:size,height:size)}
        else{Image(systemName:fallback).font(.system(size:size*0.5,weight:.semibold)).foregroundStyle(.white).frame(width:size,height:size)}
    }
}
struct Vortex:View {
    let items:[DemoItem]; let progress:Double;let reduce:Bool
    var body:some View {
        GeometryReader{g in
            let center=CGPoint(x:g.size.width*0.5,y:g.size.height*0.48)
            ZStack{
                RoundedRectangle(cornerRadius:20).fill(Color(red:0.065,green:0.07,blue:0.09))
                Canvas {ctx,size in
                    for i in 0..<90 {
                        let x=CGFloat((i*73+19)%997)/997*size.width
                        let y=CGFloat((i*179+11)%997)/997*size.height
                        ctx.fill(Path(ellipseIn:CGRect(x:x,y:y,width:i%11==0 ? 2:1,height:i%11==0 ? 2:1)),with:.color(.white.opacity(i%11==0 ? 0.5:0.11)))
                    }
                    for i in 0..<8 {
                        let r=CGFloat(48+i*9)
                        let p=Path(ellipseIn:CGRect(x:center.x-r,y:center.y-r*0.48,width:r*2,height:r*0.96))
                        ctx.stroke(p,with:.color(Color.white.opacity(0.06+Double(7-i)*0.024)),lineWidth:i==0 ? 2:0.7)
                    }
                }
                Circle().fill(RadialGradient(colors:[.black,.black,Color(white:0.15),Color.clear],center:.center,startRadius:20,endRadius:81)).frame(width:164,height:164).position(center)
                Circle().strokeBorder(Color(white:0.5),lineWidth:1.5).frame(width:105,height:105).position(center)
                Circle().fill(.black).frame(width:100,height:100).position(center)
                Image(systemName:"sparkle").font(.system(size:15)).foregroundStyle(.white.opacity(0.7)).position(x:center.x+52,y:center.y-26)
                ForEach(Array(items.enumerated()),id:\.element.id){i,item in
                    let a=Double(i)*Double.pi/2+0.35
                    let consumed=item.phase == .swallowed
                    let r=consumed ? 0:CGFloat(min(g.size.width*0.33,142))
                    let angle=a+(consumed && !reduce ? progress*3.1:0)
                    VStack(spacing:4){
                        PixelIcon(name:item.id=="demo-tools" ? "work":String(item.id.dropFirst(5)),fallback:item.symbol,size:48).background(Color(white:0.24),in:RoundedRectangle(cornerRadius:10)).overlay(RoundedRectangle(cornerRadius:10).stroke(item.phase == .planned ? Color.gray.opacity(0.9):.white.opacity(0.18),lineWidth:item.phase == .planned ? 2:1))
                        Text(item.title).font(.system(size:10,design:.monospaced))
                    }.foregroundStyle(.white).position(x:center.x+cos(angle)*r,y:center.y+sin(angle)*r*0.68)
                        .scaleEffect(consumed ? 0.1:1).opacity(consumed ? 0:1)
                }
                Text("HAPPY MAC • GRAVITY LAB").font(.system(size:10,weight:.semibold,design:.monospaced)).foregroundStyle(Color(white:0.65)).position(x:center.x,y:g.size.height-20)
            }
        }.accessibilityLabel("Иллюстрация чёрной дыры. Только визуальные значки, не настоящие окна.")
    }
}
struct HoleView:View {
    @Environment(\.accessibilityReduceMotion) var reduce
    @State var sim=Session(Session.sample)
    @State var progress=0.0
    @State var confirmDemo=false
    @State var sessionPlan:Set<String>=[]
    @State var manualMode=false
    @StateObject var manual=ManualModel()
    @State var selectedReopen:String?
    @State var askReopen=false
    let preview:Bool
    init(preview:Bool=false,manualPreview:Bool=false){self.preview=preview;_manualMode=State(initialValue:manualPreview);if preview {var d=Session(Session.sample);d.select("demo-notes");d.select("demo-tools");_sim=State(initialValue:d)}}
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack(alignment:.top){
                PixelIcon(name:"happy-mac-companion",fallback:"desktopcomputer",size:46)
                VStack(alignment:.leading,spacing:5){
                    Text("MACINTOSH / BLACK HOLE").font(.system(size:24,weight:.bold,design:.monospaced))
                    Text("Управляемая гравитация • без принудительного завершения").font(.system(size:11,design:.monospaced)).foregroundStyle(Color(white:0.72))
                }
                Spacer()
                Text(preview ? "ПРЕВЬЮ" : "ЛОКАЛЬНО").font(.system(size:10,weight:.bold,design:.monospaced)).padding(8).background(Color(white:0.2),in:Capsule())
            }
            HStack(spacing:6){
                Button("Симуляция"){manualMode=false}.disabled(manual.state.hasPending).buttonStyle(.plain).padding(.vertical,7).frame(maxWidth:.infinity).background(!manualMode ? Color(white:0.28):Color(white:0.13),in:RoundedRectangle(cornerRadius:7))
                Button("Ручной сеанс"){manualMode=true}.buttonStyle(.plain).padding(.vertical,7).frame(maxWidth:.infinity).background(manualMode ? Color(white:0.28):Color(white:0.13),in:RoundedRectangle(cornerRadius:7))
            }
            if !manualMode {
                HStack(alignment:.top,spacing:18){
                    Vortex(items:sim.items,progress:progress,reduce:reduce).frame(width:440,height:326)
                    VStack(alignment:.leading,spacing:10){
                        Text("ВЫБЕРИТЕ ЗНАЧКИ").font(.system(.caption,design:.monospaced).weight(.bold))
                        ForEach(sim.items){item in
                            HStack{
                                Image(systemName:item.symbol).frame(width:22)
                                Text(item.title).font(.system(size:13,design:.monospaced))
                                Spacer()
                                if item.phase == .swallowed {Button("Вернуть"){animate{_=sim.restore(item.id);progress=0}}.buttonStyle(.bordered)}
                                else {Button(item.phase == .planned ? "✓" : "+"){sim.select(item.id)}.buttonStyle(.bordered)}
                            }.padding(9).background(Color(white:0.12),in:RoundedRectangle(cornerRadius:8))
                        }
                        Text("План: \(sim.planned.count) · Внутри: \(sim.swallowed.count)").font(.system(.caption,design:.monospaced))
                        Button("Показать план и поглотить"){sessionPlan=Set(sim.planned.map(\.id));confirmDemo=true}.buttonStyle(.borderedProminent).tint(.gray).disabled(sim.planned.isEmpty)
                        Text("Симуляция не открывает и не закрывает приложения.").font(.caption).foregroundStyle(Color(white:0.72))
                    }.frame(width:288)
                }
            }else{
                HStack(alignment:.top,spacing:18){
                    Vortex(items:ManualSpec.allowed.enumerated().map{i,spec in
                        var item=DemoItem(id:i==0 ? "demo-folders":i==1 ? "demo-tools":"demo-settings",title:spec.title.replacingOccurrences(of:"Macintosh ",with:""),symbol:"app.fill")
                        let status=manual.state.states[spec.id]
                        item.phase=status == .closed || status == .requested ? .swallowed:status == .watching ? .planned:status == .running ? .reopened:.available
                        return item
                    },progress:1,reduce:reduce).frame(width:374,height:326)
                    VStack(alignment:.leading,spacing:10){
                        Text("Сохраните работу и завершите выбранную утилиту вручную. App Sandbox может ограничить режим. Мы не вызываем Quit.").font(.caption).fixedSize(horizontal:false,vertical:true)
                        Button("Проверить три утилиты"){animate{manual.refresh()}}.disabled(manual.state.hasPending)
                        ForEach(ManualSpec.allowed){spec in
                            VStack(alignment:.leading,spacing:4){
                                Text(spec.title).font(.system(size:12,weight:.semibold,design:.monospaced))
                                HStack{
                                    Text(manual.state.states[spec.id]?.rawValue ?? (manual.eligible.contains(spec.id) ? "Работает":"Не проверено")).foregroundStyle(Color(white:0.72)).font(.caption)
                                    Spacer()
                                    if manual.eligible.contains(spec.id){Button("Выбрать"){manual.select(spec.id)}.disabled(manual.state.hasPending)}
                                    if manual.state.states[spec.id] == .closed {Button("Открыть…"){selectedReopen=spec.id;askReopen=true}.disabled(manual.state.hasPending)}
                                }
                            }.padding(9).background(Color(white:0.12),in:RoundedRectangle(cornerRadius:9))
                        }
                        Text(manual.feedback).font(.caption).fixedSize(horizontal:false,vertical:true).foregroundStyle(Color(white:0.72))
                        Button("Очистить сеанс"){manual.reset()}.disabled(manual.state.hasPending)
                    }.frame(width:354)
                }
            }
            Divider()
            Text("Без фоновых служб • без force quit • без доступа к окнам/файлам • возврат ≠ восстановление документов").font(.system(size:10,design:.monospaced)).foregroundStyle(Color(white:0.72))
        }.padding(22).frame(width:798,height:486).foregroundStyle(Color(white:0.92)).background(Color(red:0.095,green:0.10,blue:0.12)).environment(\.colorScheme,.dark).preferredColorScheme(.dark)
        .alert("Поглотить только значки?",isPresented:$confirmDemo){Button("Отмена",role:.cancel){};Button("Поглотить"){animate{_=sim.swallow(sessionPlan);progress=1}}} message:{Text(sim.planned.map(\.title).joined(separator:", ")+" — только анимация, реальных приложений не касается.")}
        .alert("Открыть ранее выбранную утилиту?",isPresented:$askReopen){Button("Отмена",role:.cancel){selectedReopen=nil};Button("Открыть"){if let id=selectedReopen{manual.reopen(id)};selectedReopen=nil}} message:{Text("Откроется только ранее проверенный пакет с прежним CDHash. Отправленный запрос нельзя отменить. Документы, окна и состояние не восстанавливаются.")}
    }
    private func animate(_ f:()->Void){if reduce {f()} else {withAnimation(.easeInOut(duration:0.8),f)}}
}
@main struct BlackHoleApp:App {
    init(){
        if CommandLine.arguments.contains("--render-demo") {
            let renderer=ImageRenderer(content:HoleView(preview:true,manualPreview:CommandLine.arguments.contains("--manual-preview")))
            renderer.scale=2
            if let img=renderer.nsImage,let tiff=img.tiffRepresentation,let rep=NSBitmapImageRep(data:tiff),let png=rep.representation(using:.png,properties:[:]),let path=CommandLine.arguments.last {
                try? png.write(to:URL(fileURLWithPath:path));exit(0)
            };exit(2)
        }
    }
    var body:some Scene { Window("Macintosh Black Hole • candidate",id:"hole"){HoleView()}.windowResizability(.contentSize)}
}
