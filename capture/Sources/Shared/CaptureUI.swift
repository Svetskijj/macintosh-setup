import SwiftUI
import UniformTypeIdentifiers
import PDFKit
#if os(iOS)
import UIKit
import PhotosUI
import CoreTransferable
#else
import AppKit
#endif
struct CapturePrivacyShield:ViewModifier {
    @Environment(\.scenePhase) private var phase
    func body(content:Content)->some View {
        content.overlay {
            if phase != .active {
                ZStack{Color.black;Image(systemName:"lock.shield").font(.largeTitle).foregroundStyle(.white)}
                    .ignoresSafeArea().accessibilityLabel("Private content hidden").accessibilityAddTraits(.isModal)
            }
        }.accessibilityHidden(phase != .active)
    }
}
#if os(iOS)
struct CapturePickedImage:Transferable {
    let bytes:Data
    static var transferRepresentation:some TransferRepresentation {
        FileRepresentation(importedContentType:.image){received in
            Self(bytes:try CaptureRepository.readBounded(received.file,max:CaptureKind.image.limit))
        }
    }
}
#endif
func L(_ ru:String,_ en:String)->String {
    Locale.preferredLanguages.first?.lowercased().hasPrefix("ru")==true ? ru:en
}
@MainActor final class CaptureModel:ObservableObject {
    @Published private(set) var items:[CaptureItem]=[]
    @Published var message=""
    @Published var busy=false
    let repo:CaptureRepository
    init(repo:CaptureRepository?=nil) {
        if let repo{self.repo=repo}else{
            let base=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].resolvingSymlinksInPath()
            self.repo=CaptureRepository(root:base.appendingPathComponent("Macintosh Capture QA",isDirectory:true))
        }
    }
    func reload(){do{items=try repo.load().items;message=""}catch{message=L("Коллекция недоступна. Данные не перезаписаны.","Library unavailable. Existing data was not overwritten.")}}
    @discardableResult func add(_ data:Data,kind:CaptureKind,title:String,video:Bool=false)->Bool {
        do{_=try repo.add(data,kind:kind,title:title,generatedVideo:video);reload();message=L("Копия добавлена.","Copy added.");return true}
        catch{message=L("Не удалось добавить: проверьте формат, размер и место.","Could not add: check format, size and free space.");return false}
    }
    func importFile(_ result:Result<[URL],Error>){
        do {
            guard let url=try result.get().first else{return}
            let scope=url.startAccessingSecurityScopedResource();defer{if scope{url.stopAccessingSecurityScopedResource()}}
            let kind:CaptureKind
            switch url.pathExtension.lowercased(){case "pdf":kind = .document;case "txt":kind = .text;case "png","jpg","jpeg","heic","heif","tif","tiff":kind = .image;default:throw CaptureError.invalid}
            let data=try CaptureRepository.readBounded(url,max:kind.limit)
            _=add(data,kind:kind,title:url.deletingPathExtension().lastPathComponent)
        }catch{message=L("Файл не импортирован.","File was not imported.")}
    }
    func captureVideo(_ url:URL)->Bool {
        do{return add(try CaptureRepository.readBounded(url,max:CaptureKind.video.limit),kind:.video,title:L("Видео","Video"),video:true)}catch{message=L("Видео превышает лимит.","Video exceeds the limit.");return false}
    }
    func edit(_ item:CaptureItem,rotate:Bool)->UUID? {
        guard item.kind == .image else{return nil}
        do{let d=try repo.data(item);let edited=try rotate ? CaptureImages.rotate(d):CaptureImages.centerCrop(d);let copy=try repo.add(edited,kind:.image,title:item.title+L(" — копия"," — copy"));reload();message=L("Копия добавлена.","Copy added.");return copy.id}
        catch{message=L("Копия не создана.","Copy was not created.");return nil}
    }
    func removeCopy(_ item:CaptureItem){
        do{try repo.removeCopy(item);reload();message=L("Копия удалена.","Copy removed.")}catch{reload();message=L("Не удалось полностью удалить копию.","Could not fully remove the copy.")}
    }
    func recognize(_ item:CaptureItem)async {
        guard item.kind == .image,!busy else{return};busy=true;defer{busy=false}
        do {
            let data=try repo.data(item)
            let text=try await Task.detached(priority:.userInitiated){try CaptureImages.recognize(data)}.value
            guard !Task.isCancelled else{return}
            try repo.setOCR(text,item:item);reload()
            message=text.isEmpty ? L("Текст не распознан.","No text recognized."):L("Текст сохранён локально.","Text saved locally.")
        }catch{message=L("Распознавание недоступно.","Recognition unavailable.")}
    }
}
struct CaptureExport:FileDocument {
    static var readableContentTypes:[UTType]{[.data,.png,.pdf,.plainText,.quickTimeMovie]}
    var bytes:Data
    init(_ bytes:Data=Data()){self.bytes=bytes}
    init(configuration:ReadConfiguration)throws{bytes=configuration.file.regularFileContents ?? Data()}
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper{FileWrapper(regularFileWithContents:bytes)}
}
struct CaptureLibraryView:View {
    @ObservedObject var model:CaptureModel
    @State private var query=""
    @State private var selected:UUID?
    @State private var exporting=false
    @State private var confirmRemove=false
    @State private var pendingRemove:CaptureItem?
    @State private var preview:CGImage?
    @State private var textPreview:String?
    @State private var export=CaptureExport()
    @State private var exportType:UTType = .data
    @State private var exportName="Capture"
    @Environment(\.dismiss) private var dismiss
    var item:CaptureItem?{model.items.first{$0.id==selected}}
    var filtered:[CaptureItem]{CaptureIndex(schemaVersion:1,items:model.items).matching(query)}
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    TextField(L("Поиск по названию/распознанному тексту","Search titles / recognized text"),text:$query).textFieldStyle(.roundedBorder)
                    if let item {
                        detail(item)
                    }
                    if filtered.isEmpty{Text(L("Нет материалов. Добавьте выбранный снимок или файл.","No captures. Add a selected photo or file.")).foregroundStyle(.secondary)}
                    ForEach(filtered){record in
                        Button{selected=record.id}label:{HStack{Image(systemName:icon(record.kind));VStack(alignment:.leading){Text(record.title).lineLimit(1);Text(record.created,style:.date).font(.caption).foregroundStyle(.secondary)};Spacer();Text(ByteCountFormatter.string(fromByteCount:Int64(record.bytes),countStyle:.file)).font(.caption2)}.frame(minHeight:44)}.buttonStyle(.bordered)
                    }
                    Text(model.message).font(.caption).foregroundStyle(.secondary)
                }.padding(16)
            }.navigationTitle(L("Коллекция","Library"))
            .toolbar{ToolbarItem(placement:.cancellationAction){Button(L("Готово","Done")){dismiss()}}}
            .confirmationDialog(L("Удалить только локальную копию?","Remove only this local copy?"),isPresented:$confirmRemove,titleVisibility:.visible){
                Button(L("Удалить копию","Remove copy"),role:.destructive){if let pendingRemove{model.removeCopy(pendingRemove);selected=nil};self.pendingRemove=nil}
                Button(L("Отмена","Cancel"),role:.cancel){pendingRemove=nil}
            }
             .task(id:selected){
                preview=nil;textPreview=nil
                guard let item,let data=try? model.repo.data(item) else{return}
                if item.kind == .image{preview=try? CaptureImages.image(data)}
                else if item.kind == .text,let text=String(data:data,encoding:.utf8){textPreview=String(text.prefix(4000))}
                else if item.kind == .document,let page=PDFDocument(data:data)?.page(at:0){
                    let im=page.thumbnail(of:CGSize(width:400,height:500),for:.mediaBox)
                    #if os(iOS)
                    preview=im.cgImage
                    #else
                    preview=im.cgImage(forProposedRect:nil,context:nil,hints:nil)
                    #endif
                }
            }
            .fileExporter(isPresented:$exporting,document:export,contentType:exportType,defaultFilename:exportName){result in
                export=CaptureExport();model.message=(try? result.get()) == nil ? L("Экспорт отменён.","Export canceled."):L("Копия экспортирована.","Copy exported.")
            }
        }
        .onAppear{model.reload()}.modifier(CapturePrivacyShield())
    }
    private func icon(_ k:CaptureKind)->String{switch k{case .image:"photo";case .video:"film";case .text:"doc.text";case .document:"doc"}}
    @ViewBuilder private func detail(_ record:CaptureItem)->some View {
        VStack(alignment:.leading,spacing:9) {
            Text(record.title).font(.headline)
            if let cg=preview {
                Image(decorative:cg,scale:1).resizable().scaledToFit().frame(maxHeight:230).accessibilityLabel(record.kind == .document ? L("Первая страница PDF","First PDF page"):L("Выбранный снимок","Selected image"))
                if record.kind == .document{Text(L("Предпросмотр первой страницы","First-page preview")).font(.caption)}
            } else if let textPreview,record.kind == .text {
                ScrollView{Text(textPreview).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}.frame(maxHeight:180)
                Text(L("Текст — до 4000 символов в предпросмотре","Text preview up to 4000 characters")).font(.caption)
            } else {
                Label(record.kind.rawValue.uppercased(),systemImage:icon(record.kind)).font(.headline)
                Text(L("Экспортируйте выбранный файл для просмотра.","Export the selected file to view it.")).font(.caption).foregroundStyle(.secondary)
            }
            if record.kind == .image {
                Button(L("Поворот копии на 90°","Rotate copy 90°")){if let copy=model.edit(record,rotate:true){selected=copy}}.buttonStyle(.bordered)
                Button(L("Обрезать копию по центру (80%)","Center crop copy (80%)")){if let copy=model.edit(record,rotate:false){selected=copy}}.buttonStyle(.bordered)
                Button(L("Распознать текст локально","Recognize text locally")){Task{await model.recognize(record)}}.buttonStyle(.bordered).disabled(model.busy)
                if model.busy{ProgressView()}
                if let text=record.ocr,!text.isEmpty{ScrollView{Text(text).font(.caption).textSelection(.enabled)}.frame(maxHeight:150)}
            }
            Button {if let data=try? model.repo.data(record){export=CaptureExport(data);exportType=record.kind.type;exportName="Capture."+record.kind.ext;exporting=true}} label:{Label(L("Экспорт копии","Export copy"),systemImage:"square.and.arrow.up").frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.borderedProminent)
            if let url=try? model.repo.itemURL(record){ShareLink(item:url){Label(L("Поделиться выбранной копией","Share selected copy"),systemImage:"square.and.arrow.up")}.buttonStyle(.bordered)}
            Button(role:.destructive){pendingRemove=record;confirmRemove=true}label:{Label(L("Удалить локальную копию","Remove local copy"),systemImage:"trash")}.buttonStyle(.bordered)
        }.padding(12).background(Color.white.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius:8))
    }
}
struct CaptureActionStyle:ButtonStyle {
    let primary:Bool
    func makeBody(configuration:Configuration)->some View {
        configuration.label
            .font(.system(.body,design:.monospaced).weight(.semibold))
            .foregroundStyle(primary ? Color.black:Color.white)
            .frame(maxWidth:.infinity,minHeight:52)
            .background(primary ? Color.white.opacity(configuration.isPressed ? 0.75:0.94):Color(white:configuration.isPressed ? 0.22:0.14))
            .overlay(Rectangle().stroke(.white.opacity(primary ? 0.85:0.40),lineWidth:1))
            .contentShape(Rectangle())
    }
}
struct CaptureHome:View {
    @StateObject private var model:CaptureModel
    init(model:CaptureModel?=nil){_model=StateObject(wrappedValue:model ?? CaptureModel())}
    @State private var screen:Screen?
    @State private var files=false
    @State private var chooseCapture=false
    @State private var chooseImport=false
    #if os(iOS)
    @State private var photo:PhotosPickerItem?
    @State private var photosVisible=false
    #endif
    enum Screen:String,Identifiable{case camera,video,library;var id:String{rawValue}}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18){
                Label("MACINTOSH / CAPTURE",systemImage:"camera.aperture").font(.system(.title2,design:.monospaced).weight(.bold))
                Text(L("Снимите, добавьте, найдите.","Capture, add, find.")).font(.headline)
                Button{chooseCapture=true}label:{Label(L("Камера","Capture"),systemImage:"camera.fill")}.buttonStyle(CaptureActionStyle(primary:true))
                Button{
                    #if os(iOS)
                    chooseImport=true
                    #else
                    files=true
                    #endif
                }label:{Label(L("Добавить","Import"),systemImage:"doc.badge.plus")}.buttonStyle(CaptureActionStyle(primary:false))
                Button{screen = .library}label:{Label(L("Моя коллекция","My library"),systemImage:"tray.full")}.buttonStyle(CaptureActionStyle(primary:false))
                Text(L("Только выбранные вами копии. Нет сканирования медиатеки или файлов. Распознавание текста — по отдельной кнопке.","Only chosen copies. No scanning your photo library or files. Text recognition requires its own button.")).font(.footnote).foregroundStyle(.secondary)
                Text(model.message).font(.caption)
            }.padding(20).frame(maxWidth:520)
        }.preferredColorScheme(.dark)
        .onAppear{model.reload()}
        .confirmationDialog(L("Что снять?","What to capture?"),isPresented:$chooseCapture,titleVisibility:.visible){
            Button(L("Снимок","Photo")){screen = .camera}
            Button(L("Видео","Video")){screen = .video}
            Button(L("Отмена","Cancel"),role:.cancel){}
        }
        #if os(iOS)
        .confirmationDialog(L("Что добавить?","What to import?"),isPresented:$chooseImport,titleVisibility:.visible){
            Button(L("Выбрать файл","Choose file")){files=true}
            Button(L("Выбрать фото","Choose photo")){photosVisible=true}
            Button(L("Отмена","Cancel"),role:.cancel){}
        }
        .photosPicker(isPresented:$photosVisible,selection:$photo,matching:.images)
        #endif
        .fileImporter(isPresented:$files,allowedContentTypes:[.image,.pdf,.plainText],allowsMultipleSelection:false){model.importFile($0)}
        .sheet(item:$screen){s in
            switch s{
            case .library:CaptureLibraryView(model:model)
            #if os(iOS)
            case .camera:StillCameraView(addCapture:{image in guard let data=image.jpegData(compressionQuality:0.85) else{return false};return model.add(data,kind:.image,title:L("Снимок","Photo"))})
            case .video:VideoCameraView(addCapture:{model.captureVideo($0)})
            #else
            case .camera,.video:MacCaptureSheet(model:model,video:s == .video)
            #endif
            }
        }
        #if os(iOS)
        .task(id:photo){guard let photo else{return};if let picked=try? await photo.loadTransferable(type:CapturePickedImage.self),!Task.isCancelled{_=model.add(picked.bytes,kind:.image,title:L("Выбранное фото","Selected photo"))}else if !Task.isCancelled{model.message=L("Фото не импортировано.","Photo not imported.")};if !Task.isCancelled{self.photo=nil}}
        #endif
    }
}
#if os(macOS)
struct MacCaptureSheet:View {
    @ObservedObject var model:CaptureModel
    @StateObject private var camera=CameraModel()
    let video:Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    var body:some View {
        VStack {
            CameraView(model:camera)
            Button(L("Закрыть","Close")){camera.stop();dismiss()}
        }.onAppear{camera.videoMode=video;camera.onPhoto={model.add($0,kind:.image,title:L("Снимок","Photo"))};camera.onVideo={model.captureVideo($0)}}
         .onDisappear{camera.stop()}
         .onReceive(NotificationCenter.default.publisher(for:NSApplication.willResignActiveNotification)){_ in camera.stop()}
         .onChange(of:phase){newPhase in if newPhase != .active{camera.stop()}}.modifier(CapturePrivacyShield())
    }
}
#endif
