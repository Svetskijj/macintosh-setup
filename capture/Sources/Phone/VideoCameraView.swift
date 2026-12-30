#if os(iOS)
import SwiftUI
import AVFoundation
import UIKit
import Darwin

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
        func permissionState(_ value:AVAuthorizationStatus)->CapturePermission {
            switch value{case .authorized:return .authorized;case .notDetermined:return .notDetermined;default:return .denied}
        }
        let camera=permissionState(AVCaptureDevice.authorizationStatus(for:.video))
        let microphone=withAudio ? permissionState(AVCaptureDevice.authorizationStatus(for:.audio)):.denied
        switch CapturePermit.video(camera:camera,microphone:microphone,wantsAudio:withAudio,explicitRecord:true) {
        case .requestCamera:
            status = .requesting
            AVCaptureDevice.requestAccess(for:.video){[weak self] granted in
                Task{@MainActor in
                    guard let self else{return}
                    self.status=granted ? .idle:.denied
                    self.message=granted ? L("Разрешение получено. Нажмите запись ещё раз.","Permission granted. Press Record again."):L("Камера не разрешена.","Camera permission denied.")
                }
            };return
        case .requestMicrophone:
            status = .requesting
            AVCaptureDevice.requestAccess(for:.audio){[weak self] granted in
                Task{@MainActor in
                    guard let self else{return}
                    self.status=granted ? .idle:.denied
                    self.message=granted ? L("Микрофон разрешён. Нажмите запись ещё раз.","Microphone granted. Press Record again."):L("Микрофон не разрешён. Выключите звук или разрешите доступ.","Microphone denied. Disable audio or allow access.")
                }
            };return
        case .denied:
            self.status = .denied;message=L("Доступ к камере или выбранному микрофону запрещён.","Camera or selected microphone permission denied.");return
        case .start:break
        }
        clearFinished()
        generation += 1
        let token=generation
        let url:URL
        do {
            let folder=FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("MacintoshCaptureVideo-"+UUID().uuidString,isDirectory:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700,.protectionKey:FileProtectionType.complete])
            let attrs=try FileManager.default.attributesOfItem(atPath:folder.path)
            guard (attrs[.posixPermissions] as? NSNumber)?.intValue==0o700,CaptureFileProtection.complete(attrs) else{throw CaptureError.unsafe}
            url=folder.appendingPathComponent("capture.mov")
        }catch{status = .failed;message=L("Защищённое временное хранилище недоступно.","Protected temporary storage unavailable.");return}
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
    nonisolated private static func removeOwn(_ u:URL) {
        let folder=u.deletingLastPathComponent()
        let prefix="MacintoshCaptureVideo-"
        guard folder.deletingLastPathComponent().standardizedFileURL==FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL,
              folder.lastPathComponent.hasPrefix(prefix),UUID(uuidString:String(folder.lastPathComponent.dropFirst(prefix.count))) != nil,
              u.lastPathComponent=="capture.mov",
              folder.standardizedFileURL.path==folder.resolvingSymlinksInPath().standardizedFileURL.path else{return}
        try? FileManager.default.removeItem(at:u)
        // rmdir only removes an empty generated directory; never recursive deletion.
        _=folder.path.withCString{Darwin.rmdir($0)}
    }
    private func removeOwn(_ u:URL){Self.removeOwn(u)}
    nonisolated func fileOutput(_ output:AVCaptureFileOutput,didFinishRecordingTo outputFileURL:URL,from connections:[AVCaptureConnection],error:Error?) {
        let successful=error==nil || ((error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true)
        Task{@MainActor [weak self] in
            guard let self else{Self.removeOwn(outputFileURL);return}
            if self.discardPending.remove(outputFileURL) != nil {self.removeOwn(outputFileURL);return}
            guard self.currentURL==outputFileURL else{self.removeOwn(outputFileURL);return}
            self.currentURL=nil;self.engine.stop()
            guard successful,let size=(try? outputFileURL.resourceValues(forKeys:[.fileSizeKey]))?.fileSize,size>0,size<=110*1024*1024 else {
                self.removeOwn(outputFileURL);self.status = .failed;return
            }
            do{try FileManager.default.setAttributes([.protectionKey:FileProtectionType.complete],ofItemAtPath:outputFileURL.path);guard CaptureFileProtection.complete(try FileManager.default.attributesOfItem(atPath:outputFileURL.path)) else{throw CaptureError.unsafe}}catch{self.removeOwn(outputFileURL);self.status = .failed;return}
            self.cleanupURL=outputFileURL;self.finishedURL=outputFileURL;self.status = .finished
        }
    }
    deinit {
        engine.stop()
        if let u=currentURL{Self.removeOwn(u)}
        if let u=cleanupURL{Self.removeOwn(u)}
        for u in discardPending{Self.removeOwn(u)}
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
    let addCapture:(URL)->Bool
    @State private var added=false
    @State private var addStatus=""
    @State private var discardConfirm=false
    @State private var closeAfterDiscard=false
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
                    HStack {Circle().fill(.red).frame(width:12,height:12);Text(L("ЗАПИСЬ","RECORDING")).font(.system(.caption,design:.monospaced).bold())}
                        .accessibilityLabel(L("Идёт видеозапись","Video recording in progress"))
                } else {
                    Image(systemName:model.status == .finished ? "film":"video").font(.system(size:48)).foregroundStyle(.secondary)
                }
                Toggle(L("Микрофон для видео","Microphone for video"),isOn:$microphone)
                    .disabled(model.status == .recording || model.status == .starting || model.status == .finishing)
                if model.status == .recording || model.status == .starting {
                    Button {model.stop()} label:{Label(L("Стоп","Stop"),systemImage:"stop.circle").frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.borderedProminent)
                } else if model.status == .finished {
                    Button {if let url=model.finishedURL{added=addCapture(url);addStatus=added ? L("Копия добавлена.","Copy added."):L("Не сохранено.","Not saved.")}} label:{Label(L("В коллекцию","Add to library"),systemImage:"tray.and.arrow.down")}.disabled(added)
                    Button {share=true} label:{Label(L("Поделиться / сохранить видео","Share / save video"),systemImage:"square.and.arrow.up")}.buttonStyle(.borderedProminent)
                    Button(L("Новая запись","New recording")){requestDiscard(close:false)}.buttonStyle(.bordered)
                } else if model.status == .finishing {
                    ProgressView(L("Завершение","Finishing"))
                } else {
                    Button {model.record(withAudio:microphone)} label:{Label(L("Запись","Record"),systemImage:"record.circle").frame(maxWidth:.infinity,minHeight:44)}
                        .buttonStyle(.borderedProminent).disabled(model.status == .requesting)
                }
                if !addStatus.isEmpty{Text(addStatus).font(.caption)}
                if !model.message.isEmpty {Text(model.message).font(.caption)}
                if model.status == .denied {Button(L("Настройки доступа","Access settings")){if let u=URL(string:UIApplication.openSettingsURLString){UIApplication.shared.open(u)}}}
                if model.status == .failed || model.status == .unavailable{Text(L("Запись недоступна на этом устройстве.","Recording unavailable on this device.")).font(.caption)}
                Text(L("До 2 минут или 100 МБ. Микрофон только при включённом переключателе и нажатии «Запись». Видео не сохраняется автоматически в медиатеку; закрытие удаляет временную копию.","Up to 2 minutes or 100 MB. Microphone only when enabled and you press Record. Nothing is saved automatically to Photos; closing removes the temporary copy.")).font(.caption2).foregroundStyle(.secondary)
            }.padding(16).navigationTitle(L("Видео","Video"))
                .toolbar{ToolbarItem(placement:.cancellationAction){Button(L("Готово","Done")){requestDiscard(close:true)}}}
                .interactiveDismissDisabled(model.status == .recording || model.status == .starting || model.status == .finishing || (model.status == .finished && !added))
                .confirmationDialog(L("Удалить несохранённую запись?","Discard unsaved recording?"),isPresented:$discardConfirm,titleVisibility:.visible){
                    Button(L("Удалить запись","Discard recording"),role:.destructive){finishDiscard(close:closeAfterDiscard)}
                    Button(L("Отмена","Cancel"),role:.cancel){}
                }
                .sheet(isPresented:$share){if let url=model.finishedURL{VideoFileShare(url:url)}}
                .onDisappear{model.close()}
                .onChange(of:phase){_,value in if value != .active {model.stop()}}
        }.preferredColorScheme(.dark).modifier(CapturePrivacyShield())
    }
    private func requestDiscard(close:Bool){
        let unsaved=model.status == .recording || model.status == .starting || model.status == .finishing || (model.status == .finished && !added)
        if unsaved{closeAfterDiscard=close;discardConfirm=true}else{finishDiscard(close:close)}
    }
    private func finishDiscard(close:Bool){model.close();added=false;addStatus="";if close{dismiss()}}

}
#endif
