import SwiftUI
import Foundation
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

struct CheckIn: Codable, Identifiable, Equatable {
    var id = UUID()
    var time = Date()
    var mood: Int
    var anxiety: Int?
    var energy: Int?
    var wellbeing: Int?
    var symptoms: [String] = []
    var note: String = ""
}
struct Journal: Codable, Equatable {
    var version = 2
    var checkIns: [CheckIn] = []
}
let moodNames = ["Очень тяжело", "Тяжело", "Нейтрально", "Хорошо", "Очень хорошо"]
let symptomNames = ["Стресс","Усталость","Напряжение","Дискомфорт","Другое"]

// Fresh, independent public schema: reject unknown fields rather than altering older records.
struct JournalSchema {
    static let knownRoot:Set<String> = ["version","checkIns"]
    static let knownEntry:Set<String> = ["id","time","mood","anxiety","energy","wellbeing","symptoms","note"]
    static func validate(_ j:Journal)throws{
        guard j.version==2,j.checkIns.allSatisfy({ entry in
            (0...4).contains(entry.mood) && [entry.anxiety,entry.energy,entry.wellbeing].allSatisfy{v in v.map{ (0...4).contains($0) } ?? true}
        }) else{throw CocoaError(.fileReadCorruptFile)}
    }
    static func decode(_ data:Data)throws->Journal{
        guard let root=try JSONSerialization.jsonObject(with:data) as? [String:Any],
            Set(root.keys)==knownRoot,let version=root["version"] as? Int,version==2,
            let entries=root["checkIns"] as? [[String:Any]],
            entries.allSatisfy({Set($0.keys).isSubset(of:knownEntry)}) else{throw CocoaError(.fileReadCorruptFile)}
        let decoded=try JSONDecoder().decode(Journal.self,from:data)
        try validate(decoded)
        return decoded
    }
    static func checkedFile(_ file:URL)throws{
        let folder=file.deletingLastPathComponent().standardizedFileURL
        let canonical=file.standardizedFileURL
        guard canonical.lastPathComponent=="journal.json",
              canonical.resolvingSymlinksInPath().path==canonical.path,
              folder.resolvingSymlinksInPath().path==folder.path,
              let f=try? canonical.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]),
              f.isRegularFile==true,f.isSymbolicLink != true,
              let d=try? folder.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]),
              d.isDirectory==true,d.isSymbolicLink != true else {throw CocoaError(.fileReadNoPermission)}
    }
    static func write(_ data:Data,to file:URL)throws {
        #if os(iOS) || os(watchOS)
        try data.write(to:file,options:[.atomic,.completeFileProtection])
        #else
        try data.write(to:file,options:.atomic)
        #endif
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
    }
    static func readFile(_ file:URL)throws->Journal{
        try checkedFile(file)
        return try decode(Data(contentsOf:file))
    }
}
final class JournalStore: ObservableObject {
    @Published private(set) var journal = Journal()
    @Published var error: String? = nil
    private(set) var folder: URL
    private let file: URL
    private var blocked = false
    let demo: Bool
    init(folder override: URL? = nil, demo:Bool = false) {
        self.demo = demo
        let base = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first
        folder = override ?? (base ?? FileManager.default.temporaryDirectory).appendingPathComponent("MacintoshHealth.LocalJournalV2",isDirectory:true)
        file=folder.appendingPathComponent("journal.json",isDirectory:false)
        // If a valid private location cannot be found, block persistence instead of falling back to temporary storage.
        if override == nil && base == nil { error="Не удалось определить приватную папку."; blocked=true; return }
        do {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:folder.path)
            #if os(iOS) || os(watchOS)
            var directory=folder; var props=URLResourceValues()
            props.isExcludedFromBackup=true
            try directory.setResourceValues(props)
            #endif
            if FileManager.default.fileExists(atPath:file.path) {
                journal = try JournalSchema.readFile(file)
                try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
            }
        } catch {blocked=true;self.error="Не удалось открыть журнал. Данные не перезаписываются. Проверьте доступ к локальному хранилищу."}
    }
    private func persist(_ next: Journal)->Bool {
        guard !blocked else{ return false }
        do {
            try JournalSchema.validate(next)
            let enc=JSONEncoder();enc.outputFormatting=[.sortedKeys]
            let data=try enc.encode(next)
            try JournalSchema.write(data,to:file)
            journal=next;error=nil;return true
        } catch {self.error="Не удалось сохранить. Проверьте локальное хранилище.";return false}
    }
    @discardableResult func add(_ entry:CheckIn)->Bool {
        guard (0...4).contains(entry.mood),[entry.anxiety,entry.energy,entry.wellbeing].allSatisfy({ $0.map{(0...4).contains($0)} ?? true }) else{return false}
        var next=journal;next.checkIns.append(entry);return persist(next)
    }
    @discardableResult func remove(id:UUID)->Bool {
        var next=journal;next.checkIns.removeAll{$0.id==id};return persist(next)
    }
    @discardableResult func clear()->Bool {
        do{
            if FileManager.default.fileExists(atPath:file.path){try FileManager.default.removeItem(at:file)}
            journal=Journal();error=nil;blocked=false;return true
        }catch{self.error="Не удалось удалить журнал.";return false}
    }
    func exportData() throws -> Data {
        guard !blocked else{throw CocoaError(.fileReadNoPermission)}
        let e=JSONEncoder();e.outputFormatting=[.prettyPrinted,.sortedKeys];e.dateEncodingStrategy = .iso8601
        return try e.encode(journal)
    }
}
#if !os(watchOS)
struct JournalDocument:FileDocument {
    static var readableContentTypes:[UTType]{[.json]}
    var data=Data()
    init(data:Data=Data()){self.data=data}
    init(configuration:ReadConfiguration)throws{data=configuration.file.regularFileContents ?? Data()}
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper{FileWrapper(regularFileWithContents:data)}
}
#endif

