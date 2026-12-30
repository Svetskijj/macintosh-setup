import Foundation
import Darwin
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Vision
import PDFKit

enum CaptureKind:String,CaseIterable,Codable {case image,document,text,video
    var ext:String {switch self{case .image:"png";case .document:"pdf";case .text:"txt";case .video:"mov"}}
    var type:UTType {switch self{case .image:.png;case .document:.pdf;case .text:.plainText;case .video:.quickTimeMovie}}
    var limit:Int {switch self{case .text:1_048_576;case .image,.document:25*1024*1024;case .video:100*1024*1024}}
}
enum CapturePermission {case authorized,notDetermined,denied}
enum CapturePermitDecision:Equatable {case requestCamera,requestMicrophone,denied,start}
enum CapturePermit {
    // Must be called from an explicit Record action. A permission callback never records.
    static func video(camera:CapturePermission,microphone:CapturePermission,wantsAudio:Bool,explicitRecord:Bool)->CapturePermitDecision {
        guard explicitRecord else{return .denied}
        switch camera{case .notDetermined:return .requestCamera;case .denied:return .denied;case .authorized:break}
        if wantsAudio {switch microphone{case .notDetermined:return .requestMicrophone;case .denied:return .denied;case .authorized:break}}
        return .start
    }
}
enum CaptureError:Error {case invalid,oversize,unsafe,full,missing,corrupt}
#if os(iOS)
enum CaptureFileProtection {
    static func complete(_ attributes:[FileAttributeKey:Any])->Bool {
        if let value=attributes[.protectionKey] as? FileProtectionType{return value == .complete}
        if let value=attributes[.protectionKey] as? String{return value==FileProtectionType.complete.rawValue}
        return false
    }
}
#endif

