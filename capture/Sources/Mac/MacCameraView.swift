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
    var onPhoto:((Data)->Bool)?
    var onVideo:((URL)->Bool)?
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

    @Published var notice=L("Камера выключена","Camera off")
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
        interruptionObserver=NotificationCenter.default.addObserver(forName:AVCaptureSession.runtimeErrorNotification,object:session,queue:.main){[weak self] _ in self?.stop();self?.notice=L("Сеанс камеры прерван.","Camera session interrupted.")}
    }
    deinit{if let interruptionObserver{NotificationCenter.default.removeObserver(interruptionObserver)}}
    func requestStart(){
        guard state != .running,state != .requesting,state != .starting,NSApp.isActive else{return}
        desired=true;generation+=1;let token=generation;allow(token)
        switch AVCaptureDevice.authorizationStatus(for:.video){
        case .authorized:configure(token)
        case .notDetermined:
            state = .requesting;notice=L("Ожидается разрешение macOS","Waiting for macOS permission")
            AVCaptureDevice.requestAccess(for:.video){[weak self] granted in
                DispatchQueue.main.async{
                    guard let self,self.desired,self.generation==token else{return}
                    guard granted,NSApp.isActive else{self.stop();self.notice=granted ? L("Нажмите включить снова","Press Enable again"):L("Доступ не предоставлен","Permission not granted");return}
                    self.configure(token)
                }
            }
        default:desired=false;state = .failed;notice=L("Доступ запрещён. Проверьте Конфиденциальность → Камера.","Permission denied. Check Privacy & Security > Camera.")
        }
    }
    private func configure(_ token:Int){
        guard desired,generation==token,NSApp.isActive else{return}
        let devices=AVCaptureDevice.DiscoverySession(deviceTypes:[.builtInWideAngleCamera,.externalUnknown],mediaType:.video,position:.unspecified).devices
        choices=devices.map{CameraChoice(id:$0.uniqueID,title:$0.localizedName)}
        guard let device=devices.first(where:{$0.uniqueID==selection}) ?? devices.first else{desired=false;state = .failed;notice=L("Камера недоступна","Camera unavailable");return}
        selection=device.uniqueID;state = .starting;notice=L("Подключение…","Connecting…")
        let video=videoMode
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

                }
                self.session.commitConfiguration()
                if success && self.allowed(token){self.session.startRunning();success=self.session.isRunning}else{success=false}
            }catch{}
            DispatchQueue.main.async{
                guard self.generation==token,self.desired,NSApp.isActive else{self.queue.async{self.session.stopRunning()};return}
                self.state=success ? .running:.failed;self.notice=success ? L("Камера включена","Camera on"):L("Не удалось включить камеру","Could not enable camera")
                if !success{self.desired=false}
            }
        }
    }
    private func stopSessionAndRemoveAudio(){
        if movie.isRecording{movie.stopRecording()}
        if session.isRunning{session.stopRunning()}
        session.beginConfiguration()
        for input in session.inputs {
            if let device=input as? AVCaptureDeviceInput,device.device.hasMediaType(.audio){session.removeInput(device)}
        }
        session.commitConfiguration()
    }
    func stop(){
        desired=false;generation+=1;allow(nil);photoID=nil;state = .idle;busy=false;pendingData=nil;notice=L("Камера выключена","Camera off")
        saveVideoOnStop=false;recording=false
        // Save dialog is itself an explicit foreground user action. If app goes away, discard its unsaved photo.
        if let panel=pendingPanel {panel.cancel(nil);pendingPanel=nil}
        queue.async{[weak self] in self?.stopSessionAndRemoveAudio()}
    }
    func selectCamera(_ id:String){selection=id;if state == .running{stop();notice=L("Камера выбрана. Нажмите включить.","Camera selected. Press Enable.")}}
    func toggleRecording(){
        guard videoMode,state == .running,NSApp.isActive else{return}
        if recording {
            saveVideoOnStop=true;notice=L("Завершение записи…","Finishing recording…")
            queue.async{[movie] in if movie.isRecording{movie.stopRecording()}}
            return
        }
        guard !busy, videoURL==nil else{return}
        // Audio authorization and input activation exist only at explicit Record.
        let audio=wantsAudio
        if audio {
            switch AVCaptureDevice.authorizationStatus(for:.audio) {
            case .authorized:break
            case .notDetermined:
                busy=true;let permissionGeneration=generation
                AVCaptureDevice.requestAccess(for:.audio){[weak self] granted in
                    DispatchQueue.main.async{
                        guard let self,self.generation==permissionGeneration,self.desired,NSApp.isActive else{return}
                        self.busy=false;self.notice=granted ? L("Микрофон разрешён. Нажмите запись ещё раз.","Microphone granted. Press Record again."):L("Микрофон запрещён. Выключите звук.","Microphone denied. Disable audio.")
                    }
                };return
            default:notice=L("Микрофон запрещён. Выключите звук.","Microphone denied. Disable audio.");return
            }
        }
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("MacintoshCamera-"+UUID().uuidString+".mov")
        videoURL=url;videoGeneration=generation;saveVideoOnStop=false;busy=true;recording=true;notice=L("Подготовка записи…","Preparing recording…")
        let token=generation
        queue.async{[weak self] in
            guard let self else{return}
            guard self.allowed(token),self.session.isRunning else{DispatchQueue.main.async{if self.videoURL==url{self.videoURL=nil;self.recording=false;self.busy=false}};return}
            if audio {
                self.session.beginConfiguration()
                let input=AVCaptureDevice.default(for:.audio).flatMap{try? AVCaptureDeviceInput(device:$0)}
                let allowed=input.map{self.session.canAddInput($0)} ?? false
                if allowed,let input{self.session.addInput(input)}
                self.session.commitConfiguration()
                guard allowed,self.allowed(token),self.session.isRunning else{
                    self.stopSessionAndRemoveAudio()
                    DispatchQueue.main.async{if self.videoURL==url{self.videoURL=nil;self.recording=false;self.busy=false;self.state = .failed;self.notice=L("Не удалось подключить микрофон.","Could not enable microphone.")}}
                    return
                }
            }
            self.movie.maxRecordedDuration=CMTime(seconds:120,preferredTimescale:600)
            self.movie.maxRecordedFileSize=100*1024*1024
            self.movie.startRecording(to:url,recordingDelegate:self)
        }
    }
    func fileOutput(_ output:AVCaptureFileOutput,didStartRecordingTo fileURL:URL,from connections:[AVCaptureConnection]){
        DispatchQueue.main.async{[weak self] in
            guard let self else{return}
            guard self.videoURL==fileURL else{return}
            if !self.desired || self.saveVideoOnStop || !NSApp.isActive {
                self.queue.async{if self.movie.isRecording{self.movie.stopRecording()}}
            }else{self.notice=L("● ЗАПИСЬ","● RECORDING")}
        }
    }
    var hasPendingVideo:Bool{videoURL != nil}
    func fileOutput(_ output:AVCaptureFileOutput,didFinishRecordingTo outputFileURL:URL,from connections:[AVCaptureConnection],error:Error?){
        DispatchQueue.main.async{[weak self] in
            guard let self else{try? FileManager.default.removeItem(at:outputFileURL);return}
            guard self.videoURL==outputFileURL else{try? FileManager.default.removeItem(at:outputFileURL);return}
            self.recording=false
            let successful=error==nil || ((error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true)
            let ready=self.saveVideoOnStop && self.videoGeneration==self.generation && self.desired && NSApp.isActive && successful
            // All matching completions, including limit, error, close or cancellation, end session and remove audio.
            self.desired=false;self.allow(nil);self.state = .idle
            self.queue.async{self.stopSessionAndRemoveAudio()}
            defer{try? FileManager.default.removeItem(at:outputFileURL);self.videoURL=nil;self.busy=false;self.saveVideoOnStop=false}
            guard ready else{
                self.notice=L("Запись остановлена без сохранения. Нажмите Стоп и сохранить до лимита.","Recording ended without saving. Press Stop & add before the limit.")
                return
            }
            let ok=self.onVideo?(outputFileURL) ?? false
            self.notice=ok ? L("Видео в коллекции","Video added to library"):L("Не сохранено","Not saved")

        }
    }
    func takePhoto(){
        guard CameraPolicy.canCapture(state,NSApp.isActive,busy) else{return}
        busy=true;notice=L("Снимок…","Capturing…")
        let settings=AVCapturePhotoSettings(format:[AVVideoCodecKey:AVVideoCodecType.jpeg]);photoID=settings.uniqueID;let token=generation
        queue.async{[weak self] in guard let self else{return};if self.allowed(token) && self.session.isRunning{self.output.capturePhoto(with:settings,delegate:self)}else{DispatchQueue.main.async{self.busy=false}}}
    }
    func photoOutput(_ output:AVCapturePhotoOutput,didFinishProcessingPhoto photo:AVCapturePhoto,error:Error?){
        let data=error==nil ? photo.fileDataRepresentation():nil
        DispatchQueue.main.async{[weak self] in
            guard let self,self.desired,self.state == .running,self.busy,self.photoID==photo.resolvedSettings.uniqueID,NSApp.isActive else{return}
            guard let data,!data.isEmpty,data.count<=100_000_000 else{self.busy=false;self.notice=L("Снимок недоступен","Photo unavailable");return}
            let ok=self.onPhoto?(data) ?? false
            self.pendingData=nil;self.busy=false;self.photoID=nil
            self.notice=ok ? L("Снимок в коллекции","Photo added to library"):L("Не сохранено","Not saved")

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
                else{VStack(spacing:12){Image(systemName:"camera").font(.system(size:54));Text(L("ПРЕДПРОСМОТР ВЫКЛЮЧЕН","PREVIEW OFF")).font(.system(.caption,design:.monospaced));Text(L("Камера не запускается автоматически","Camera does not start automatically")).font(.caption)}.foregroundStyle(paper.opacity(0.7))}
            }.aspectRatio(4/3,contentMode:.fit).overlay(Rectangle().stroke(paper.opacity(0.4),lineWidth:1))
            if !model.choices.isEmpty{
                Picker(L("Камера","Camera"),selection:Binding(get:{model.selection},set:{model.selectCamera($0)})){ForEach(model.choices){Text($0.title).tag($0.id)}}.disabled(model.state == .starting || model.busy)
            }
            HStack{
                Picker(L("Режим","Mode"),selection:$model.videoMode){Text(L("Фото","Photo")).tag(false);Text(L("Видео","Video")).tag(true)}.pickerStyle(.segmented).disabled(model.state != .idle && model.state != .failed || model.busy)
                if model.videoMode{Toggle(L("Микрофон","Microphone"),isOn:$model.wantsAudio).disabled(model.state != .idle && model.state != .failed || model.busy)}
            }
            HStack{
                Button(model.state == .running ? L("Выключить","Turn off"):L("Включить камеру","Enable camera")){if model.state == .running{model.stop()}else{model.requestStart()}}.disabled(model.state == .requesting || model.state == .starting)
                Spacer()
                if model.videoMode{
                    Button{model.toggleRecording()}label:{Label(model.recording ? L("Стоп и сохранить","Stop & add"):L("Запись","Record"),systemImage:model.recording ? "stop.fill":"record.circle")}.disabled(model.state != .running || (model.busy && !model.recording))
                }else{Button{model.takePhoto()}label:{Label(L("Снимок в коллекцию","Capture to library"),systemImage:"camera.fill")}.disabled(model.state != .running || model.busy)}
            }.controlSize(.large)
            Text(model.notice).font(.system(.caption,design:.monospaced)).frame(maxWidth:.infinity,alignment:.leading)
            Text(L("Видео и микрофон — только по вашему выбору. До 2 мин / 100 МБ. Нет фонового захвата. Снимок или завершённое видео добавляется в локальную коллекцию по явной кнопке.","Video and microphone are optional. Up to 2 min / 100 MB. No background capture. Explicit capture or stop-and-add saves a copy to the local library.")).font(.caption)
        }.padding(16).foregroundStyle(paper).background(ink).preferredColorScheme(.dark).frame(minWidth:380,minHeight:430)
    }
}