struct GraphiteTheme {
    static let canvas=Color(white:0.66)
    static let paper=Color(white:0.91)
    static let ink=Color(white:0.07)
    static let dim=Color(white:0.38)
}
struct RetroPanel<Content:View>:View {
    let title:String
    @ViewBuilder var content:Content
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:5){Rectangle().stroke(GraphiteTheme.ink,lineWidth:1).frame(width:9,height:9)
                Text(title).font(.system(size:11,weight:.bold,design:.monospaced))
                Spacer(minLength:4)
                VStack(spacing:2){ForEach(0..<3){_ in Rectangle().fill(GraphiteTheme.ink).frame(height:1)}}.frame(width:28)
            }.padding(7).background(Color(white:0.80))
            Rectangle().fill(GraphiteTheme.ink).frame(height:1)
            content.padding(10)
        }.background(Rectangle().fill(GraphiteTheme.paper).shadow(color:GraphiteTheme.ink.opacity(0.65),radius:0,x:2,y:2)).foregroundStyle(GraphiteTheme.ink)
         .overlay(Rectangle().stroke(GraphiteTheme.ink,lineWidth:1.5))
    }
}
struct PixelFace:View {
    let mood:Int
    var body:some View {
        Canvas{g,size in
            let cell=min(size.width,size.height)/11.0
            let dx=(size.width-11*cell)/2,dy=(size.height-11*cell)/2
            func pixel(_ x:Int,_ y:Int){g.fill(Path(CGRect(x:dx+CGFloat(x)*cell,y:dy+CGFloat(y)*cell,width:cell,height:cell)),with:.color(GraphiteTheme.ink))}
            for x in 3...7 {pixel(x,1);pixel(x,9)}
            for y in 3...7 {pixel(1,y);pixel(9,y)}
            for (x,y) in [(2,2),(8,2),(2,8),(8,8),(3,4),(7,4)]{pixel(x,y)}
            let mouths=[[(3,7),(4,6),(5,5),(6,6),(7,7)],[(3,7),(4,6),(5,6),(6,6),(7,7)],[(3,6),(4,6),(5,6),(6,6),(7,6)],[(3,6),(4,7),(5,7),(6,7),(7,6)],[(3,5),(4,7),(5,8),(6,7),(7,5)]]
            for (x,y) in mouths[mood]{pixel(x,y)}
        }.accessibilityHidden(true)
    }
}
struct MoodButton:View {
    let index:Int;let selected:Bool;let action:()->Void
    var body:some View{
        Button(action:action){
            VStack(spacing:3){
                PixelFace(mood:index).frame(width:28,height:28)
                Text(moodNames[index]).font(.system(size:10,weight:.semibold,design:.monospaced)).multilineTextAlignment(.center).lineLimit(2)
            }.frame(maxWidth:.infinity,minHeight:63)
             .padding(3).background(selected ? Color(white:0.72):GraphiteTheme.paper)
             .overlay(Rectangle().stroke(GraphiteTheme.ink,lineWidth:selected ? 2.5:1))
        }.buttonStyle(.plain)
        .accessibilityLabel(moodNames[index]).accessibilityAddTraits(selected ? .isSelected:[])
    }
}
struct MetricRow:View{
    let label:String
    @Binding var value:Int?
    var body:some View{
        VStack(alignment:.leading,spacing:4){
            Text(label).font(.system(size:12,weight:.semibold,design:.monospaced))
            HStack(spacing:3){
                ForEach(0..<5){i in Button{value=value==i ? nil:i}label:{Text(String(i)).frame(maxWidth:.infinity,minHeight:25).background(value==i ? Color(white:0.65):GraphiteTheme.paper).overlay(Rectangle().stroke(GraphiteTheme.ink,lineWidth:value==i ? 2:1))}.buttonStyle(.plain)}
                Button("—"){value=nil}.font(.system(.body,design:.monospaced)).buttonStyle(.bordered)
            }
        }
    }
}
struct MoodTrend:View{
    let entries:[CheckIn]
    var body:some View{
        let points=Array(entries.sorted{$0.time<$1.time}.suffix(14))
        VStack(alignment:.leading,spacing:5){
            if points.isEmpty{Text("Пока нет отметок").font(.caption)}
            else{
                HStack(alignment:.bottom,spacing:3){
                    ForEach(points){p in
                        VStack(spacing:2){
                            Text(String(p.mood+1)).font(.system(size:9,design:.monospaced))
                            Rectangle().fill(GraphiteTheme.ink).frame(height:CGFloat(p.mood+1)*10)
                        }.frame(maxWidth:30)
                    }
                    Spacer(minLength:0)
                }.frame(height:75,alignment:.bottom)
                Text("До 14 последних отметок • 1 = тяжело, 5 = хорошо").font(.caption)
            }
        }.accessibilityLabel("График последних отметок настроения")
    }
}
struct MainView:View {
    @ObservedObject var store:JournalStore
    @State private var mood:Int?=nil
    @State private var anxiety:Int?=nil
    @State private var energy:Int?=nil
    @State private var wellbeing:Int?=nil
    @State private var symptoms:Set<String>=[]
    @State private var note=""
    @State private var details=false
    @State private var history=false
    @State private var hidden=false
    @State private var status=""
    @State private var confirmClear=false
    @State private var deleteID:UUID?
    @State private var confirmDelete=false
    #if !os(watchOS)
    @State private var document:JournalDocument?
    @State private var exporting=false
    #endif
    var body:some View {
        ScrollView{
            VStack(alignment:.leading,spacing:13){
                HStack{
                    VStack(alignment:.leading,spacing:2){
                        Text("MACINTOSH HEALTH").font(.system(size:11,weight:.bold,design:.monospaced)).tracking(1)
                        Text("Как ты сейчас?").font(.system(size:24,weight:.bold,design:.monospaced))
                        Text(store.demo ? "ДЕМО · ВЫМЫШЛЕННЫЕ ДАННЫЕ":"ЛОКАЛЬНЫЙ ЛИЧНЫЙ ЖУРНАЛ").font(.system(size:10,weight:.semibold,design:.monospaced))
                    }
                    Spacer(minLength:2)
                    #if !os(watchOS)
                    Button(hidden ? "Показать":"Скрыть"){hidden.toggle()}.buttonStyle(.bordered).accessibilityLabel(hidden ? "Показать личные данные":"Скрыть личные данные")
                    #endif
                }
                #if os(watchOS)
                Toggle("Скрыть историю",isOn:$hidden).font(.caption)
                #endif
                RetroPanel(title:"01 / БЫСТРАЯ ОТМЕТКА"){
                    VStack(alignment:.leading,spacing:9){
                        Text("Общее настроение").font(.system(size:12,weight:.bold,design:.monospaced))
                        #if os(macOS)
                        HStack(spacing:5){ForEach(0..<5){i in MoodButton(index:i,selected:mood==i){mood=i}}}
                        #else
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:64),spacing:5)],spacing:5){ForEach(0..<5){i in MoodButton(index:i,selected:mood==i){mood=i}}}
                        #endif
                        Button{save()}label:{Text("Сохранить отметку").font(.system(.body,design:.monospaced)).frame(maxWidth:.infinity,minHeight:34)}
                           .buttonStyle(.borderedProminent).tint(GraphiteTheme.ink).disabled(mood==nil)
                        DisclosureGroup("Дополнительно · необязательно",isExpanded:$details){
                            VStack(alignment:.leading,spacing:10){
                                Text("0 — нет / низко; 4 — сильно / высоко").font(.caption)
                                MetricRow(label:"Тревога",value:$anxiety)
                                MetricRow(label:"Энергия",value:$energy)
                                MetricRow(label:"Самочувствие",value:$wellbeing)
                                Text("Что замечаешь").font(.caption)
                                symptomPicker
                                #if !os(watchOS)
                                if !hidden{TextField("Заметка (необязательно)",text:$note,axis:.vertical).lineLimit(2...4).textFieldStyle(.roundedBorder)}
                                #endif
                            }.padding(.top,6)
                        }.font(.caption)
                    }
                }
                RetroPanel(title:"02 / ИСТОРИЯ"){
                    VStack(alignment:.leading,spacing:9){
                        if hidden{Text("Личные данные скрыты").font(.caption)}
                        else{
                            DisclosureGroup("Показать историю и график",isExpanded:$history){
                                VStack(alignment:.leading,spacing:8){
                                    MoodTrend(entries:store.journal.checkIns)
                                    ForEach(store.journal.checkIns.sorted{$0.time>$1.time}){entry in
                                        VStack(alignment:.leading,spacing:2){
                                            HStack{
                                                Text(moodNames[entry.mood]).font(.system(size:12,weight:.bold,design:.monospaced))
                                                Spacer()
                                                Button{deleteID=entry.id;confirmDelete=true}label:{Image(systemName:"trash")}.buttonStyle(.plain).accessibilityLabel("Удалить отметку")
                                            }
                                            Text(entry.time.formatted(date:.abbreviated,time:.shortened)).font(.caption)
                                            let metrics=[entry.anxiety.map{"Тревога: "+String($0)},entry.energy.map{"Энергия: "+String($0)},entry.wellbeing.map{"Самочувствие: "+String($0)}].compactMap{$0}
                                            if !metrics.isEmpty{Text(metrics.joined(separator:" · ")).font(.caption)}
                                            if !entry.symptoms.isEmpty{Text(entry.symptoms.joined(separator:", ")).font(.caption)}
                                            if !entry.note.isEmpty{Text(entry.note).font(.caption)}
                                        }.padding(6).overlay(Rectangle().stroke(GraphiteTheme.dim,lineWidth:0.6))
                                    }
                                }.padding(.top,7)
                            }.font(.caption)
                        }
                        #if !os(watchOS)
                        Button("Экспорт JSON…"){do{document=JournalDocument(data:try store.exportData());exporting=true}catch{status="Экспорт недоступен"}}.buttonStyle(.bordered).disabled(hidden || store.demo)
                        Text("Экспорт создаёт отдельную незашифрованную копию в выбранном месте.").font(.caption)
                        #endif
                        Button("Удалить все данные…",role:.destructive){confirmClear=true}.buttonStyle(.bordered)
                    }
                }
                if let error=store.error{Text(error).font(.caption).foregroundStyle(GraphiteTheme.ink)}
                if !status.isEmpty{Text(status).font(.caption)}
                Text("Личные наблюдения, не диагноз и не медицинский совет. Нет автоматических оценок риска, отправки или синхронизации.").font(.caption)
            }.padding(14).foregroundStyle(GraphiteTheme.ink)
        }
        .background(GraphiteTheme.canvas.ignoresSafeArea())
        .preferredColorScheme(.light)
        #if os(macOS)
        .frame(minWidth:500,minHeight:460)
        #endif
        .alert("Удалить запись без возможности восстановления?",isPresented:$confirmDelete){
            Button("Отмена",role:.cancel){deleteID=nil}; Button("Удалить",role:.destructive){if let id=deleteID,store.remove(id:id){status="Запись удалена"};deleteID=nil}
        }
        .alert("Удалить весь локальный журнал?",isPresented:$confirmClear){
            Button("Отмена",role:.cancel){};Button("Удалить всё",role:.destructive){if store.clear(){status="Локальный журнал удалён";mood=nil;note="";symptoms=[]}}
        }message:{Text("Это действие необратимо. Ранее экспортированные копии не удаляются.")}
        #if !os(watchOS)
        .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:"Macintosh-Health-Journal"){result in
            switch result{case .success:status="Экспорт сохранён в выбранном месте";case .failure:status="Экспорт не завершён"}
            document=nil
        }
        #endif
    }
    var symptomPicker:some View{
        LazyVGrid(columns:[GridItem(.adaptive(minimum:105),spacing:4)],spacing:4){
            ForEach(symptomNames,id:\.self){s in
                Button{if symptoms.contains(s){symptoms.remove(s)}else{symptoms.insert(s)}}label:{
                    Text((symptoms.contains(s) ? "■ ":"□ ")+s).font(.system(size:11,design:.monospaced)).frame(maxWidth:.infinity,minHeight:29).background(GraphiteTheme.paper).overlay(Rectangle().stroke(GraphiteTheme.ink,lineWidth:1))
                }.buttonStyle(.plain)
            }
        }
    }
    func save(){
        guard let mood else{return}
        if store.add(CheckIn(mood:mood,anxiety:anxiety,energy:energy,wellbeing:wellbeing,symptoms:symptoms.sorted(),note:String(note.prefix(4000)))){
            self.mood=nil;anxiety=nil;energy=nil;wellbeing=nil;symptoms=[];note="";details=false;status="Отметка сохранена ✓"
        }
    }
}

