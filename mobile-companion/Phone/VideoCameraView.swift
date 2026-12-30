#if os(iOS)
import SwiftUI
import AVFoundation
import UIKit

private final class VideoEngine:@unchecked Sendable {
    enum Result {case running,unavailable,failed,cancelled}
    let session=AVCaptureSession()
    private let movie=AVCaptureMovieFileOutput()
    private let queue=DispatchQueue(label:"local.macintoshtimer.video",qos:.userInitiated)
    private let gate=CameraPermissionGate()
    func start(token:Int,audio:Bool,url:URL,delegate:AVCaptureFileOutputRecordingDelegate,completion:@escaping(Result)->Void) {
        gate.permit(token)
        queue.async { [self] in
            guard gate.allowed(token) else{completion(.cancelled);return}
            guard let camera=AVCaptureDevice.default(.builtInWideAngleCamera,for:.video,position:.back) ?? AVCaptureDevice.default(for:.video),
                  let visual=try? AVCaptureDeviceInput(device:camera) else{completion(.unavailable);return}
            session.beginConfiguration()
            for item in session.inputs {session.removeInput(item)}
            for item in session.outputs {session.removeOutput(item)}
            session.sessionPreset = .high
            guard session.canAddInput(visual),session.canAddOutput(movie) else{session.commitConfiguration();completion(.failed);return}
            session.addInput(visual)
            if audio {
                guard let mic=AVCaptureDevice.default(for:.audio),let input=try? AVCaptureDeviceInput(device:mic),session.canAddInput(input) else {
                    session.commitConfiguration();completion(.unavailable);return
                }
                session.addInput(input)
            }
            session.addOutput(movie);session.commitConfiguration()
            movie.maxRecordedDuration=CMTime(seconds:120,preferredTimescale:1)
            movie.maxRecordedFileSize=100*1024*1024
            guard gate.allowed(token) else{completion(.cancelled);return}
            if !session.isRunning {session.startRunning()}
            guard gate.allowed(token),session.isRunning else {
                if session.isRunning{session.stopRunning()}
                completion(.cancelled);return
            }
            if let c=movie.connection(with:.video),c.isVideoRotationAngleSupported(90){c.videoRotationAngle=90}
            movie.startRecording(to:url,recordingDelegate:delegate)
            completion(.running)
        }
    }
    func stop() {
        gate.revoke()
        queue.async {[self] in
            if movie.isRecording{movie.stopRecording()}
            if session.isRunning{session.stopRunning()}
        }
    }
}

@MainActor private final class VideoCameraModel:NSObject,ObservableObject,AVCaptureFileOutputRecordingDelegate {
    enum Status:Equatable {case idle,requesting,starting,recording,finishing,finished,denied,unavailable,failed}
    @Published private(set) var status:Status = .idle
    @Published private(set) var finishedURL:URL?
    @Published private(set) var message=""
    private let engine=VideoEngine()
    var session:AVCaptureSession{engine.session}
    private var generation=0
    private var currentURL:URL?
    private var cleanupURL:URL?
    private var discardPending:Set<URL>=[]
    private var stopRequested=false

