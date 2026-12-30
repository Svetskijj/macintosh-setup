import AppKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
struct PhotoRecord:Codable,Identifiable,Equatable {
    let id:UUID
    var name:String
    var album:String=""
    var favorite=false
    var turns=0
    var square=false
    var fileName:String{id.uuidString+".image"}
    mutating func rotate(){turns=(turns+1)%4}
}
enum ImageTools {
    static func thumbnail(_ url:URL,max:Int)->CGImage? {
        guard let source=CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
              let props=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w=props[kCGImagePropertyPixelWidth] as? Int,let h=props[kCGImagePropertyPixelHeight] as? Int,w>0,h>0,Double(w)*Double(h)<=120_000_000 else{return nil}
        return CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:max,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceShouldCacheImmediately:true] as CFDictionary)
    }
    static func transformed(_ image:CGImage,turns:Int,square:Bool)->CGImage? {
        let turns=((turns%4)+4)%4
        let rotated=turns%2==1
        let w=rotated ? image.height:image.width,h=rotated ? image.width:image.height
        guard let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return nil}
        ctx.translateBy(x:CGFloat(w)/2,y:CGFloat(h)/2)
        ctx.rotate(by:-CGFloat(turns) * .pi/2)
        ctx.draw(image,in:CGRect(x:-CGFloat(image.width)/2,y:-CGFloat(image.height)/2,width:CGFloat(image.width),height:CGFloat(image.height)))
        guard let rotatedImage=ctx.makeImage() else{return nil}
        guard square else{return rotatedImage}
        let length=min(w,h);return rotatedImage.cropping(to:CGRect(x:(w-length)/2,y:(h-length)/2,width:length,height:length))
    }
    static func png(_ image:CGImage)->Data? {
        let data=NSMutableData()
        guard let dest=CGImageDestinationCreateWithData(data,UTType.png.identifier as CFString,1,nil) else{return nil}
        CGImageDestinationAddImage(dest,image,nil)
        return CGImageDestinationFinalize(dest) ? data as Data:nil
    }
}
final class Gallery:ObservableObject {
    @Published private(set) var records:[PhotoRecord]=[]
    @Published var selected:UUID?
    @Published var onlyFavorites=false
    @Published var albumFilter=""
    @Published var message="Импортируйте выбранные изображения"
    @Published var busy=false
    @Published var preview:NSImage?
    private let folder:URL?
    private var generation=0
    init(folder:URL?){
        self.folder=folder
        guard let folder else{return}
        let url=folder.appendingPathComponent("gallery.json")
        if let info=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),info.isRegularFile==true,info.isSymbolicLink != true,(info.fileSize ?? Int.max)<=2_000_000,
           let data=try? Data(contentsOf:url),let saved=try? JSONDecoder().decode([PhotoRecord].self,from:data){records=Array(saved.prefix(500))}
    }
    var filtered:[PhotoRecord]{records.filter{(!onlyFavorites || $0.favorite) && (albumFilter.isEmpty || $0.album==albumFilter)}}
    var current:PhotoRecord?{records.first{$0.id==selected}}
    var albums:[String]{Array(Set(records.map(\.album).filter{!$0.isEmpty})).sorted()}
    func saveManifest(){
        guard let folder else{return}
        do{try JSONEncoder().encode(records).write(to:folder.appendingPathComponent("gallery.json"),options:.atomic)}catch{message="Не удалось сохранить каталог"}
    }
    func chooseImport(){
        guard !busy,let folder,records.count<500 else{return}
        let picker=NSOpenPanel();picker.canChooseFiles=true;picker.canChooseDirectories=false;picker.allowsMultipleSelection=true;picker.allowedContentTypes=[.image]
        picker.title="Выберите изображения для собственной галереи"
        guard picker.runModal() == .OK else{return}
        let urls=Array(picker.urls.prefix(min(30,500-records.count)))
        busy=true
        DispatchQueue.global(qos:.utility).async{
            var incoming:[PhotoRecord]=[]
            var remainingBytes=Int64(250_000_000)
            do{
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                for url in urls{
                    let scoped=url.startAccessingSecurityScopedResource()
                    defer{if scoped{url.stopAccessingSecurityScopedResource()}}
                    guard let info=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),info.isRegularFile==true,info.isSymbolicLink != true,
                          let size=info.fileSize,size>0,size<=100_000_000,Int64(size)<=remainingBytes,ImageTools.thumbnail(url,max:160) != nil else{continue}
                    let record=PhotoRecord(id:UUID(),name:String(url.lastPathComponent.prefix(180)))
                    try FileManager.default.copyItem(at:url,to:folder.appendingPathComponent(record.fileName))
                    incoming.append(record);remainingBytes-=Int64(size)
                }
            }catch{}
            DispatchQueue.main.async{self.records += incoming;self.busy=false;self.message="Импортировано: \(incoming.count) из \(urls.count). Оригиналы не изменены.";self.saveManifest()}
        }
    }
    func choose(_ record:PhotoRecord){selected=record.id;refreshPreview()}
    func refreshPreview(){
        generation+=1;let token=generation
        guard let item=current,let folder else{preview=nil;return}
        let url=folder.appendingPathComponent(item.fileName)
        DispatchQueue.global(qos:.utility).async{
            let image=ImageTools.thumbnail(url,max:900).flatMap{ImageTools.transformed($0,turns:item.turns,square:item.square)}
            DispatchQueue.main.async{guard self.generation==token else{return};self.preview=image.map{NSImage(cgImage:$0,size:NSSize(width:$0.width,height:$0.height))}}
        }
    }
    func edit(_ change:(inout PhotoRecord)->Void){
        guard let index=records.firstIndex(where:{$0.id==selected}) else{return}
        change(&records[index]);saveManifest();refreshPreview()
    }
    func export(){
        guard !busy,let item=current,let folder else{return}
        let picker=NSSavePanel();picker.allowedContentTypes=[.png];picker.nameFieldStringValue="Macintosh-copy.png"
        guard picker.runModal() == .OK,let destination=picker.url else{return}
        busy=true
        let url=folder.appendingPathComponent(item.fileName)
        DispatchQueue.global(qos:.utility).async{
            let success:Bool
            if let image=ImageTools.thumbnail(url,max:4096),let transformed=ImageTools.transformed(image,turns:item.turns,square:item.square),let data=ImageTools.png(transformed){
                do{try data.write(to:destination,options:.atomic);success=true}catch{success=false}
            }else{success=false}
            DispatchQueue.main.async{self.busy=false;self.message=success ? "Копия PNG сохранена; оригиналы не изменены.":"Экспорт не удался."}
        }
    }
}
let graphite=Color(red:0.11,green:0.12,blue:0.13), slate=Color(red:0.19,green:0.20,blue:0.21),paper=Color(red:0.89,green:0.90,blue:0.87)
struct GalleryView:View {
    @ObservedObject var model:Gallery
    @State var albumDraft=""
    var body:some View {
        VStack(spacing:10){
            HStack{Image(systemName:"photo.on.rectangle");Text("MACINTOSH PHOTOS").font(.system(.headline,design:.monospaced));Spacer();Button("Импорт"){model.chooseImport()}.disabled(model.busy)}
            HStack{Toggle("Избранное",isOn:$model.onlyFavorites);Picker("Альбом",selection:$model.albumFilter){Text("Все").tag("");ForEach(model.albums,id:\.self){Text($0).tag($0)}}}
            HStack(alignment:.top,spacing:10){
                ScrollView{VStack(alignment:.leading,spacing:5){ForEach(model.filtered){record in Button{model.choose(record);albumDraft=record.album}label:{HStack{Image(systemName:record.favorite ? "heart.fill":"photo");Text(record.name).lineLimit(1);Spacer()}.padding(8).background(model.selected==record.id ? paper.opacity(0.18):slate)}.buttonStyle(.plain)}}}.frame(width:170)
                VStack(spacing:8){
                    ZStack{Rectangle().fill(Color.black);if let preview=model.preview{Image(nsImage:preview).resizable().scaledToFit()}else{VStack{Image(systemName:"photo").font(.system(size:44));Text("Выберите изображение").font(.caption)}}}.frame(minHeight:210)
                    if let current=model.current{
                        HStack{
                            Button(current.favorite ? "♥":"♡"){model.edit{$0.favorite.toggle()}}
                            Button("Повернуть"){model.edit{$0.rotate()}}
                            Button(current.square ? "Весь кадр":"Квадрат"){model.edit{$0.square.toggle()}}
                            Button("Экспорт PNG"){model.export()}.disabled(model.busy)
                        }.controlSize(.small)
                        HStack{TextField("Альбом",text:$albumDraft);Button("Сохранить"){model.edit{$0.album=String(albumDraft.trimmingCharacters(in:.whitespacesAndNewlines).prefix(80))}}}
                    }
                }
            }
            Text(model.message).font(.caption).frame(maxWidth:.infinity,alignment:.leading)
            Text("Своя галерея · только выбранные файлы · экспорт PNG до 4096 px · исходники не редактируются").font(.caption2)
        }.padding(16).foregroundStyle(paper).background(graphite).preferredColorScheme(.dark).frame(minWidth:600,minHeight:430)
    }
}
final class Delegate:NSObject,NSApplicationDelegate{
    let model=Gallery(folder:FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first?.appendingPathComponent("Macintosh Photos",isDirectory:true))
    var window:NSWindow?
    func applicationDidFinishLaunching(_ note:Notification){
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:690,height:480),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        w.title="Macintosh Photos";w.contentView=NSHostingView(rootView:GalleryView(model:model));w.center();w.orderFront(nil);window=w
        let menu=NSMenu();let item=NSMenuItem();menu.addItem(item);let sub=NSMenu();sub.addItem(withTitle:"Завершить Macintosh Photos",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q");item.submenu=sub;NSApp.mainMenu=menu
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
}
if CommandLine.arguments.contains("--self-test"){
    guard let ctx=CGContext(data:nil,width:12,height:8,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{exit(1)}
    ctx.setFillColor(NSColor.gray.cgColor);ctx.fill(CGRect(x:0,y:0,width:12,height:8))
    guard let image=ctx.makeImage(),let rotated=ImageTools.transformed(image,turns:1,square:false),rotated.width==8,rotated.height==12,
          let crop=ImageTools.transformed(image,turns:0,square:true),crop.width==8,crop.height==8,ImageTools.png(crop) != nil else{exit(1)}
    _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
    let model=Gallery(folder:nil);model.preview=NSImage(cgImage:image,size:NSSize(width:12,height:8))
    let host=NSHostingController(rootView:GalleryView(model:model));host.sizingOptions=[]
    let panel=NSWindow(contentRect:NSRect(x:0,y:0,width:690,height:480),styleMask:[.borderless],backing:.buffered,defer:false);panel.isReleasedWhenClosed=false;panel.contentViewController=host;panel.setContentSize(NSSize(width:690,height:480));host.view.layoutSubtreeIfNeeded()
    guard let rep=host.view.bitmapImageRepForCachingDisplay(in:host.view.bounds),!panel.isVisible else{exit(1)}
    host.view.cacheDisplay(in:host.view.bounds,to:rep);panel.close()
    print("PASS: synthetic generated image rotation/crop/PNG and hidden gallery render; no file picker, photo library, personal media or import.")
    exit(0)
}
let app=NSApplication.shared;let delegate=Delegate();app.delegate=delegate;app.setActivationPolicy(.regular);app.run()
