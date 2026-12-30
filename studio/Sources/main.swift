import SwiftUI
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import AVFoundation
import CoreVideo
import CoreMedia

enum Scene: String, CaseIterable, Identifiable {
    case retro = "Ретро-паттерн", icons = "Иконки", finder = "Окна", paint = "Холст", startup = "Рабочий стол", control = "Панель"
    var id: String { rawValue }
    var filename: String {
        switch self { case .retro: return "RetroPattern.png"; case .icons: return "PixelTiles.png"; case .finder: return "WindowGrid.png"; case .paint: return "DrawingBoard.png"; case .startup: return "WelcomeDesk.png"; case .control: return "SettingsGrid.png" }
    }
    var stencil: Bool { self == .icons }
    var resource: URL { (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent(filename) }
}
enum Theme: String, CaseIterable, Identifiable {
    case gray = "Gray", light = "Light", graphite = "Graphite"
    var id: String { rawValue }
    var background: CGFloat { switch self {case .gray:return 0.62;case .light:return 0.82;case .graphite:return 0.23} }
    var ink: CGFloat { self == .graphite ? 0.82 : 0.055 }
    var paper: CGFloat { switch self {case .gray:return 0.90;case .light:return 0.98;case .graphite:return 0.36} }
    var dot: CGFloat { self == .graphite ? 0.29 : background-0.09 }
    var uiPaper: Color { Color(white:Double(paper)) }
    var uiInk: Color { Color(white:Double(ink)) }
}
enum MotionMode: String, CaseIterable, Identifiable {
 case smooth = "Macintosh · плавно", pan = "Панорама", zoom = "Приближение", tilt = "Наклон", crossfade = "Смена сцен", all = "Все переходы"
 var id:String { rawValue }
 var cyclesScenes:Bool { self == .smooth || self == .crossfade || self == .all }
}
enum Format: String, CaseIterable, Identifiable {
    case phone = "iPhone", mac = "Mac"
    var id:String { rawValue }
    var dimensions:(Int,Int) { self == .phone ? (1290,2796) : (2880,1800) }
    var preview:(Int,Int) { self == .phone ? (430,932) : (960,600) }
    var ratio:CGFloat { self == .phone ? 1290.0/2796.0 : 1.6 }
}

enum StudioError: LocalizedError {
    case resource(String), context, export(String)
    var errorDescription: String? {
        switch self { case .resource(let s): return "Не удалось прочитать иллюстрацию: "+s
        case .context:return "Не удалось подготовить изображение"
        case .export(let s):return s }
    }
}
private func mono(_ v: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(gray: max(0,min(1,v)), alpha:alpha)
}

final class SceneRenderer {
    private var images: [String:CGImage] = [:]
    let missing: [String]
    init() {
        var absent:[String]=[]
        for scene in Scene.allCases {
            let resource=scene.resource
            guard let src=CGImageSourceCreateWithURL(resource as CFURL,nil),
                  let original=CGImageSourceCreateImageAtIndex(src,0,nil) else {
                absent.append(scene.filename);continue
            }
            for theme in Theme.allCases {
                if scene == .retro && theme == .gray { images[scene.rawValue+"."+theme.rawValue]=original;continue }
                if let tinted=Self.tint(original,theme:theme,stencil:scene.stencil) {
                    images[scene.rawValue+"."+theme.rawValue]=tinted
                }
            }
        }
        missing=absent
    }
    private static func tint(_ image: CGImage, theme:Theme, stencil:Bool)->CGImage? {
        let w=image.width,h=image.height,row=w*4
        var px=[UInt8](repeating:0,count:row*h)
        let bitmap=CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let worked=px.withUnsafeMutableBytes { raw -> Bool in
            guard let g=CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:row,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:bitmap) else{return false}
            g.setBlendMode(.copy);g.interpolationQuality = .none;g.draw(image,in:CGRect(x:0,y:0,width:w,height:h));return true
        }
        guard worked else{return nil}
        for i in stride(from:0,to:px.count,by:4) {
            let a=CGFloat(px[i+3])/255
            let l:CGFloat = a == 0 ? 1 : min(1,(CGFloat(px[i])+CGFloat(px[i+1])+CGFloat(px[i+2]))/(3*255*a))
            let alpha=stencil ? a*(1-l) : a
            let shade=stencil ? theme.ink : (theme.ink+(theme.paper-theme.ink)*l)
            let channel=UInt8(max(0,min(255,(shade*alpha*255).rounded())))
            px[i]=channel;px[i+1]=channel;px[i+2]=channel;px[i+3]=UInt8(max(0,min(255,(alpha*255).rounded())))
        }
        guard let data=CGDataProvider(data:Data(px) as CFData) else{return nil}
        return CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:row,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:bitmap),provider:data,decode:nil,shouldInterpolate:false,intent:.defaultIntent)
    }
    struct FramePlan {
        let first:Scene
        let second:Scene?
        let phase:Double
        let alpha:Double
    }
    struct LayerTransform {
        let width:CGFloat,height:CGFloat,dx:CGFloat,dy:CGFloat,angle:Double
    }
    func source(scene:Scene,theme:Theme)->CGImage? {images[scene.rawValue+"."+theme.rawValue]}
    func framePlan(scene:Scene,theme:Theme,phase:Double,mode:MotionMode,sceneLimit:Int?=nil)->FramePlan {
        let available=Scene.allCases.filter{source(scene:$0,theme:theme) != nil}
        let wrapped=phase-floor(phase)
        guard mode.cyclesScenes,available.count>1,let start=available.firstIndex(of:scene) else{
            return FramePlan(first:scene,second:nil,phase:wrapped,alpha:0)
        }
        let count=min(available.count,max(2,sceneLimit ?? available.count))
        let scenes=(0..<count).map{available[(start+$0)%available.count]}
        let frame=wrapped*Double(count)
        let segment=min(count-1,Int(frame)),local=frame-Double(segment)
        if local>0.42 {
            let t=max(0,min(1,(local-0.42)/0.58)),alpha=t*t*t*(t*(t*6-15)+10)
            return FramePlan(first:scenes[segment],second:scenes[(segment+1)%count],phase:local,alpha:alpha)
        }
        return FramePlan(first:scenes[segment],second:nil,phase:local,alpha:0)
    }
    func transform(source:CGImage,width w:CGFloat,height h:CGFloat,zoom:Double,phase p:Double,mode:MotionMode)->LayerTransform {
        let iw=CGFloat(source.width),ih=CGFloat(source.height)
        let cycle=2*Double.pi*p
        let hasPan = mode == .pan || mode == .all || mode == .smooth
        let hasZoom = mode == .zoom || mode == .all || mode == .smooth
        let hasTilt = mode == .tilt || mode == .all || mode == .smooth
        let gentle = mode == .smooth
        let zoomExtra = hasZoom ? 1.0+(gentle ? 0.085 : 0.14)*(0.5-0.5*cos(cycle)) : 1.0
        let angle = hasTilt ? (gentle ? 0.025 : 0.045)*sin(cycle) : 0
        let rotationScale=hasTilt ? (gentle ? 1.12 : 1.18) : 1.0
        let scale=max(w/iw,h/ih)*CGFloat(zoom*zoomExtra*rotationScale)
        let sw=iw*scale,sh=ih*scale
        let dx=hasPan ? (sw-w)*(gentle ? 0.16 : 0.23)*CGFloat(sin(cycle)) : 0
        let dy=hasPan ? (sh-h)*(gentle ? 0.13 : 0.18)*CGFloat(cos(cycle)) : 0
        return LayerTransform(width:sw,height:sh,dx:dx,dy:dy,angle:angle)
    }
    func image(scene:Scene,theme:Theme,width:Int,height:Int,zoom:Double,phase:Double,mode:MotionMode = .pan, sceneLimit:Int? = nil) throws -> CGImage {
        guard let g=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{throw StudioError.context}
        let w=CGFloat(width),h=CGFloat(height)
        func drawScene(_ current:Scene,_ p:Double) throws {
            guard let source=images[current.rawValue+"."+theme.rawValue] else{throw StudioError.resource(current.filename)}
            g.setFillColor(mono(theme.background));g.fill(CGRect(x:0,y:0,width:w,height:h))
            let pixel=max(2,Int(round(w/430))*2),step=pixel*4
            let shift=0 // Stable dither: never jumps at a loop boundary.
            if current.stencil {
                g.setFillColor(mono(theme.dot))
                for y in stride(from:-step,to:height+step,by:step){for x in stride(from:-step,to:width+step,by:step){
                    let offset=(abs(y/step)%2)*step/2
                    g.fill(CGRect(x:x+shift+offset,y:y+shift,width:pixel,height:pixel))
                }}
            }
            g.interpolationQuality = .medium
            let t=transform(source:source,width:w,height:h,zoom:zoom,phase:p,mode:mode)
            g.saveGState();g.translateBy(x:w/2,y:h/2);g.rotate(by:CGFloat(t.angle))
            g.draw(source,in:CGRect(x:-t.width/2+t.dx,y:-t.height/2+t.dy,width:t.width,height:t.height))
            g.restoreGState()
        }
        let plan=framePlan(scene:scene,theme:theme,phase:phase,mode:mode,sceneLimit:sceneLimit)
        try drawScene(plan.first,plan.phase)
        if let second=plan.second {
            g.saveGState();g.setAlpha(CGFloat(plan.alpha));g.beginTransparencyLayer(auxiliaryInfo:nil)
            try drawScene(second,plan.phase)
            g.endTransparencyLayer();g.restoreGState()
        }
        guard let image=g.makeImage() else{throw StudioError.context};return image
    }
}