@main
struct MacintoshHealthApp:App{
    @StateObject private var store:JournalStore
    init(){
        #if os(macOS)
        if CommandLine.arguments.contains("--self-test"){Self.runTests();exit(0)}
        let demo=CommandLine.arguments.contains("--demo") || (Bundle.main.object(forInfoDictionaryKey:"MacintoshDemoMode") as? Bool == true)
        let folder=demo ? FileManager.default.temporaryDirectory.appendingPathComponent("MacintoshHealthDemo-"+UUID().uuidString,isDirectory:true):nil
        _store=StateObject(wrappedValue:JournalStore(folder:folder,demo:demo))
        #else
        _store=StateObject(wrappedValue:JournalStore())
        #endif
    }
    var body:some Scene{
        WindowGroup{
            MainView(store:store)
        }
        #if os(macOS)
        .defaultSize(width:605,height:690)
        #endif
    }
    #if os(macOS)
    static func runTests(){
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("MacintoshHealthTest-"+UUID().uuidString,isDirectory:true)
        defer{try? FileManager.default.removeItem(at:folder)}
        let first=JournalStore(folder:folder,demo:true)
        precondition(first.error==nil)
        let synthetic=CheckIn(mood:2,anxiety:1,energy:3,wellbeing:2,symptoms:["TEST"],note:"SYNTHETIC")
        precondition(first.add(synthetic))
        let second=JournalStore(folder:folder,demo:true)
        precondition(second.journal.checkIns.count==1 && second.journal.checkIns[0]==synthetic)
        let fixtureFile=folder.appendingPathComponent("journal.json")
        let fixture=try! Data(contentsOf:fixtureFile)
        let ordinary=CheckIn(mood:1,symptoms:[],note:"SYNTHETIC ORDINARY")
        precondition(second.add(ordinary))
        let reloaded=JournalStore(folder:folder,demo:true)
        precondition(reloaded.journal.checkIns==[synthetic,ordinary])
        precondition(!reloaded.add(CheckIn(mood:99)))
        let export=try! JSONSerialization.jsonObject(with:reloaded.exportData()) as! [String:Any]
        precondition(Set(export.keys)==JournalSchema.knownRoot && export["version"] as? Int==2)
        let entries=try! JSONSerialization.jsonObject(with:JSONEncoder().encode([synthetic,ordinary]))
        let unknown=try! JSONSerialization.data(withJSONObject:["version":2,"checkIns":entries,"unexpected":"SYNTHETIC UNKNOWN"])
        try! JournalSchema.write(unknown,to:fixtureFile)
        let rejected=JournalStore(folder:folder,demo:true)
        precondition(rejected.error != nil && !rejected.add(ordinary))
        precondition((try! Data(contentsOf:fixtureFile))==unknown)
        // Restore only the original synthetic fixture for single-row removal checks.
        try! JournalSchema.write(fixture,to:fixtureFile)
        let restored=JournalStore(folder:folder,demo:true)
        precondition(restored.journal.checkIns==[synthetic])
        let exp=try! restored.exportData()
        precondition(String(data:exp,encoding:.utf8)!.contains("SYNTHETIC"))
        let attrs=try! FileManager.default.attributesOfItem(atPath:folder.appendingPathComponent("journal.json").path)
        precondition((attrs[.posixPermissions] as? NSNumber)?.intValue==0o600)
        precondition(restored.remove(id:synthetic.id))
        precondition(restored.journal.checkIns.isEmpty)
        precondition(restored.clear())
        precondition(!FileManager.default.fileExists(atPath:folder.appendingPathComponent("journal.json").path))
        let bad=folder.appendingPathComponent("journal.json")
        try! Data("CORRUPT TEST".utf8).write(to:bad)
        let corrupt=JournalStore(folder:folder,demo:true)
        precondition(corrupt.error != nil && !corrupt.add(synthetic))
        precondition(String(data:try! Data(contentsOf:bad),encoding:.utf8)=="CORRUPT TEST")
        print("PASS — synthetic ordinary check-ins and notes, exact reload and export, validation, unknown schema rejected without overwrite, permissions 0600, row/all deletion, corrupt data protection; no real records touched.")
    }
    #endif
}
