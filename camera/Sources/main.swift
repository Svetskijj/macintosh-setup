import AppKit
import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
struct CameraChoice:Identifiable,Equatable {let id:String;let title:String}
enum CaptureState:Equatable {case idle,requesting,starting,running,failed}
struct CameraPolicy {
    static func canCapture(_ state:CaptureState,_ active:Bool,_ busy:Bool)->Bool {state == .running && active && !busy}
    static func filename(date:Date)->String {
        let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.dateFormat="yyyy-MM-dd_HH-mm-ss"
        return "Macintosh-"+f.string(from:date)+".jpg"
    }
}
final class CameraModel:NSObject,ObservableObject,AVCapturePhotoCaptureDelegate,AVCaptureFileOutputRecordingDelegate {
    @Published private(set) var state:CaptureState = .idle
    @Published private(set) var choices:[CameraChoice]=[]
    @Published var selection=""
    @Published private(set) var busy=false
    @Published var videoMode=false
    @Published var wantsAudio=false
    @Published private(set) var recording=false
    private let movie=AVCaptureMovieFileOutput()
    private var videoURL:URL?
    private var videoGeneration:Int?
    private var saveVideoOnStop=false

    @Published var notice="Камера выключена"
    private(set) var session=AVCaptureSession()
    private let output=AVCapturePhotoOutput()
    private let queue=DispatchQueue(label:"local.macintosh.camera.capture")
    private var generation=0
    private let gate=NSLock()
    private var permittedGeneration:Int?
    private var photoID:Int64?
    private func allowed(_ token:Int)->Bool{gate.lock();defer{gate.unlock()};return permittedGeneration==token}
    private func allow(_ token:Int?){gate.lock();permittedGeneration=token;gate.unlock()}
    private var desired=false
    private var pendingData:Data?
    private var pendingPanel:NSSavePanel?
    private var interruptionObserver:NSObjectProtocol?
    override init(){super.init()
        interruptionObserver=NotificationCenter.default.addObserver(forName:AVCaptureSession.runtimeErrorNotification,object:session,queue:.main){[weak self] _ in self?.stop();self?.notice="Сеанс камеры прерван."}
    }
    deinit{if let interruptionObserver{NotificationCenter.default.removeObserver(interruptionObserver)}}
    func requestStart(){
        guard state != .running,state != .requesting,state != .starting,NSApp.isActive else{return}
        desired=true;generation+=1;let token=generation;allow(token)
        switch AVCaptureDevice.authorizationStatus(for:.video){
        case .authorized:authorizeAudio(token)
        case .notDetermined:
            state = .requesting;notice="Ожидается разрешение macOS"
            AVCaptureDevice.requestAccess(for:.video){[weak self] granted in
                DispatchQueue.main.async{
                    guard let self,self.desired,self.generation==token else{return}
                    guard granted,NSApp.isActive else{self.stop();self.notice=granted ? "Нажмите включить снова":"Доступ не предоставлен";return}
                    self.authorizeAudio(token)
                }
            }
        default:desired=false;state = .failed;notice="Доступ запрещён. Проверьте Конфиденциальность → Камера."
        }
    }
    private func authorizeAudio(_ token:Int){
        guard desired,generation==token,NSApp.isActive else{return}
        guard videoMode,wantsAudio else{configure(token);return}
        switch AVCaptureDevice.authorizationStatus(for:.audio){
        case .authorized:configure(token)
        case .notDetermined:
            state = .requesting;notice="Ожидается разрешение микрофона"
            AVCaptureDevice.requestAccess(for:.audio){[weak self] granted in
                DispatchQueue.main.async{
                    guard let self,self.desired,self.generation==token else{return}
                    guard granted,NSApp.isActive else{self.stop();self.notice=granted ? "Нажмите включить снова":"Микрофон не разрешён. Можно отключить звук.";return}
                    self.configure(token)
                }
            }
        default:stop();notice="Микрофон запрещён. Можно отключить звук."
        }
    }
    private func configure(_ token:Int){
        guard desired,generation==token,NSApp.isActive else{return}
        let devices=AVCaptureDevice.DiscoverySession(deviceTypes:[.builtInWideAngleCamera,.externalUnknown],mediaType:.video,position:.unspecified).devices
        choices=devices.map{CameraChoice(id:$0.uniqueID,title:$0.localizedName)}
        guard let device=devices.first(where:{$0.uniqueID==selection}) ?? devices.first else{desired=false;state = .failed;notice="Камера недоступна";return}
        selection=device.uniqueID;state = .starting;notice="Подключение…"
        let video=videoMode, audio=videoMode && wantsAudio
        queue.async{[weak self] in
            guard let self,self.allowed(token) else{return}
            var success=false
            do{
                let input=try AVCaptureDeviceInput(device:device)
                self.session.beginConfiguration()
                self.session.inputs.forEach{self.session.removeInput($0)}
                self.session.outputs.forEach{self.session.removeOutput($0)}
                let preset:AVCaptureSession.Preset=video ? .high:.photo
                if self.session.canSetSessionPreset(preset){self.session.sessionPreset=preset}
                let target:AVCaptureOutput=video ? self.movie:self.output
                if self.session.canAddInput(input) && self.session.canAddOutput(target){
                    self.session.addInput(input);self.session.addOutput(target);success=true
                    if audio{
                        if let microphone=AVCaptureDevice.default(for:.audio),let micInput=try? AVCaptureDeviceInput(device:microphone),self.session.canAddInput(micInput){self.session.addInput(micInput)}
                        else{success=false}
                    }
                }
                self.session.commitConfiguration()
                if success && self.allowed(token){self.session.startRunning();success=self.session.isRunning}else{success=false}
            }catch{}
            DispatchQueue.main.async{
                guard self.generation==token,self.desired,NSApp.isActive else{self.queue.async{self.session.stopRunning()};return}
                self.state=success ? .running:.failed;self.notice=success ? "Камера включена":"Не удалось включить камеру"
                if !success{self.desired=false}
            }
        }
    }
    func stop(){
        desired=false;generation+=1;allow(nil);photoID=nil;state = .idle;busy=false;pendingData=nil;notice="Камера выключена"
        saveVideoOnStop=false;recording=false
        // Save dialog is itself an explicit foreground user action. If app goes away, discard its unsaved photo.
        if let panel=pendingPanel {panel.cancel(nil);pendingPanel=nil}
        queue.async{[session,movie] in if movie.isRecording{movie.stopRecording()};if session.isRunning{session.stopRunning()}}
    }
    func selectCamera(_ id:String){selection=id;if state == .running{stop();notice="Камера выбрана. Нажмите включить."}}
    func toggleRecording(){
        guard videoMode,state == .running,NSApp.isActive else{return}
        if recording {
            saveVideoOnStop=true;notice="Завершение записи…"
            queue.async{[movie] in if movie.isRecording{movie.stopRecording()}}
            return
        }
        guard !busy, videoURL==nil else{return}
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("MacintoshCamera-"+UUID().uuidString+".mov")
        videoURL=url;videoGeneration=generation;saveVideoOnStop=false;busy=true;recording=true;notice="Подготовка записи…"
        let token=generation
        queue.async{[weak self] in
            guard let self else{return}
            guard self.allowed(token),self.session.isRunning else{DispatchQueue.main.async{if self.videoURL==url{self.videoURL=nil;self.recording=false;self.busy=false}};return}
            self.movie.maxRecordedDuration=CMTime(seconds:600,preferredTimescale:600)
            self.movie.maxRecordedFileSize=1_000_000_000
            self.movie.startRecording(to:url,recordingDelegate:self)
        }
    }
    func fileOutput(_ output:AVCaptureFileOutput,didStartRecordingTo fileURL:URL,from connections:[AVCaptureConnection]){
        DispatchQueue.main.async{[weak self] in
            guard let self else{return}
            if self.videoURL != fileURL || !self.desired || self.saveVideoOnStop || !NSApp.isActive {
                self.queue.async{if self.movie.isRecording{self.movie.stopRecording()}}
            }else{self.notice="● ЗАПИСЬ"}
        }
    }
    var hasPendingVideo:Bool{videoURL != nil}
    func fileOutput(_ output:AVCaptureFileOutput,didFinishRecordingTo outputFileURL:URL,from connections:[AVCaptureConnection],error:Error?){
        DispatchQueue.main.async{[weak self] in
            guard let self else{try? FileManager.default.removeItem(at:outputFileURL);return}
            guard self.videoURL==outputFileURL else{try? FileManager.default.removeItem(at:outputFileURL);return}
            self.recording=false
            let ready=self.saveVideoOnStop && self.videoGeneration==self.generation && self.desired && NSApp.isActive && error==nil
            guard ready else{
                try? FileManager.default.removeItem(at:outputFileURL);self.videoURL=nil;self.busy=false;self.notice="Запись не сохранена";return
            }
            // Stop hardware before file export. Keep only the generated temporary movie in this explicit save flow.
            self.desired=false;self.allow(nil);self.state = .idle
            self.queue.async{if self.session.isRunning{self.session.stopRunning()}}
            let picker=NSSavePanel();picker.allowedContentTypes=[.quickTimeMovie];picker.nameFieldStringValue=CameraPolicy.filename(date:Date()).replacingOccurrences(of:".jpg",with:".mov");picker.title="Сохранить видео"
            self.pendingPanel=picker
            picker.begin{[weak self] response in
                defer{try? FileManager.default.removeItem(at:outputFileURL);self?.videoURL=nil;self?.pendingPanel=nil;self?.busy=false}
                guard let self,response == .OK,let destination=picker.url else{return}
                do{let item=try FileManager.default.replaceItemAt(destination,withItemAt:outputFileURL,backupItemName:nil,options:[]);_ = item;self.notice="Видео сохранено"}
                catch{
                    if !FileManager.default.fileExists(atPath:destination.path){do{try FileManager.default.copyItem(at:outputFileURL,to:destination);self.notice="Видео сохранено"}catch{self.notice="Не удалось сохранить видео"}}else{self.notice="Не удалось сохранить видео"}
                }
            }
        }
    }
    func takePhoto(){
        guard CameraPolicy.canCapture(state,NSApp.isActive,busy) else{return}
        busy=true;notice="Снимок…"
        let settings=AVCapturePhotoSettings(format:[AVVideoCodecKey:AVVideoCodecType.jpeg]);photoID=settings.uniqueID;let token=generation
        queue.async{[weak self] in guard let self else{return};if self.allowed(token) && self.session.isRunning{self.output.capturePhoto(with:settings,delegate:self)}else{DispatchQueue.main.async{self.busy=false}}}
    }
    func photoOutput(_ output:AVCapturePhotoOutput,didFinishProcessingPhoto photo:AVCapturePhoto,error:Error?){
        let data=error==nil ? photo.fileDataRepresentation():nil
        DispatchQueue.main.async{[weak self] in
            guard let self,self.desired,self.state == .running,self.busy,self.photoID==photo.resolvedSettings.uniqueID,NSApp.isActive else{return}
            guard let data,!data.isEmpty,data.count<=100_000_000 else{self.busy=false;self.notice="Снимок недоступен";return}
            self.pendingData=data
            let picker=NSSavePanel();picker.allowedContentTypes=[.jpeg];picker.nameFieldStringValue=CameraPolicy.filename(date:Date());picker.title="Сохранить снимок"
            self.pendingPanel=picker
            picker.begin{[weak self] response in
                guard let self else{return}
                defer{self.pendingData=nil;self.pendingPanel=nil;self.busy=false;self.photoID=nil}
                guard response == .OK,let url=picker.url,let data=self.pendingData else{self.notice="Снимок не сохранён";return}
                do{try data.write(to:url,options:.atomic);self.notice="Снимок сохранён"}catch{self.notice="Не удалось сохранить снимок"}
            }
        }
    }
}
final class PreviewView:NSView {
    override init(frame:NSRect){super.init(frame:frame);wantsLayer=true;layer?.backgroundColor=NSColor.black.cgColor}
    required init?(coder:NSCoder){fatalError()}
    override func layout(){super.layout();layer?.sublayers?.forEach{$0.frame=bounds}}
}
struct CameraPreview:NSViewRepresentable {
    let session:AVCaptureSession
    func makeNSView(context:Context)->PreviewView{
        let view=PreviewView(frame:.zero);let preview=AVCaptureVideoPreviewLayer(session:session);preview.videoGravity = .resizeAspect;view.layer?.addSublayer(preview);return view
    }
    func updateNSView(_ nsView:PreviewView,context:Context){}
}
let ink=Color(red:0.11,green:0.12,blue:0.13), slate=Color(red:0.19,green:0.20,blue:0.21),paper=Color(red:0.89,green:0.90,blue:0.87)
struct CameraView:View {
    @ObservedObject var model:CameraModel
    var body:some View {
        VStack(spacing:12){
            HStack{Image(systemName:"camera.fill");Text("MACINTOSH CAMERA").font(.system(.headline,design:.monospaced));Spacer();Text(model.recording ? "● REC":(model.state == .running ? "● LIVE":"○ OFF")).font(.system(.caption,design:.monospaced))}
            ZStack{
                Rectangle().fill(Color.black)
                if model.state == .running{CameraPreview(session:model.session)}
                else{VStack(spacing:12){Image(systemName:"camera").font(.system(size:54));Text("ПРЕДПРОСМОТР ВЫКЛЮЧЕН").font(.system(.caption,design:.monospaced));Text("Камера не запускается автоматически").font(.caption)}.foregroundStyle(paper.opacity(0.7))}
            }.aspectRatio(4/3,contentMode:.fit).overlay(Rectangle().stroke(paper.opacity(0.4),lineWidth:1))
            if !model.choices.isEmpty{
                Picker("Камера",selection:Binding(get:{model.selection},set:{model.selectCamera($0)})){ForEach(model.choices){Text($0.title).tag($0.id)}}.disabled(model.state == .starting || model.busy)
            }
            HStack{
                Picker("Режим",selection:$model.videoMode){Text("Фото").tag(false);Text("Видео").tag(true)}.pickerStyle(.segmented).disabled(model.state != .idle && model.state != .failed || model.busy)
                if model.videoMode{Toggle("Микрофон",isOn:$model.wantsAudio).disabled(model.state != .idle && model.state != .failed || model.busy)}
            }
            HStack{
                Button(model.state == .running ? "Выключить":"Включить камеру"){if model.state == .running{model.stop()}else{model.requestStart()}}.disabled(model.state == .requesting || model.state == .starting)
                Spacer()
                if model.videoMode{
                    Button{model.toggleRecording()}label:{Label(model.recording ? "Стоп":"Запись",systemImage:model.recording ? "stop.fill":"record.circle")}.disabled(model.state != .running || (model.busy && !model.recording))
                }else{Button{model.takePhoto()}label:{Label("Снимок",systemImage:"camera.fill")}.disabled(model.state != .running || model.busy)}
            }.controlSize(.large)
            Text(model.notice).font(.system(.caption,design:.monospaced)).frame(maxWidth:.infinity,alignment:.leading)
            Text("Видео и микрофон — только по вашему выбору. До 10 мин / 1 ГБ. Нет фонового захвата. Сохранение через диалог.").font(.caption)
        }.padding(16).foregroundStyle(paper).background(ink).preferredColorScheme(.dark).frame(minWidth:380,minHeight:430)
    }
}
final class Delegate:NSObject,NSApplicationDelegate,NSWindowDelegate{
    let model=CameraModel()
    var window:NSWindow?
    func applicationDidFinishLaunching(_ note:Notification){
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:420,height:470),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        w.title="Macintosh Camera";w.delegate=self;w.contentView=NSHostingView(rootView:CameraView(model:model));w.center();w.orderFront(nil);window=w
        let menu=NSMenu();let item=NSMenuItem();menu.addItem(item);let sub=NSMenu();sub.addItem(withTitle:"Завершить Macintosh Camera",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q");item.submenu=sub;NSApp.mainMenu=menu
    }
    func applicationDidResignActive(_ note:Notification){model.stop()}
    func windowWillClose(_ note:Notification){model.stop()}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply{
        guard model.hasPendingVideo else{model.stop();return .terminateNow}
        model.stop()
        let deadline=Date().addingTimeInterval(5)
        func awaitStop(){
            if !model.hasPendingVideo || Date()>=deadline {sender.reply(toApplicationShouldTerminate:true)}
            else{DispatchQueue.main.asyncAfter(deadline:.now()+0.1,execute:awaitStop)}
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.1,execute:awaitStop)
        return .terminateLater
    }
    func applicationWillTerminate(_ note:Notification){model.stop()}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
}
if CommandLine.arguments.contains("--self-test"){
    guard !CameraPolicy.canCapture(.idle,true,false),CameraPolicy.canCapture(.running,true,false),!CameraPolicy.canCapture(.running,false,false),!CameraPolicy.canCapture(.running,true,true),CameraPolicy.filename(date:Date()).hasSuffix(".jpg") else{exit(1)}
    _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
    let model=CameraModel()
    guard model.state == .idle,model.choices.isEmpty,!model.session.isRunning else{exit(1)}
    model.videoMode=true;model.wantsAudio=true
    let host=NSHostingController(rootView:CameraView(model:model));host.sizingOptions=[]
    let panel=NSWindow(contentRect:NSRect(x:0,y:0,width:420,height:470),styleMask:[.borderless],backing:.buffered,defer:false);panel.isReleasedWhenClosed=false;panel.contentViewController=host;panel.setContentSize(NSSize(width:420,height:470));host.view.layoutSubtreeIfNeeded()
    guard let rep=host.view.bitmapImageRepForCachingDisplay(in:host.view.bounds),!panel.isVisible else{exit(1)}
    host.view.cacheDisplay(in:host.view.bounds,to:rep);panel.close()
    print("PASS: explicit capture policy and actual hidden inert camera GUI; no device discovery, permission request, session start or photo capture.")
    exit(0)
}
let app=NSApplication.shared;let delegate=Delegate();app.delegate=delegate;app.setActivationPolicy(.regular);app.run()