func writePNG(_ image:CGImage,to url:URL) throws {
    guard let dest=CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString,1,nil) else{throw StudioError.export("Не удалось создать PNG")}
    CGImageDestinationAddImage(dest,image,nil)
    guard CGImageDestinationFinalize(dest) else{throw StudioError.export("Не удалось сохранить PNG")}
}

func writeMovie(_ renderer:SceneRenderer,scene:Scene,theme:Theme,zoom:Double,url:URL,width:Int=1080,height:Int=2340,seconds:Int=18,fps:Int=30,mode:MotionMode = .smooth) throws {
    let writer=try AVAssetWriter(outputURL:url,fileType:.mov)
    let settings:[String:Any]=[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:width,AVVideoHeightKey:height,AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:8_000_000,AVVideoProfileLevelKey:AVVideoProfileLevelH264HighAutoLevel]]
    let input=AVAssetWriterInput(mediaType:.video,outputSettings:settings)
    input.expectsMediaDataInRealTime=false
    let adaptor=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:[
        kCVPixelBufferPixelFormatTypeKey as String:Int(kCVPixelFormatType_32BGRA),
        kCVPixelBufferWidthKey as String:width,kCVPixelBufferHeightKey as String:height,
        kCVPixelBufferCGImageCompatibilityKey as String:true,kCVPixelBufferCGBitmapContextCompatibilityKey as String:true])
    guard writer.canAdd(input) else{throw StudioError.export("AVFoundation не поддерживает заданный формат")}
    writer.add(input)
    guard writer.startWriting() else{throw writer.error ?? StudioError.export("Не удалось начать MOV")}
    writer.startSession(atSourceTime:.zero)
    let start=Date()
    guard let pool=adaptor.pixelBufferPool else{throw StudioError.export("Нет видеобуфера")}
    do {
        for frame in 0..<(seconds*fps) {
            while !input.isReadyForMoreMediaData {
                if writer.status == .failed || Date().timeIntervalSince(start)>150 {throw writer.error ?? StudioError.export("Таймаут видеокодера")}
                Thread.sleep(forTimeInterval:0.005)
            }
            try autoreleasepool {
                var out:CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault,pool,&out)==kCVReturnSuccess, let b=out else{throw StudioError.context}
                // One full gentle motion cycle; ordinary silent video.
                let im=try renderer.image(scene:scene,theme:theme,width:width,height:height,zoom:zoom,phase:Double(frame)/Double(seconds*fps),mode:mode,sceneLimit:max(2,seconds/6))
                CVPixelBufferLockBaseAddress(b,[])
                defer{CVPixelBufferUnlockBaseAddress(b,[])}
                guard let g=CGContext(data:CVPixelBufferGetBaseAddress(b),width:width,height:height,bitsPerComponent:8,bytesPerRow:CVPixelBufferGetBytesPerRow(b),space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue|CGBitmapInfo.byteOrder32Little.rawValue) else{throw StudioError.context}
                g.setBlendMode(.copy);g.interpolationQuality = .none;g.draw(im,in:CGRect(x:0,y:0,width:width,height:height))
                guard adaptor.append(b,withPresentationTime:CMTime(value:Int64(frame),timescale:Int32(fps))) else{throw writer.error ?? StudioError.export("Не удалось записать видеокадр")}
            }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime:CMTime(value:Int64(seconds*fps),timescale:Int32(fps)))
        let done=DispatchSemaphore(value:0);writer.finishWriting{done.signal()}
        if done.wait(timeout:.now()+90) != .success {throw StudioError.export("Таймаут завершения фильма")}
        guard writer.status == .completed else{throw writer.error ?? StudioError.export("Запись фильма не завершена")}
    } catch {writer.cancelWriting();throw error}
}

