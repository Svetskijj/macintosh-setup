#if os(iOS)
import SwiftUI
import AVFoundation
import UIKit

/// Serial engine owns the session and its output. Desired generation is locked,
/// so queued starts and captures can be invalidated immediately.
private final class StillCameraEngine:@unchecked Sendable {
    enum Result {case running,unavailable,failed,cancelled}
    let session=AVCaptureSession()
    private let output=AVCapturePhotoOutput()
    private let queue=DispatchQueue(label:"local.macintoshtimer.camera",qos:.userInitiated)
    private let gate=CameraPermissionGate()
    private var configured=false
    func permit(_ token:Int){gate.permit(token)}
    private func allowed(_ token:Int)->Bool{gate.allowed(token)}
    func start(_ token:Int,completion:@escaping (Result)->Void) {
        queue.async { [self] in
            guard allowed(token) else{completion(.cancelled);return}
            if !configured {
                guard let device=AVCaptureDevice.default(.builtInWideAngleCamera,for:.video,position:.back) ?? AVCaptureDevice.default(for:.video),
                      let input=try? AVCaptureDeviceInput(device:device) else{completion(.unavailable);return}
                session.beginConfiguration();session.sessionPreset = .photo
                guard session.canAddInput(input),session.canAddOutput(output) else {
                    session.commitConfiguration();completion(.failed);return
                }
                session.addInput(input);session.addOutput(output);session.commitConfiguration()
                configured=true
            }
            guard allowed(token) else{completion(.cancelled);return}
            if !session.isRunning {session.startRunning()}
            guard allowed(token) else {
                if session.isRunning{session.stopRunning()}
                completion(.cancelled);return
            }
            completion(session.isRunning ? .running:.failed)
        }
    }
    func capture(_ token:Int,settings:AVCapturePhotoSettings,delegate:AVCapturePhotoCaptureDelegate,onRejected:@escaping ()->Void) {
        queue.async { [self] in
            guard allowed(token),session.isRunning else{onRejected();return}
            if let c=output.connection(with:.video),c.isVideoRotationAngleSupported(90){c.videoRotationAngle=90}
            output.capturePhoto(with:settings,delegate:delegate)
        }
    }
    func stop() {
        gate.revoke()
        queue.async {[self] in if session.isRunning{session.stopRunning()}}
    }
}

/// Optional foreground still camera. Only Start may request permission.
@MainActor final class StillCameraModel:NSObject,ObservableObject,AVCapturePhotoCaptureDelegate {
    enum Status:Equatable {case idle,requesting,starting,running,denied,unavailable,failed}
    @Published private(set) var status:Status = .idle
    @Published private(set) var photo:UIImage?
    @Published private(set) var taking=false
    private let engine=StillCameraEngine()
    var session:AVCaptureSession{engine.session}
    private var generation=0
    private var requested=false
    private var captureID:Int64?

    func start() {
        guard status != .starting && status != .requesting && status != .running else{return}
        requested=true; generation += 1
        let token=generation
        photo=nil;captureID=nil
        switch AVCaptureDevice.authorizationStatus(for:.video) {
        case .authorized:configure(token:token)
        case .notDetermined:
            status = .requesting
            AVCaptureDevice.requestAccess(for:.video) { [weak self] granted in
                Task { @MainActor in
                    guard let self,self.requested,self.generation==token else{return}
                    if granted {self.configure(token:token)} else {self.status = .denied}
                }
            }
        case .denied,.restricted:status = .denied
        @unknown default:status = .unavailable
        }
    }
    private func configure(token:Int) {
        guard requested,generation==token else{return}
        status = .starting
        engine.permit(token)
        engine.start(token){[weak self] result in
            Task { @MainActor in
                guard let self,self.requested,self.generation==token else{return}
                switch result {
                case .running:self.status = .running
                case .unavailable:self.status = .unavailable
                case .failed:self.status = .failed
                case .cancelled:break
                }
            }
        }
    }
    func capture() {
        guard requested,status == .running,!taking else{return}
        taking=true
        let token=generation,settings=AVCapturePhotoSettings()
        let id=settings.uniqueID;captureID=id
        engine.capture(token,settings:settings,delegate:self){[weak self] in
            Task { @MainActor in
                guard let self,self.generation==token,self.captureID==id else{return}
                self.taking=false;self.captureID=nil
            }
        }
    }
    nonisolated func photoOutput(_ output:AVCapturePhotoOutput,didFinishProcessingPhoto photo:AVCapturePhoto,error:Error?) {
        let id=photo.resolvedSettings.uniqueID
        let data=error==nil ? photo.fileDataRepresentation():nil
        Task { @MainActor [weak self] in
            guard let self,self.requested,self.status == .running,self.captureID==id else{return}
            self.taking=false;self.captureID=nil
            guard let data,let image=UIImage(data:data) else{return}
            self.photo=image
            self.stop(keepPhoto:true)
        }
    }
    func stop(keepPhoto:Bool=false) {
        requested=false;generation += 1; taking=false;captureID=nil
        if !keepPhoto {photo=nil}
        status = .idle
        engine.stop()
    }
    deinit {engine.stop()}
}

