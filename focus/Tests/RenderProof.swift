import SwiftUI
import AppKit
import CoreText
@main struct RenderProof{
 @MainActor static func main()throws{
    let source=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
    CTFontManagerRegisterFontsForURL(source.appendingPathComponent("Assets/GraphitePixelDisplay-Regular.ttf") as CFURL,.process,nil)
    let tmp=FileManager.default.temporaryDirectory.appendingPathComponent("FocusProof-"+UUID().uuidString,isDirectory:true)
    let suite="FocusProof-"+UUID().uuidString
    let prefs=UserDefaults(suiteName:suite)!
    defer{try? FileManager.default.removeItem(at:tmp);prefs.removePersistentDomain(forName:suite)}
    let disk=FocusDisk(directory:tmp)
    var book=FocusBook()
    let now=Date(timeIntervalSince1970:1000)
    let project=FocusDraft(kind:.project,title:"Design review",body:"Synthetic example")
    try book.save(project,now:now)
    let next=FocusDraft(kind:.task,title:"Draft the outline",body:"One concrete next action",projectID:project.id)
    try book.save(next,now:now);try book.chooseNext(next.id,now:now)
    try book.save(.init(kind:.task,title:"Review notes",projectID:project.id),now:now)
    try book.save(.init(kind:.note,title:"Meeting notes",body:"Synthetic note",projectID:project.id),now:now)
    try disk.writeBook(book)
    let store=FocusStore(disk:disk,now:now,useStandard:false)
    let icon=NSImage(contentsOf:source.appendingPathComponent("Assets/FocusIcon.png"))!
    let view=VStack(alignment:.leading,spacing:10){
       HStack{
           Image(nsImage:icon).resizable().interpolation(.none).frame(width:44,height:44)
           VStack(alignment:.leading){
               Text("MACINTOSH FOCUS / QA").font(.custom("GraphitePixelDisplay-Regular",size:21))
               Text("Native SwiftUI card illustration • synthetic values • not physical screenshots").font(.caption2).foregroundStyle(.secondary)
           }
       }
       HStack(alignment:.top,spacing:14){
          proof(store:store,l:.russian,compact:false).frame(width:310)
          proof(store:store,l:.english,compact:true).frame(width:235)
       }
       Text("Standalone Focus: next step • real timer • capture inbox. Projects, notes, archive and data transfer are secondary.").font(.caption).fixedSize(horizontal:false,vertical:true)
    }.padding(15).foregroundStyle(.white).background(.black).environment(\.colorScheme,.dark).defaultAppStorage(prefs)
    let r=ImageRenderer(content:view);r.scale=2
    let cg=r.cgImage!
    try NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
    print("Native proof \(cg.width)×\(cg.height), synthetic records only")
 }
 static func proof(store:FocusStore,l:FocusLanguage,compact:Bool)->some View{
    VStack(alignment:.leading,spacing:8){
       Text(compact ? "EN / COMPACT":"RU / IPHONE").font(.caption2.monospaced())
       Text("MACINTOSH FOCUS").font(.custom("GraphitePixelDisplay-Regular",size:compact ? 14:21)).fixedSize(horizontal:false,vertical:true)
       FocusCard(title:l.text("NEXT STEP","СЛЕДУЮЩИЙ ШАГ"),symbol:"arrow.right.circle"){
          Text(l.text("Draft the outline","Составить план")).font(.headline)
          Text(l.text("Design review","Дизайн проекта")).font(.caption).foregroundStyle(.secondary)
          FocusAction(title:l.text("Mark done","Готово"),icon:"checkmark.circle",action:{},primary:true)
          FocusAction(title:l.text("Change next step","Выбрать другой шаг"),icon:"arrow.right",action:{})
       }
       FocusTimerCard(store:store,l:l)
       FocusCard(title:l.text("INBOX","ВХОДЯЩИЕ"),symbol:"tray"){
          Text(l.text("1 unprocessed","Неразобранных: 1")).font(.caption)
          FocusAction(title:l.text("Capture task","Записать задачу"),icon:"plus",action:{},primary:true)
          FocusAction(title:l.text("Review inbox","Разобрать входящие"),icon:"tray.full",action:{})
       }
       FocusAction(title:l.text("More","Ещё"),icon:"square.grid.2x2",action:{})
    }.padding(10).overlay(Rectangle().stroke(.foreground.opacity(0.35)))
 }
}