let renderer=SceneRenderer()
private func exportDir()->URL{
    // App bundle is stored inside the local source project.
    Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Exports",isDirectory:true)
}
private func newExportFolder(base:URL)throws->URL{
    let id=ISO8601DateFormatter().string(from:Date()).replacingOccurrences(of:":",with:"-")
    let u=base.appendingPathComponent(id+"-"+String(UUID().uuidString.prefix(6)),isDirectory:true)
    try FileManager.default.createDirectory(at:u,withIntermediateDirectories:true)
    return u
}

struct RetroPanel<Content:View>:View {
    let title:String
    var theme:Theme = .gray
    @ViewBuilder var content:Content
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:7){
                Rectangle().stroke(theme.uiInk,lineWidth:1).frame(width:10,height:10)
                Text(title).font(.system(size:10,weight:.bold,design:.monospaced))
                VStack(spacing:2){ForEach(0..<4){_ in Rectangle().fill(theme.uiInk.opacity(0.65)).frame(height:1)}}
            }.padding(6).overlay(alignment:.bottom){Rectangle().fill(theme.uiInk).frame(height:1)}
            content.padding(8)
        }.foregroundStyle(theme.uiInk)
         .background { Rectangle().fill(theme.uiPaper).shadow(color:.black.opacity(0.4),radius:0,x:3,y:3) }
         .overlay(Rectangle().stroke(theme.uiInk,lineWidth:2))
    }
}
struct PixelClock:View {
    let value:String
    let tint:Color
    static let glyphs:[Character:[String]]=[
        "0":["111","101","101","101","111"], "1":["010","110","010","010","111"],
        "2":["111","001","111","100","111"], "3":["111","001","111","001","111"],
        "4":["101","101","111","001","001"], "5":["111","100","111","001","111"],
        "6":["111","100","111","101","111"], "7":["111","001","010","010","010"],
        "8":["111","101","111","101","111"], "9":["111","101","111","001","111"],
        ":":["0","1","0","1","0"]
    ]
    var body:some View{
        Canvas{g,size in
            let units=value.reduce(0){$0+($1==":" ? 2:4)}-1
            let pixel=max(1,floor(min(size.width/CGFloat(units),size.height/5)))
            var x=floor((size.width-CGFloat(units)*pixel)/2)
            let y=floor((size.height-5*pixel)/2)
            for digit in value{
                if let bitmap=Self.glyphs[digit]{
                    for (r,line) in bitmap.enumerated(){for (c,bit) in line.enumerated() where bit=="1"{
                        let rect=CGRect(x:x+CGFloat(c)*pixel,y:y+CGFloat(r)*pixel,width:pixel,height:pixel)
                        g.fill(Path(rect),with:.color(tint))
                    }}
                    x+=CGFloat(digit==":" ? 2:4)*pixel
                }
            }
        }.frame(height:42).accessibilityLabel("Текущее время "+value)
    }
}
struct MonthGrid:View{
    let date:Date
    let theme:Theme
    private var cal:Calendar { var c=Calendar(identifier:.gregorian);c.firstWeekday=2;return c }
    var body:some View{
        let comps=cal.dateComponents([.year,.month],from:date),first=cal.date(from:comps) ?? date,offset=(cal.component(.weekday,from:first)+5)%7,days=cal.range(of:.day,in:.month,for:first)?.count ?? 30
        let header=["ПН","ВТ","СР","ЧТ","ПТ","СБ","ВС"]
        VStack(spacing:3){
            Text(date.formatted(.dateTime.month(.wide).year().locale(Locale(identifier:"ru_RU"))).uppercased()).font(.system(size:12,weight:.semibold,design:.monospaced))
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:2),count:7),spacing:2){
                ForEach(0..<7,id:\.self){i in Text(header[i]).font(.system(size:9,weight:.bold,design:.monospaced))}
                ForEach(0..<(offset+days),id:\.self){i in let d=i-offset+1;if d>0 {let selected=d==cal.component(.day,from:date);Text(String(d)).frame(maxWidth:.infinity).padding(.vertical,2).font(.system(size:11,weight:selected ? .bold:.regular,design:.monospaced)).foregroundStyle(selected ? theme.uiPaper:theme.uiInk).background(selected ? theme.uiInk:.clear)}else {Color.clear.frame(height:13)}}
            }
        }
    }
}