private final class CameraPreviewSurface:UIView {
    override class var layerClass:AnyClass {AVCaptureVideoPreviewLayer.self}
    var preview:AVCaptureVideoPreviewLayer {layer as! AVCaptureVideoPreviewLayer}
}
private struct CameraPreview:UIViewRepresentable {
    let session:AVCaptureSession
    func makeUIView(context:Context)->CameraPreviewSurface {
        let view=CameraPreviewSurface()
        view.preview.session=session;view.preview.videoGravity = .resizeAspectFill
        return view
    }
    func updateUIView(_ uiView:CameraPreviewSurface,context:Context){
        if let c=uiView.preview.connection,c.isVideoRotationAngleSupported(90){c.videoRotationAngle=90}
    }
}
private struct NativePhotoShare:UIViewControllerRepresentable {
    let image:UIImage
    func makeUIViewController(context:Context)->UIActivityViewController {
        UIActivityViewController(activityItems:[image],applicationActivities:nil)
    }
    func updateUIViewController(_ controller:UIActivityViewController,context:Context){}
}

struct StillCameraView:View {
    let addCapture:(UIImage)->Bool
    @State private var added=false
    @State private var addStatus=""
    @State private var discardConfirm=false
    @State private var closeAfterDiscard=false
    @StateObject private var model=StillCameraModel()
    @State private var showShare=false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    var body:some View {
        NavigationStack {
            VStack(spacing:16) {
                Text(L("MACINTOSH / КАМЕРА","MACINTOSH / CAMERA")).font(.system(.caption,design:.monospaced)).foregroundStyle(.secondary)
                ZStack {
                    Rectangle().fill(Color.white.opacity(0.06))
                    if let image=model.photo {
                        Image(uiImage:image).resizable().scaledToFit()
                    } else if model.status == .running {
                        CameraPreview(session:model.session)
                    } else {
                        Image(systemName:"camera").font(.system(size:44)).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth:.infinity,maxHeight:420).clipShape(RoundedRectangle(cornerRadius:4)).accessibilityLabel(model.photo == nil ? L("Предпросмотр камеры","Camera preview"):L("Готовый снимок","Captured photo"))
                if model.photo != nil {
                    HStack {
                        Button {if let image=model.photo{added=addCapture(image);addStatus=added ? L("Копия добавлена.","Copy added."):L("Не сохранено.","Not saved.")}} label:{Label(L("В коллекцию","Add to library"),systemImage:"tray.and.arrow.down")}.disabled(added)
                        Button {showShare=true} label:{Label(L("Поделиться / сохранить","Share / save"),systemImage:"square.and.arrow.up")}
                        Button {requestDiscard(close:false)} label:{Label(L("Новый","New"),systemImage:"arrow.counterclockwise")}
                    }.buttonStyle(.bordered)
                } else if model.status == .running {
                    HStack{
                        Button {model.capture()} label:{Label(L("Снимок","Photo"),systemImage:"camera.fill").frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.borderedProminent).disabled(model.taking)
                        Button {model.stop()} label:{Image(systemName:"stop.circle")}.buttonStyle(.bordered).accessibilityLabel(L("Остановить камеру","Stop camera"))
                    }
                } else {
                    Button {model.start()} label:{Label(L("Включить камеру","Enable camera"),systemImage:"camera").frame(maxWidth:.infinity,minHeight:44)}
                        .buttonStyle(.borderedProminent).disabled(model.status == .requesting || model.status == .starting)
                }
                if !addStatus.isEmpty{Text(addStatus).font(.caption)}
                if model.status == .denied {
                    Text(L("Камера недоступна без разрешения.","Camera unavailable without permission.")).font(.caption)
                    Button(L("Настройки доступа","Access settings")){
                        if let url=URL(string:UIApplication.openSettingsURLString){UIApplication.shared.open(url)}
                    }
                }
                if model.status == .unavailable || model.status == .failed {
                    Text(L("Камера недоступна на этом устройстве.","Camera unavailable on this device.")).font(.caption)
                }
                Text(L("Только снимок по кнопке. Никакого микрофона, видео, фоновой съёмки или доступа к медиатеке. Снимок хранится в памяти до вашего действия.","Still photo by explicit button only. No microphone, video, background capture or library access. The photo stays in memory until you act.")).font(.caption2).foregroundStyle(.secondary)
            }
            .padding(14).navigationTitle(L("Камера","Camera"))
            .toolbar {ToolbarItem(placement:.cancellationAction){Button(L("Готово","Done")){requestDiscard(close:true)}}}
            .interactiveDismissDisabled(model.photo != nil && !added)
            .confirmationDialog(L("Удалить несохранённый снимок?","Discard unsaved photo?"),isPresented:$discardConfirm,titleVisibility:.visible){
                Button(L("Удалить снимок","Discard photo"),role:.destructive){finishDiscard(close:closeAfterDiscard)}
                Button(L("Отмена","Cancel"),role:.cancel){}
            }
            .sheet(isPresented:$showShare){if let image=model.photo{NativePhotoShare(image:image)}}
            .onDisappear{model.stop()}
            .onChange(of:phase){_,value in if value != .active {model.stop(keepPhoto:true)}}
        }.preferredColorScheme(.dark).modifier(CapturePrivacyShield())
    }
    private func requestDiscard(close:Bool){
        if model.photo != nil && !added{closeAfterDiscard=close;discardConfirm=true}
        else{finishDiscard(close:close)}
    }
    private func finishDiscard(close:Bool){model.stop();added=false;addStatus="";if close{dismiss()}}

}
#endif