    /// A permission prompt is given its own user-initiated step. Granting it never starts recording automatically.
    func record(withAudio:Bool) {
        guard status == .idle || status == .denied || status == .unavailable || status == .failed else{return}
        message=""
        let camera=AVCaptureDevice.authorizationStatus(for:.video)
        if camera == .notDetermined {
            status = .requesting
            AVCaptureDevice.requestAccess(for:.video){[weak self] granted in
                Task{@MainActor in
                    guard let self else{return}
                    self.status=granted ? .idle:.denied
                    self.message=granted ? "Разрешение получено. Нажмите запись ещё раз.":"Камера не разрешена."
                }
            };return
        }
        guard camera == .authorized else{status = .denied;message="Камера не разрешена.";return}
        if withAudio {
            let microphone=AVCaptureDevice.authorizationStatus(for:.audio)
            if microphone == .notDetermined {
                status = .requesting
                AVCaptureDevice.requestAccess(for:.audio){[weak self] granted in
                    Task{@MainActor in
                        guard let self else{return}
                        self.status=granted ? .idle:.denied
                        self.message=granted ? "Микрофон разрешён. Нажмите запись ещё раз.":"Микрофон не разрешён. Выключите звук или разрешите доступ."
                    }
                };return
            }
            guard microphone == .authorized else{status = .denied;message="Микрофон не разрешён. Выключите звук или разрешите доступ.";return}
        }
        clearFinished()
        generation += 1
        let token=generation
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("MacintoshVideo-"+UUID().uuidString+".mov")
        currentURL=url;stopRequested=false;status = .starting
        engine.start(token:token,audio:withAudio,url:url,delegate:self){[weak self] result in
            Task{@MainActor in
                guard let self,self.generation==token,self.currentURL==url else{return}
                switch result {
                case .running: if !self.stopRequested {self.status = .recording}
                case .cancelled: self.currentURL=nil;self.status = .idle;self.removeOwn(url)
                case .unavailable:self.currentURL=nil;self.status = .unavailable;self.removeOwn(url)
                case .failed:self.currentURL=nil;self.status = .failed;self.removeOwn(url)
                }
            }
        }
    }
    func stop() {
        guard status == .recording || status == .starting else{return}
        stopRequested=true;status = .finishing
        engine.stop()
    }
    func close() {
        generation += 1
        if let url=currentURL{discardPending.insert(url)}
        currentURL=nil
        engine.stop()
        clearFinished()
        status = .idle
    }
    private func clearFinished(){if let u=cleanupURL{removeOwn(u)};cleanupURL=nil;finishedURL=nil}
    private func removeOwn(_ u:URL) {
        guard u.deletingLastPathComponent().standardizedFileURL==FileManager.default.temporaryDirectory.standardizedFileURL,
              u.lastPathComponent.hasPrefix("MacintoshVideo-"),u.pathExtension=="mov" else{return}
        try? FileManager.default.removeItem(at:u)
    }
    nonisolated func fileOutput(_ output:AVCaptureFileOutput,didFinishRecordingTo outputFileURL:URL,from connections:[AVCaptureConnection],error:Error?) {
        let successful=error==nil || ((error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true)
        Task{@MainActor [weak self] in
            guard let self else{return}
            if self.discardPending.remove(outputFileURL) != nil {self.removeOwn(outputFileURL);return}
            guard self.currentURL==outputFileURL else{self.removeOwn(outputFileURL);return}
            self.currentURL=nil;self.engine.stop()
            guard successful,let size=(try? outputFileURL.resourceValues(forKeys:[.fileSizeKey]))?.fileSize,size>0,size<=110*1024*1024 else {
                self.removeOwn(outputFileURL);self.status = .failed;return
            }
            try? FileManager.default.setAttributes([.protectionKey:FileProtectionType.complete],ofItemAtPath:outputFileURL.path)
            self.cleanupURL=outputFileURL;self.finishedURL=outputFileURL;self.status = .finished
        }
    }
    deinit {
        engine.stop()
        if let u=currentURL{try? FileManager.default.removeItem(at:u)}
        if let u=cleanupURL{try? FileManager.default.removeItem(at:u)}
    }
}

private final class VideoPreviewSurface:UIView {
    override class var layerClass:AnyClass{AVCaptureVideoPreviewLayer.self}
    var preview:AVCaptureVideoPreviewLayer{layer as! AVCaptureVideoPreviewLayer}
}
private struct VideoPreview:UIViewRepresentable {
    let session:AVCaptureSession
    func makeUIView(context:Context)->VideoPreviewSurface {
        let v=VideoPreviewSurface();v.preview.session=session;v.preview.videoGravity = .resizeAspectFill;return v
    }
    func updateUIView(_ uiView:VideoPreviewSurface,context:Context){
        if let c=uiView.preview.connection,c.isVideoRotationAngleSupported(90){c.videoRotationAngle=90}
    }
}
private struct VideoFileShare:UIViewControllerRepresentable {
    let url:URL
    func makeUIViewController(context:Context)->UIActivityViewController{UIActivityViewController(activityItems:[url],applicationActivities:nil)}
    func updateUIViewController(_ controller:UIActivityViewController,context:Context){}
}

struct VideoCameraView:View {
    @StateObject private var model=VideoCameraModel()
    @State private var microphone=false
    @State private var share=false
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            VStack(spacing:14) {
                if model.status == .recording {
                    VideoPreview(session:model.session).clipShape(RoundedRectangle(cornerRadius:4)).frame(maxHeight:400)
                    HStack {Circle().fill(.red).frame(width:12,height:12);Text("ЗАПИСЬ").font(.system(.caption,design:.monospaced).bold())}
                        .accessibilityLabel("Идёт видеозапись")
                } else {
                    Image(systemName:model.status == .finished ? "film":"video").font(.system(size:48)).foregroundStyle(.secondary)
                }
                Toggle("Микрофон для видео",isOn:$microphone)
                    .disabled(model.status == .recording || model.status == .starting || model.status == .finishing)
                if model.status == .recording || model.status == .starting {
                    Button {model.stop()} label:{Label("Стоп",systemImage:"stop.circle").frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.borderedProminent)
                } else if model.status == .finished {
                    Button {share=true} label:{Label("Поделиться / сохранить видео",systemImage:"square.and.arrow.up")}.buttonStyle(.borderedProminent)
                    Button("Новая запись"){model.close()}.buttonStyle(.bordered)
                } else if model.status == .finishing {
                    ProgressView("Завершение")
                } else {
                    Button {model.record(withAudio:microphone)} label:{Label("Запись",systemImage:"record.circle").frame(maxWidth:.infinity,minHeight:44)}
                        .buttonStyle(.borderedProminent).disabled(model.status == .requesting)
                }
                if !model.message.isEmpty {Text(model.message).font(.caption)}
                if model.status == .denied {Button("Настройки доступа"){if let u=URL(string:UIApplication.openSettingsURLString){UIApplication.shared.open(u)}}}
                if model.status == .failed || model.status == .unavailable{Text("Запись недоступна на этом устройстве.").font(.caption)}
                Text("До 2 минут или 100 МБ. Микрофон только при включённом переключателе и нажатии «Запись». Видео не сохраняется автоматически в медиатеку; закрытие удаляет временную копию.").font(.caption2).foregroundStyle(.secondary)
            }.padding(16).navigationTitle("Видео")
                .toolbar{ToolbarItem(placement:.cancellationAction){Button("Готово"){model.close();dismiss()}}}
                .sheet(isPresented:$share){if let url=model.finishedURL{VideoFileShare(url:url)}}
                .onDisappear{model.close()}
                .onChange(of:phase){_,value in if value != .active {model.stop()}}
        }.preferredColorScheme(.dark)
    }
}
#endif