// Explicit AppKit visibility avoids relying on SwiftUI ScenePhase for background windows.
// All observed state belongs only to the actual Studio window; no other windows inspected.
struct StudioVisibilityReader:NSViewRepresentable {
    @Binding var usable:Bool
    func makeNSView(context:Context)->VisibilityView {
        let view=VisibilityView()
        view.callback={value in DispatchQueue.main.async{if usable != value{usable=value}}}
        return view
    }
    func updateNSView(_ view:VisibilityView,context:Context){
        view.callback={value in DispatchQueue.main.async{if usable != value{usable=value}}}
        view.report()
    }
    final class VisibilityView:NSView {
        var callback:((Bool)->Void)?
        var tokens:[NSObjectProtocol]=[]
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            let nc=NotificationCenter.default
            tokens.forEach{nc.removeObserver($0)};tokens=[]
            if let w=window {
                let names:[Notification.Name]=[NSWindow.didChangeOcclusionStateNotification,NSWindow.didMiniaturizeNotification,NSWindow.didDeminiaturizeNotification,NSWindow.didBecomeKeyNotification,NSWindow.didResignKeyNotification,NSWindow.willCloseNotification]
                for n in names{tokens.append(nc.addObserver(forName:n,object:w,queue:.main){[weak self]_ in self?.report()})}
            }
            for n in [NSApplication.didBecomeActiveNotification,NSApplication.didResignActiveNotification,NSApplication.didHideNotification,NSApplication.didUnhideNotification] {
                tokens.append(nc.addObserver(forName:n,object:NSApp,queue:.main){[weak self]_ in self?.report()})
            }
            report()
        }
        func report(){
            let w=window
            callback?(NSApp.isActive && (w?.isVisible ?? false) && !(w?.isMiniaturized ?? true) && (w?.occlusionState.contains(.visible) ?? false) && !isHiddenOrHasHiddenAncestor)
        }
        deinit{tokens.forEach{NotificationCenter.default.removeObserver($0)}}
    }
}
struct PreviewPattern:View,Equatable{
    let theme:Theme
    let baseWidth:Int
    static func ==(a:Self,b:Self)->Bool{a.theme==b.theme && a.baseWidth==b.baseWidth}
    var body:some View {
        Canvas{context,size in
            let cell=max(1,size.width/CGFloat(baseWidth)*CGFloat(max(2,Int(round(Double(baseWidth)/430))*2)))
            let step=cell*4
            var dots=Path()
            let rows=Int(ceil(size.height/step))+1,cols=Int(ceil(size.width/step))+1
            if rows>0 && cols>0 {
                for row in -1...rows{
                    let offset=CGFloat(abs(row)%2)*step/2
                    for col in -1...cols{dots.addRect(CGRect(x:CGFloat(col)*step+offset,y:CGFloat(row)*step,width:cell,height:cell))}
                }
            }
            context.fill(dots,with:.color(Color(white:Double(theme.dot))))
        }.accessibilityHidden(true)
    }
}
struct StudioPreview:View {
    let scene:Scene,theme:Theme,format:Format,zoom:Double,phase:Double,mode:MotionMode
    let width:CGFloat,height:CGFloat
    var body:some View{
        let plan=renderer.framePlan(scene:scene,theme:theme,phase:phase,mode:mode)
        ZStack{
            layer(plan.first,plan.phase)
            if let second=plan.second{layer(second,plan.phase).opacity(plan.alpha)}
        }.frame(width:width,height:height).clipped()
    }
    @ViewBuilder func layer(_ scene:Scene,_ phase:Double)->some View {
        ZStack{
            Color(white:Double(theme.background))
            if scene.stencil{PreviewPattern(theme:theme,baseWidth:format.preview.0).equatable()}
            if let source=renderer.source(scene:scene,theme:theme){
                let t=renderer.transform(source:source,width:width,height:height,zoom:zoom,phase:phase,mode:mode)
                Image(decorative:source,scale:1).resizable().interpolation(.medium)
                    .frame(width:t.width,height:t.height)
                    .offset(x:t.dx,y:-t.dy).rotationEffect(.radians(-t.angle))
            }else{Text("Системный PNG недоступен").padding()}
        }.frame(width:width,height:height).clipped()
    }
}
struct StudioView: View{
    @Environment(\.scenePhase) var appPhase
    @Environment(\.openWindow) var openWindow
    @State private var windowUsable=false
    var moving:Bool { motion && windowUsable && !busy }
    @State private var motionStart=Date()
    @State private var frozenPhase:Double=0
    var loopSeconds:Double { transition.cyclesScenes ? 90 : 24 }
    func phase(at date:Date)->Double { moving ? (frozenPhase+date.timeIntervalSince(motionStart)/loopSeconds).truncatingRemainder(dividingBy:1) : frozenPhase }
    @State var scene:Scene = .retro
    @State var theme:Theme = .gray
    @State var format:Format = .phone
    @State var zoom:Double=1.08
    @State var transition:MotionMode = .smooth
    @State var duration:Int=18
    @State var motion=true
    @State var clocks=true
    @State var dates=true
    @State var calendar=true
    @State var dayProgress=true
    @State var message="Готово. Выберите сцену, формат и палитру."
    @State var busy=false
    @State var lastExport:URL?
    var body:some View {
        VStack(spacing:0){
            HStack{
                VStack(alignment:.leading,spacing:4){
                    Text("MACINTOSH STUDIO  /  NATIVE").font(.system(size:12,weight:.bold,design:.monospaced)).tracking(1)
                    Text("Рабочий стол\nкак в 1984-м").font(.system(size:29,weight:.bold,design:.monospaced))
                    Text("Настоящие PNG из установленной macOS · локальный конвертер").font(.system(size:12,design:.monospaced)).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Открыть часы"){openWindow(id:"clock")}.buttonStyle(.borderedProminent)
                Text("● OFFLINE").font(.system(size:12,weight:.semibold,design:.monospaced))
            }.padding(18).background(Color(nsColor:.windowBackgroundColor))
            Divider()
            HStack(spacing:0){
                ScrollView {
                    VStack(alignment:.leading,spacing:16){
                        GroupBox("01 / Сцена"){
                            Picker("Рисунок",selection:$scene){ForEach(Scene.allCases){s in Text(s.rawValue).tag(s)}}
                            Text("Оригинальная иллюстрация: "+scene.filename).font(.system(size:10,design:.monospaced)).foregroundStyle(.secondary)
                        }
                        GroupBox("02 / Оформление"){
                            Picker("Экран",selection:$format){ForEach(Format.allCases){f in Text(f.rawValue).tag(f)}}.pickerStyle(.segmented)
                            Picker("Цвет",selection:$theme){ForEach(Theme.allCases){t in Text(t.rawValue).tag(t)}}
                            HStack{Text("Масштаб");Slider(value:$zoom,in:1.0...1.8);Text(String(format:"%.2f",zoom)).monospacedDigit().frame(width:35)}
                            Toggle("Динамический обзор",isOn:$motion)
                            Picker("Переходы",selection:$transition){ForEach(MotionMode.allCases){m in Text(m.rawValue).tag(m)}}
                        }
                        GroupBox("03 / Живые виджеты"){
                            Toggle("Часы",isOn:$clocks);Toggle("Дата",isOn:$dates);Toggle("Календарь месяца",isOn:$calendar);Toggle("Прогресс дня",isOn:$dayProgress)
                            Text("Живые пиксельные часы и виджеты внутри утилиты. Не системные, не входят в PNG и MOV.").font(.caption).foregroundStyle(.secondary)
                        }
                        GroupBox("04 / Экспорт"){
                            Button("Три PNG · Light / Gray / Graphite"){export(kind:.png)}.buttonStyle(.borderedProminent).disabled(busy)
                            Picker("Длина MOV",selection:$duration){Text("10 с").tag(10);Text("15 с").tag(15);Text("18 с").tag(18);Text("20 с").tag(20)}.pickerStyle(.segmented)
                            Button("MOV · переходы для iPhone"){export(kind:.movie)}.buttonStyle(.bordered).disabled(busy)
                            Button("Копия оригинального PNG"){export(kind:.retro)}.buttonStyle(.bordered).disabled(busy)
                            Button("Открыть папку экспорта"){let u=lastExport ?? exportDir();NSWorkspace.shared.activateFileViewerSelecting([u])}.disabled(lastExport == nil)
                            Text("PNG: \(format.dimensions.0)×\(format.dimensions.1). MOV: 1080×2340, 30 кадр/с, без звука.").font(.caption).foregroundStyle(.secondary)
                        }
                        if !renderer.missing.isEmpty{Text("Недоступные PNG: "+renderer.missing.joined(separator:", ")).font(.caption).foregroundStyle(.red)}
                    }.padding(16)
                }.frame(width:310)
                Divider()
                GeometryReader{geo in
                    let h=min(geo.size.height-30,(geo.size.width-30)/format.ratio)
                    let w=h*format.ratio
                    ZStack(alignment:.topLeading){
                        Color(white:0.58)
                        // Visible preview composes cached CGImage textures via native transforms.
                        // When inactive, no animation timeline and no per-frame CoreGraphics bitmap.
                        if moving {
                            TimelineView(.animation(minimumInterval:1.0/30)){ tick in
                                StudioPreview(scene:scene,theme:theme,format:format,zoom:zoom,phase:phase(at:tick.date),mode:transition,width:w,height:h)
                            }
                        }else{
                            StudioPreview(scene:scene,theme:theme,format:format,zoom:zoom,phase:frozenPhase,mode:transition,width:w,height:h)
                        }
                        if clocks || dates || calendar || dayProgress {
                            TimelineView(.periodic(from:Date(),by:1)){ tick in
                                if format == .phone {
                                    ScrollView(showsIndicators:false){VStack(spacing:9){widgetContents(now:tick.date)}}.frame(maxWidth:min(w-24,315)).padding(12)
                                }else{
                                    HStack(alignment:.top,spacing:12){VStack(spacing:10){if clocks{clockWidget(now:tick.date)};if dates{dateWidget(now:tick.date)}}.frame(width:min(235,w*0.36))
                                        VStack(spacing:10){if calendar{calendarWidget(now:tick.date)};if dayProgress{progressWidget(now:tick.date)}}.frame(width:min(260,w*0.38))
                                    }.padding(12)
                                }
                            }
                        }
                    }.frame(width:w,height:h).clipped().overlay(Rectangle().stroke(.black,lineWidth:2)).padding(10).background(Color(white:0.15)).frame(maxWidth:.infinity,maxHeight:.infinity)
                }.background(Color(white:0.74))
            }
            Divider()
            HStack{if busy{ProgressView().controlSize(.small)};Text(message).font(.system(size:12,design:.monospaced)).lineLimit(2);Spacer()}.padding(10)
            Text("iPhone: обычный MOV не является Live Photo. Постоянное видео на экране «Домой» штатно не поддерживается. Утилита не меняет обои и настройки устройств автоматически.").font(.system(size:11)).foregroundStyle(.secondary).padding(.horizontal,12).padding(.bottom,12)
        }.frame(minWidth:890,minHeight:685)
        .background(StudioVisibilityReader(usable:$windowUsable).frame(width:0,height:0).accessibilityHidden(true))
        .onChange(of:moving){ _,active in
            let now=Date()
            if !active { frozenPhase=(frozenPhase+now.timeIntervalSince(motionStart)/loopSeconds).truncatingRemainder(dividingBy:1) }
            motionStart=now
        }
        .onChange(of:scene){ frozenPhase=0;motionStart=Date()}
        .onChange(of:transition){ frozenPhase=0;motionStart=Date()}
    }
    @ViewBuilder func widgetContents(now:Date)->some View {
        if clocks{clockWidget(now:now)}
        if dates{dateWidget(now:now)}
        if calendar{calendarWidget(now:now)}
        if dayProgress{progressWidget(now:now)}
    }
    func clockWidget(now:Date)->some View{
        let c=Calendar.current.dateComponents([.hour,.minute,.second],from:now)
        let time=String(format:"%02d:%02d:%02d",c.hour ?? 0,c.minute ?? 0,c.second ?? 0)
        return RetroPanel(title:"ЧАСЫ / TIME",theme:theme){PixelClock(value:time,tint:theme.uiInk).frame(maxWidth:.infinity)}
    }
    func dateWidget(now:Date)->some View{RetroPanel(title:"ДАТА / DATE",theme:theme){Text(now.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(Locale(identifier:"ru_RU")))).font(.system(size:16,weight:.semibold,design:.monospaced)).frame(maxWidth:.infinity)}}
    func calendarWidget(now:Date)->some View{RetroPanel(title:"КАЛЕНДАРЬ / MONTH",theme:theme){MonthGrid(date:now,theme:theme)}}
    func progressWidget(now:Date)->some View{
        let start=Calendar.current.startOfDay(for:now),end=Calendar.current.date(byAdding:.day,value:1,to:start) ?? now
        let fraction=max(0,min(1,now.timeIntervalSince(start)/max(1,end.timeIntervalSince(start))))
        return RetroPanel(title:"СЕГОДНЯ / DAY",theme:theme){VStack(spacing:5){GeometryReader{g in HStack(spacing:0){Rectangle().fill(theme.uiInk).frame(width:g.size.width*fraction);Spacer(minLength:0)}}.frame(height:12).overlay(Rectangle().stroke(theme.uiInk));Text("\(Int(fraction*100))% суток прошло").font(.system(size:11,design:.monospaced))}.frame(maxWidth:.infinity)}
    }
    enum ExportKind{case png,movie,retro}
    func export(kind:ExportKind){
        let s=scene, t=theme, f=format, z=zoom, m=transition, secs=duration
        busy=true;message="Экспорт…"
        DispatchQueue.global(qos:.userInitiated).async{
            do {
                let folder=try newExportFolder(base:exportDir())
                switch kind {
                case .png:
                    for tone in Theme.allCases{
                        let im=try renderer.image(scene:s,theme:tone,width:f.dimensions.0,height:f.dimensions.1,zoom:z,phase:0.25)
                        try writePNG(im,to:folder.appendingPathComponent("Macintosh-"+f.rawValue+"-"+tone.rawValue+".png"))
                    }
                case .movie:
                    try writeMovie(renderer,scene:s,theme:t,zoom:z,url:folder.appendingPathComponent("Macintosh-iPhone-"+t.rawValue+".mov"),seconds:secs,mode:m)
                case .retro: try FileManager.default.copyItem(at:Scene.retro.resource,to:folder.appendingPathComponent(Scene.retro.filename))
                }
                DispatchQueue.main.async{lastExport=folder;busy=false;message="Сохранено в Exports / "+folder.lastPathComponent}
            }catch{DispatchQueue.main.async{busy=false;message=error.localizedDescription}}
        }
    }
}
struct ClockWindowView:View {
    @State private var theme:Theme = .gray
    var body:some View {
        VStack(spacing:12){
            TimelineView(.periodic(from:Date(),by:1)){tick in
                let c=Calendar.current.dateComponents([.hour,.minute,.second],from:tick.date)
                let time=String(format:"%02d:%02d:%02d",c.hour ?? 0,c.minute ?? 0,c.second ?? 0)
                RetroPanel(title:"ЧАСЫ / TIME",theme:theme){
                    VStack(spacing:12){
                        PixelClock(value:time,tint:theme.uiInk)
                        Text(tick.date.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier:"ru_RU")))).font(.system(size:12,weight:.semibold,design:.monospaced)).frame(maxWidth:.infinity)
                    }
                }
            }
            Picker("Цвет",selection:$theme){ForEach(Theme.allCases){t in Text(t.rawValue).tag(t)}}.pickerStyle(.segmented)
        }.padding(16).frame(width:320,height:180)
    }
}
struct StudioApp: App {var body:some SwiftUI.Scene{
    WindowGroup("Macintosh Studio Native"){StudioView()}.defaultSize(width:1120,height:770)
    Window("Часы",id:"clock"){ClockWindowView()}.windowResizability(.contentSize).defaultSize(width:320,height:180)
}}

