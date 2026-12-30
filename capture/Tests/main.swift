import Foundation
import CoreGraphics
import CoreText
func check(_ value:Bool,_ message:String="check"){precondition(value,message)}
func reject(_ f:()throws->Void){do{try f();fatalError("accepted invalid")}catch{}}
let temp=FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("capture-synth-"+UUID().uuidString)
defer{try? FileManager.default.removeItem(at:temp)}
let root=temp.appendingPathComponent("Own")
let repo=CaptureRepository(root:root)
check(try repo.load().items.isEmpty)
let space=CGColorSpaceCreateDeviceRGB()
let ctx=CGContext(data:nil,width:640,height:320,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.setFillColor(CGColor(gray:1,alpha:1));ctx.fill(CGRect(x:0,y:0,width:640,height:320))
let text=NSAttributedString(string:"HELLO CAPTURE",attributes:[NSAttributedString.Key(kCTFontAttributeName as String):CTFontCreateWithName("Helvetica-Bold" as CFString,58,nil),NSAttributedString.Key(kCTForegroundColorAttributeName as String):CGColor(gray:0,alpha:1)])
ctx.textPosition=CGPoint(x:25,y:150);CTLineDraw(CTLineCreateWithAttributedString(text),ctx)
let png=try CaptureImages.png(ctx.makeImage()!)
let item=try repo.add(png,kind:.image,title:"Synthetic sample",now:Date(timeIntervalSince1970:1))
let source=try repo.data(item)
let rotated=try CaptureImages.image(CaptureImages.rotate(source));precondition(rotated.width==320 && rotated.height==640)
let cropped=try CaptureImages.image(CaptureImages.centerCrop(source));precondition(cropped.width==512 && cropped.height==256)
let ocr=try CaptureImages.recognize(source);precondition(ocr.uppercased().contains("CAPTURE"),"synthetic OCR")
try repo.setOCR(ocr,item:item);check(try repo.load().matching("CAPTURE").count==1)
let plain=try repo.add(Data("synthetic text".utf8),kind:.text,title:"Text")
check(try repo.data(plain)==Data("synthetic text".utf8))
reject{_=try repo.add(Data([255]),kind:.text,title:"Invalid")}
reject{_=try repo.add(Data([1,2]),kind:.document,title:"Invalid")}
reject{_=try repo.add(Data([1,2]),kind:.video,title:"External video")}
reject{_=try repo.add(Data(repeating:1,count:CaptureKind.text.limit+1),kind:.text,title:"Too large")}
let unrelated=temp.appendingPathComponent("unrelated.txt");try Data("untouched".utf8).write(to:unrelated)
check(try repo.load().items.count==2)
let link=root.appendingPathComponent("external");try FileManager.default.createSymbolicLink(at:link,withDestinationURL:unrelated)
reject{_=try CaptureRepository.readBounded(link,max:100)}
check(try Data(contentsOf:unrelated)==Data("untouched".utf8))
let pdfData=NSMutableData()
var media=CGRect(x:0,y:0,width:300,height:200)
let consumer=CGDataConsumer(data:pdfData as CFMutableData)!
let pdf=CGContext(consumer:consumer,mediaBox:&media,nil)!
pdf.beginPDFPage(nil);pdf.setFillColor(CGColor(gray:0.5,alpha:1));pdf.fill(media);pdf.endPDFPage();pdf.closePDF()
let doc=try repo.add(pdfData as Data,kind:.document,title:"Synthetic PDF")
check(try repo.data(doc)==pdfData as Data)
try repo.removeCopy(plain)
check(try repo.load().items.allSatisfy{$0.id != plain.id})
reject{_=try repo.data(plain)}
check(try Data(contentsOf:unrelated)==Data("untouched".utf8))
precondition(CapturePermit.video(camera:.authorized,microphone:.authorized,wantsAudio:true,explicitRecord:false) == .denied)
precondition(CapturePermit.video(camera:.denied,microphone:.authorized,wantsAudio:true,explicitRecord:true) == .denied)
precondition(CapturePermit.video(camera:.notDetermined,microphone:.authorized,wantsAudio:true,explicitRecord:true) == .requestCamera)
precondition(CapturePermit.video(camera:.authorized,microphone:.notDetermined,wantsAudio:true,explicitRecord:true) == .requestMicrophone)
precondition(CapturePermit.video(camera:.authorized,microphone:.denied,wantsAudio:true,explicitRecord:true) == .denied)
precondition(CapturePermit.video(camera:.authorized,microphone:.denied,wantsAudio:false,explicitRecord:true) == .start)
print("PASS selected synthetic PDF, own confirmed-copy deletion, camera/mic denied/explicit-only policy (no actual permission request)")
print("PASS synthetic image normalization/rotate/crop/OCR, bounded local index/search/text export, invalid/oversize/foreign video/symlink rejection; no user data or camera")