struct CaptureItem:Codable,Identifiable,Equatable {
    let id:UUID
    let kind:CaptureKind
    let title:String
    let created:Date
    let bytes:Int
    var ocr:String?
    var filename:String {id.uuidString+"."+kind.ext}
}
struct CaptureIndex:Codable {let schemaVersion:Int;var items:[CaptureItem]
    static let fresh=CaptureIndex(schemaVersion:1,items:[])
    static let maxItems=80,maxTotal=250*1024*1024,maxIndex=1_048_576,maxOCR=16_000
    func validate()throws {
        guard schemaVersion==1,items.count<=Self.maxItems,Set(items.map(\.id)).count==items.count else{throw CaptureError.corrupt}
        var total=0
        for item in items {
            guard item.bytes>0,item.bytes<=item.kind.limit,item.title.count<=120,!item.title.isEmpty,
                  item.title.unicodeScalars.allSatisfy({!CharacterSet.controlCharacters.contains($0)}),
                  (item.ocr?.count ?? 0)<=Self.maxOCR,item.ocr==nil || item.kind == .image else{throw CaptureError.corrupt}
            total+=item.bytes
        }
        guard total<=Self.maxTotal else{throw CaptureError.full}
    }
    func matching(_ q:String)->[CaptureItem] {let clean=q.trimmingCharacters(in:.whitespacesAndNewlines);return items.filter{clean.isEmpty || $0.title.localizedCaseInsensitiveContains(clean) || ($0.ocr?.localizedCaseInsensitiveContains(clean) ?? false)}.sorted{$0.created>$1.created}}
}
enum CaptureImages {
    static func image(_ data:Data)throws->CGImage {
        guard data.count>0,data.count<=CaptureKind.image.limit,let source=CGImageSourceCreateWithData(data as CFData,nil),
              CGImageSourceGetCount(source)==1,
              let thumbnail=CGImageSourceCreateThumbnailAtIndex(source,0,[
               kCGImageSourceCreateThumbnailFromImageAlways:true,
               kCGImageSourceCreateThumbnailWithTransform:true,
               kCGImageSourceThumbnailMaxPixelSize:2048
              ] as CFDictionary) else {throw CaptureError.invalid}
        guard thumbnail.width>0,thumbnail.height>0,thumbnail.width<=2048,thumbnail.height<=2048 else{throw CaptureError.invalid}
        return thumbnail
    }
    /// Re-encode pixels only; no source metadata is copied.
    static func png(_ image:CGImage)throws->Data {
        let data=NSMutableData()
        guard let dest=CGImageDestinationCreateWithData(data,UTType.png.identifier as CFString,1,nil) else{throw CaptureError.invalid}
        CGImageDestinationAddImage(dest,image,nil)
        guard CGImageDestinationFinalize(dest),data.length<=CaptureKind.image.limit else{throw CaptureError.oversize}
        return data as Data
    }
    static func normalize(_ data:Data)throws->Data{try png(image(data))}
    static func rotate(_ data:Data)throws->Data {
        let image=try image(data)
        guard let ctx=CGContext(data:nil,width:image.height,height:image.width,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{throw CaptureError.invalid}
        ctx.translateBy(x:CGFloat(image.height),y:0);ctx.rotate(by:.pi/2)
        ctx.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height))
        guard let result=ctx.makeImage() else{throw CaptureError.invalid}
        return try png(result)
    }
    static func centerCrop(_ data:Data)throws->Data {
        let image=try image(data)
        let w=max(1,Int(Double(image.width)*0.8)),h=max(1,Int(Double(image.height)*0.8))
        guard let cut=image.cropping(to:CGRect(x:(image.width-w)/2,y:(image.height-h)/2,width:w,height:h)) else{throw CaptureError.invalid}
        return try png(cut)
    }
    /// Explicit local Vision recognition on a normalized selected image only.
    static func recognize(_ data:Data)throws->String {
        let cg=try image(data);let r=VNRecognizeTextRequest()
        r.recognitionLevel = .accurate
        let available=try r.supportedRecognitionLanguages()
        let chosen=["ru-RU","en-US"].filter{available.contains($0)}
        if !chosen.isEmpty{r.recognitionLanguages=chosen}
        try VNImageRequestHandler(cgImage:cg,options:[:]).perform([r])
        let text=(r.results ?? []).compactMap{$0.topCandidates(1).first?.string}.joined(separator:"\n")
        return String(text.prefix(CaptureIndex.maxOCR))
    }
}
/// Repository touches only its own root and fixed generated paths. No discovery,
/// Photos enumeration, security-scoped bookmark persistence, or network.
final class CaptureRepository {
    private let root:URL
    private let fm=FileManager.default
    private var indexURL:URL{root.appendingPathComponent("index.json")}
    init(root:URL){self.root=root.standardizedFileURL}
    private func checked(_ url:URL,regular:Bool=true)throws {
        guard url.standardizedFileURL.path==url.resolvingSymlinksInPath().standardizedFileURL.path else{throw CaptureError.unsafe}
        let v=try url.resourceValues(forKeys:[.isRegularFileKey,.isDirectoryKey,.isSymbolicLinkKey])
        guard v.isSymbolicLink != true,regular ? v.isRegularFile==true:v.isDirectory==true else{throw CaptureError.unsafe}
    }
    private func checkRoot(create:Bool)throws {
        if create && !fm.fileExists(atPath:root.path) {
            var parent=root.deletingLastPathComponent()
            while !fm.fileExists(atPath:parent.path),parent.path != "/" {parent=parent.deletingLastPathComponent()}
            try checked(parent,regular:false)
            try fm.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        }
        guard fm.fileExists(atPath:root.path) else{return}
        try checked(root,regular:false)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:root.path)
        let attrs=try fm.attributesOfItem(atPath:root.path)
        guard (attrs[.posixPermissions] as? NSNumber)?.intValue==0o700 else{throw CaptureError.unsafe}
        #if os(iOS)
        try fm.setAttributes([.protectionKey:FileProtectionType.complete],ofItemAtPath:root.path)
        guard CaptureFileProtection.complete(try fm.attributesOfItem(atPath:root.path)) else{throw CaptureError.unsafe}
        var u=root;var values=URLResourceValues();values.isExcludedFromBackup=true;try u.setResourceValues(values)
        guard try u.resourceValues(forKeys:[.isExcludedFromBackupKey]).isExcludedFromBackup==true else{throw CaptureError.unsafe}
        #endif
    }
    func load()throws->CaptureIndex {
        try checkRoot(create:false)
        guard fm.fileExists(atPath:indexURL.path) else{return .fresh}
        try checked(indexURL);let data=try Self.readBounded(indexURL,max:CaptureIndex.maxIndex)
        let index=try JSONDecoder().decode(CaptureIndex.self,from:data);try index.validate();return index
    }
    static func readBounded(_ url:URL,max:Int)throws->Data {
        // Open exact selected path, never follow final symlink or block on special files.
        let fd=url.path.withCString{Darwin.open($0,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)}
        guard fd>=0 else{throw CaptureError.unsafe};defer{Darwin.close(fd)}
        var before=stat();guard fstat(fd,&before)==0,(before.st_mode&S_IFMT)==S_IFREG,before.st_size>0,before.st_size<=max else{throw CaptureError.unsafe}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:false)
        let bytes=try handle.read(upToCount:max+1) ?? Data()
        var after=stat()
        guard fstat(fd,&after)==0,before.st_dev==after.st_dev,before.st_ino==after.st_ino,before.st_size==after.st_size,bytes.count==Int(before.st_size),bytes.count<=max else{throw CaptureError.oversize}
        return bytes
    }
    private var protectedWriteOptions:Data.WritingOptions {
        #if os(iOS)
        [.withoutOverwriting,.completeFileProtection]
        #else
        [.withoutOverwriting]
        #endif
    }
    private func writeIndex(_ index:CaptureIndex)throws {
        try index.validate();try checkRoot(create:true)
        if fm.fileExists(atPath:indexURL.path){try checked(indexURL)}
        let data=try JSONEncoder().encode(index);guard data.count<=CaptureIndex.maxIndex else{throw CaptureError.oversize}
        let temp=root.appendingPathComponent("index-"+UUID().uuidString+".tmp")
        var created=false
        do{
            try data.write(to:temp,options:protectedWriteOptions);created=true
            try protect(temp)
            // Atomic rename in private root only after permissions/protection.
            guard temp.path.withCString({a in indexURL.path.withCString{b in Darwin.rename(a,b)}})==0 else{throw CaptureError.unsafe}
        }catch{if created,(try? checked(temp)) != nil{try? fm.removeItem(at:temp)};throw error}
    }
    private func protect(_ url:URL)throws {
        try checked(url)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
        guard (try fm.attributesOfItem(atPath:url.path)[.posixPermissions] as? NSNumber)?.intValue==0o600 else{throw CaptureError.unsafe}
        #if os(iOS)
        try fm.setAttributes([.protectionKey:FileProtectionType.complete],ofItemAtPath:url.path)
        guard CaptureFileProtection.complete(try fm.attributesOfItem(atPath:url.path)) else{throw CaptureError.unsafe}
        #endif
    }
    func itemURL(_ item:CaptureItem)throws->URL {
        let index=try load();guard index.items.contains(where:{$0.id==item.id && $0.kind==item.kind}) else{throw CaptureError.missing}
        let url=root.appendingPathComponent(item.filename);try checked(url)
        guard (try url.resourceValues(forKeys:[.fileSizeKey])).fileSize==item.bytes else{throw CaptureError.corrupt}
        return url
    }
    func data(_ item:CaptureItem)throws->Data {try Self.readBounded(itemURL(item),max:item.kind.limit)}
    func add(_ bytes:Data,kind:CaptureKind,title:String,now:Date=Date(),generatedVideo:Bool=false)throws->CaptureItem {
        guard !bytes.isEmpty,bytes.count<=kind.limit else{throw CaptureError.oversize}
        let payload:Data
        switch kind {
        case .image:payload=try CaptureImages.normalize(bytes)
        case .document:
            guard let doc=PDFDocument(data:bytes),doc.pageCount>0,doc.pageCount<=50,!doc.isLocked else{throw CaptureError.invalid};payload=bytes
        case .text:guard String(data:bytes,encoding:.utf8) != nil else{throw CaptureError.invalid};payload=bytes
        case .video:guard generatedVideo else{throw CaptureError.invalid};payload=bytes
        }
        let clean=String(title.unicodeScalars.filter{!CharacterSet.controlCharacters.contains($0)}).trimmingCharacters(in:.whitespacesAndNewlines)
        let item=CaptureItem(id:UUID(),kind:kind,title:String((clean.isEmpty ? kind.rawValue:clean).prefix(120)),created:now,bytes:payload.count,ocr:nil)
        var index=try load();index.items.append(item);try index.validate();try checkRoot(create:true)
        let url=root.appendingPathComponent(item.filename)
        guard !fm.fileExists(atPath:url.path) else{throw CaptureError.unsafe}
        var created=false
        do{try payload.write(to:url,options:protectedWriteOptions);created=true;try protect(url);try writeIndex(index)}
        catch{if created,(try? checked(url)) != nil{try? fm.removeItem(at:url)};throw error}
        return item
    }
    func removeCopy(_ item:CaptureItem)throws {
        var index=try load()
        guard let i=index.items.firstIndex(where:{$0.id==item.id}) else{throw CaptureError.missing}
        let source=try itemURL(item);let tomb=root.appendingPathComponent("remove-"+UUID().uuidString+".tmp")
        try fm.moveItem(at:source,to:tomb)
        index.items.remove(at:i)
        do{try writeIndex(index)}catch{try? fm.moveItem(at:tomb,to:source);throw error}
        try checked(tomb);try fm.removeItem(at:tomb)
    }
    func setOCR(_ t:String,item:CaptureItem)throws {
        var index=try load();guard item.kind == .image,t.count<=CaptureIndex.maxOCR,let i=index.items.firstIndex(where:{$0.id==item.id}) else{throw CaptureError.invalid}
        index.items[i].ocr=t;try writeIndex(index)
    }
}