func verifyMovie(_ url:URL,seconds:Double=10)throws{
    let a=AVURLAsset(url:url)
    let tracks=a.tracks(withMediaType:.video)
    guard let t=tracks.first else{throw StudioError.export("В MOV нет видеодорожки")}
    let size=t.naturalSize, duration=CMTimeGetSeconds(a.duration)
    guard abs(duration-seconds)<0.15,Int(size.width)==1080,Int(size.height)==2340 else{throw StudioError.export("Неверная длительность или размер видео")}
    let gen=AVAssetImageGenerator(asset:a);let first=try gen.copyCGImage(at:.zero,actualTime:nil)
    guard first.width==1080,first.height==2340 else{throw StudioError.export("Кадр не декодируется")}
    gen.requestedTimeToleranceBefore = .zero;gen.requestedTimeToleranceAfter = .zero
    let mid=try gen.copyCGImage(at:CMTime(seconds:seconds/2,preferredTimescale:24),actualTime:nil)
    guard (first.dataProvider?.data as Data?) != (mid.dataProvider?.data as Data?) else{throw StudioError.export("Видеокадры не меняются")}
    let reader=try AVAssetReader(asset:a)
    let output=AVAssetReaderTrackOutput(track:t,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:Int(kCVPixelFormatType_32BGRA)])
    output.alwaysCopiesSampleData=false
    guard reader.canAdd(output) else{throw StudioError.export("Не удалось начать проверку кадров")}
    reader.add(output);guard reader.startReading() else{throw StudioError.export("Ошибка декодирования последовательности")}
    var firstSample:[UInt8]=[],previous:[UInt8]=[],diffs:[Double]=[]
    var frames=0
    func difference(_ x:[UInt8],_ y:[UInt8])->Double {
        zip(x,y).reduce(0.0){$0+Double(abs(Int($1.0)-Int($1.1)))}/Double(max(1,x.count)*255)
    }
    while let sample=output.copyNextSampleBuffer(){
        guard let buf=CMSampleBufferGetImageBuffer(sample) else{throw StudioError.context}
        CVPixelBufferLockBaseAddress(buf,.readOnly)
        guard let ptr=CVPixelBufferGetBaseAddress(buf)?.assumingMemoryBound(to:UInt8.self) else{CVPixelBufferUnlockBaseAddress(buf,.readOnly);throw StudioError.context}
        var grid:[UInt8]=[]
        let stride=CVPixelBufferGetBytesPerRow(buf)
        for y in 0..<72 {for x in 0..<36{
            // Block averages avoid aliasing on the high-frequency one-bit dither.
            var sum=0
            let row=y*2340/72,col=x*1080/36
            for yy in 0..<12 {for xx in 0..<12 {
                sum+=Int(ptr[(row+yy)*stride+(col+xx)*4+1])
            }}
            grid.append(UInt8(sum/144))
        }}
        CVPixelBufferUnlockBaseAddress(buf,.readOnly)
        if frames==0{firstSample=grid}else{diffs.append(difference(previous,grid))}
        previous=grid;frames+=1
    }
    guard reader.status == .completed,frames==Int(seconds*30),!diffs.isEmpty else{throw StudioError.export("Неполная последовательность декодированных кадров: "+String(frames))}
    let seam=difference(previous,firstSample),maxStep=diffs.max() ?? 1
    let median=diffs.sorted()[diffs.count/2]
    guard seam<0.08 && seam<=max(0.008,maxStep*1.6),maxStep<0.16 else{throw StudioError.export("Резкий переход в последовательности: "+String(seam)+" / "+String(maxStep))}
    print(String(format:"MOV OK %d×%d %.1f seconds; %d decoded frames at 30 fps; median adjacent difference %.5f, max %.5f, loop seam %.5f",Int(size.width),Int(size.height),duration,frames,median,maxStep,seam))

}
func selfTest(_ dir:URL)throws{
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    guard renderer.missing.isEmpty else{throw StudioError.export("Missing PNGs: "+renderer.missing.joined(separator:", "))}
    for s in Scene.allCases { for t in Theme.allCases{
        _=try renderer.image(scene:s,theme:t,width:430,height:932,zoom:1.28,phase:0.25)
    }}
    let a=try renderer.image(scene:.icons,theme:.gray,width:430,height:932,zoom:1.28,phase:0.10)
    let b=try renderer.image(scene:.icons,theme:.gray,width:430,height:932,zoom:1.28,phase:0.60)
    guard (a.dataProvider?.data as Data?) != (b.dataProvider?.data as Data?) else{throw StudioError.export("Динамика кадров не меняется")}
    for m in MotionMode.allCases {
        let p0=renderer.framePlan(scene:.retro,theme:.gray,phase:0,mode:m)
        let p1=renderer.framePlan(scene:.retro,theme:.gray,phase:1,mode:m)
        guard p0.first==p1.first,p0.second==p1.second,p0.phase==p1.phase,p0.alpha==p1.alpha else{throw StudioError.export("Preview plan loop mismatch")}
        let a=try renderer.image(scene:.icons,theme:.gray,width:430,height:932,zoom:1.28,phase:0.10,mode:m)
        let b=try renderer.image(scene:.icons,theme:.gray,width:430,height:932,zoom:1.28,phase:0.60,mode:m)
        guard (a.dataProvider?.data as Data?) != (b.dataProvider?.data as Data?) else{throw StudioError.export("Переход не изменяет кадр: "+m.rawValue)}
        let start=try renderer.image(scene:.retro,theme:.gray,width:430,height:932,zoom:1.08,phase:0,mode:m)
        let end=try renderer.image(scene:.retro,theme:.gray,width:430,height:932,zoom:1.08,phase:1,mode:m)
        guard (start.dataProvider?.data as Data?) == (end.dataProvider?.data as Data?) else{throw StudioError.export("Нет замкнутой петли: "+m.rawValue)}
        print("Motion and exact loop endpoint OK: "+m.rawValue)
    }
    for f in Format.allCases { for t in Theme.allCases{
        let file=dir.appendingPathComponent("Macintosh-"+f.rawValue+"-"+t.rawValue+".png")
        let img=try renderer.image(scene:.icons,theme:t,width:f.dimensions.0,height:f.dimensions.1,zoom:1.28,phase:0.25)
        try writePNG(img,to:file)
        guard let source=CGImageSourceCreateWithURL(file as CFURL,nil),let decoded=CGImageSourceCreateImageAtIndex(source,0,nil),decoded.width==f.dimensions.0,decoded.height==f.dimensions.1 else{throw StudioError.export("PNG не читается")}
        print("PNG OK \(file.lastPathComponent) \(decoded.width)×\(decoded.height)")
    }}
    let movie=dir.appendingPathComponent("Macintosh-iPhone-Gray.mov")
    try writeMovie(renderer,scene:.icons,theme:.gray,zoom:1.28,url:movie,seconds:10)
    try verifyMovie(movie)
    print("PASS — шесть оригинальных сцен, 18 комбинаций палитры, шесть режимов переходов, шесть PNG, декодированный MOV")
}
if let idx=CommandLine.arguments.firstIndex(of:"--self-test") {
    do{
        guard CommandLine.arguments.count>idx+1 else{throw StudioError.export("Укажите отдельную папку тестового экспорта")}
        try selfTest(URL(fileURLWithPath:CommandLine.arguments[idx+1],isDirectory:true))
        exit(0)
    }catch{fputs("SELFTEST FAIL: \(error.localizedDescription)\n",stderr);exit(1)}
}else if let idx=CommandLine.arguments.firstIndex(of:"--demo-clip"){
    do {guard CommandLine.arguments.count>idx+1 else{throw StudioError.export("Укажите отдельную папку экспорта")};let folder=URL(fileURLWithPath:CommandLine.arguments[idx+1],isDirectory:true);try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true);let url=folder.appendingPathComponent("Macintosh-iPhone-Smooth-18s.mov");try writeMovie(renderer,scene:.retro,theme:.gray,zoom:1.08,url:url,seconds:18,mode:.smooth);try verifyMovie(url,seconds:18);exit(0)}catch{fputs("DEMO FAIL: \(error.localizedDescription)\n",stderr);exit(1)}
}else{StudioApp.main()}
