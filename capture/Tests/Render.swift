import SwiftUI
import AppKit
@main struct CapturePreview {
 @MainActor static func main()throws {
  let tmp=FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("capture-preview-"+UUID().uuidString)
  defer{try? FileManager.default.removeItem(at:tmp)}
  let repo=CaptureRepository(root:tmp)
  let vm=CaptureModel(repo:repo)
  let ctx=CGContext(data:nil,width:320,height:200,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.setFillColor(CGColor(gray:0.35,alpha:1));ctx.fill(CGRect(x:0,y:0,width:320,height:200));ctx.setFillColor(CGColor(gray:0.9,alpha:1));ctx.fill(CGRect(x:30,y:30,width:260,height:140))
  _=try repo.add(CaptureImages.png(ctx.makeImage()!),kind:.image,title:"Synthetic sample")
  _=try repo.add(Data("Synthetic fixture".utf8),kind:.text,title:"Synthetic note")
  vm.reload()
  let app=NSApplication.shared;app.setActivationPolicy(.accessory)
  let host=NSHostingController(rootView:CaptureHome(model:vm).frame(width:420,height:540).background(Color.black))
  host.sizingOptions=[]
  let window=NSWindow(contentRect:NSRect(x:0,y:0,width:420,height:540),styleMask:[.borderless],backing:.buffered,defer:false)
  window.isReleasedWhenClosed=false;window.contentViewController=host;window.setContentSize(NSSize(width:420,height:540))
  host.view.layoutSubtreeIfNeeded()
  guard let rep=host.view.bitmapImageRepForCachingDisplay(in:host.view.bounds),!window.isVisible else{fatalError("hidden render unavailable")}
  host.view.cacheDisplay(in:host.view.bounds,to:rep)
  guard let png=rep.representation(using:.png,properties:[:]) else{fatalError("render unavailable")}
  try png.write(to:URL(fileURLWithPath:"/tmp/Macintosh-Capture-Synthetic-Preview.png"))
  window.close()
  print("PASS native SwiftUI synthetic Home preview; no camera/perms/user data")
 }
}
