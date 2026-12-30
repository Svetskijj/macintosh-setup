import SwiftUI
import Foundation
import UniformTypeIdentifiers
import Darwin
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
    var version = 3
    var checkIns: [CheckIn] = []
    // Do not assume idempotent writes across different app sources. Imported
    // entries are always excluded from re-export to Apple Health.
    var importedIDs: Set<UUID> = []
}
let moodNames = ["Очень тяжело", "Тяжело", "Нейтрально", "Хорошо", "Очень хорошо"]
let symptomNames = ["Стресс","Усталость","Напряжение","Дискомфорт","Другое"]

// Storage policy: trust the OS-provided home root, but never follow links in the
// application-support path below it. Synthetic test/demo roots are explicitly isolated.
enum JournalPaths {
    static func publicFolder()throws->URL {
        guard let base=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first else{throw CocoaError(.fileReadNoPermission)}
        let home=URL(fileURLWithPath:NSHomeDirectory(),isDirectory:true).standardizedFileURL
        let u=base.standardizedFileURL
        guard u.path.hasPrefix(home.path+"/") else{throw CocoaError(.fileReadNoPermission)}
        let canonicalHome=try canonicalExisting(home)
        let relative=String(u.path.dropFirst(home.path.count+1))
        return canonicalHome.appendingPathComponent(relative,isDirectory:true).appendingPathComponent("GraphiteHub.HealthJournalV1",isDirectory:true).standardizedFileURL
    }
    // POSIX realpath of an OS-provided existing base handles macOS /var -> /private/var.
    static func canonicalExisting(_ url:URL)throws->URL {
        guard let resolved=url.standardizedFileURL.path.withCString({realpath($0,nil)}) else{throw CocoaError(.fileReadNoPermission)}
        defer{free(resolved)}
        return URL(fileURLWithPath:String(cString:resolved),isDirectory:true)
    }
    static func infoPath(_ path:String)throws->stat?{
        var st=stat()
        let (result,e)=path.withCString{p in let r=lstat(p,&st);return(r,errno)}
        if result==0{return st}
        if e==ENOENT{return nil}
        throw CocoaError(.fileReadNoPermission)
    }
    static func info(_ url:URL)throws->stat?{try infoPath(url.path)}
    static func validateFolder(_ folder:URL,allowMissing:Bool)throws {
        // OS-authorized existing home root, or our own isolated demo/test temporary root.
        // Do not traverse macOS system firmlinks above these trusted roots.
        let roots=[URL(fileURLWithPath:NSHomeDirectory(),isDirectory:true),FileManager.default.temporaryDirectory].compactMap{try? canonicalExisting($0)}
            .sorted{$0.path.count>$1.path.count}
        let u=folder.path
        guard folder.isFileURL, let root=roots.first(where:{u.hasPrefix($0.path+"/")}) else{throw CocoaError(.fileReadNoPermission)}
        let parts=u.dropFirst(root.path.count+1).split(separator:"/",omittingEmptySubsequences:false)
        guard !parts.isEmpty,parts.allSatisfy({!$0.isEmpty && $0 != "." && $0 != ".."}) else{throw CocoaError(.fileReadNoPermission)}
        var current=root.path
        for part in parts{
            current+="/"+part
            if let st=try infoPath(current){
                guard (st.st_mode & mode_t(S_IFMT))==mode_t(S_IFDIR) else{throw CocoaError(.fileReadNoPermission)}
                if current==u{guard st.st_uid==getuid() else{throw CocoaError(.fileReadNoPermission)}}
            }else if !allowMissing {throw CocoaError(.fileNoSuchFile)}
        }
    }
    // Returns existence without following even a broken symlink.
    static func validateFile(_ file:URL,allowMissing:Bool)throws->Bool{
        let u=file,folder=u.deletingLastPathComponent()
        guard u.lastPathComponent=="journal.json" else{throw CocoaError(.fileReadNoPermission)}
        try validateFolder(folder,allowMissing:allowMissing)
        if let st=try info(u){
            guard (st.st_mode & mode_t(S_IFMT))==mode_t(S_IFREG),st.st_uid==getuid(),st.st_nlink==1 else{throw CocoaError(.fileReadNoPermission)}
            return true
        }
        if allowMissing{return false}
        throw CocoaError(.fileNoSuchFile)
    }
    static func ensureMode(_ url:URL,_ mode:Int)throws {
        guard let st=try info(url),st.st_uid==getuid() else{throw CocoaError(.fileReadNoPermission)}
        if Int(st.st_mode & mode_t(0o777)) != mode {
            let fd=url.path.withCString{open($0,O_RDONLY|O_NOFOLLOW)}
            guard fd>=0 else{throw CocoaError(.fileReadNoPermission)}
            defer{_ = close(fd)}
            var actual=stat()
            guard fstat(fd,&actual)==0,actual.st_uid==getuid(),actual.st_ino==st.st_ino,actual.st_dev==st.st_dev,
                 (actual.st_mode & mode_t(S_IFMT))==mode_t(S_IFDIR) || (actual.st_mode & mode_t(S_IFMT))==mode_t(S_IFREG),
                 fchmod(fd,mode_t(mode))==0 else{throw CocoaError(.fileReadNoPermission)}
        }
    }
}
// Fresh, independent public schema: reject unknown fields rather than altering older records.
struct JournalSchema {
    static let maxBytes=4*1024*1024
    static let maxEntries=10_000
    static let knownRoot:Set<String> = ["version","checkIns","importedIDs"]
    static let knownEntry:Set<String> = ["id","time","mood","anxiety","energy","wellbeing","symptoms","note"]
    static func validate(_ j:Journal)throws{
        let ids=Set(j.checkIns.map(\.id))
        guard j.version==3,j.checkIns.count<=maxEntries,ids.count==j.checkIns.count,j.importedIDs.isSubset(of:ids),
            j.checkIns.allSatisfy({ entry in
                entry.time.timeIntervalSinceReferenceDate.isFinite && (0...4).contains(entry.mood) &&
                [entry.anxiety,entry.energy,entry.wellbeing].allSatisfy{v in v.map{ (0...4).contains($0) } ?? true} &&
                entry.note.count<=4_000 && Set(entry.symptoms).count==entry.symptoms.count &&
                Set(entry.symptoms).isSubset(of:Set(symptomNames))
            }) else{throw CocoaError(.fileReadCorruptFile)}
    }
    static func decode(_ data:Data)throws->Journal{
        guard data.count<=maxBytes,let root=try JSONSerialization.jsonObject(with:data) as? [String:Any],
            Set(root.keys)==knownRoot,let version=root["version"] as? Int,version==3,
            let entries=root["checkIns"] as? [[String:Any]],
            entries.allSatisfy({Set($0.keys).isSubset(of:knownEntry)}) else{throw CocoaError(.fileReadCorruptFile)}
        let decoded=try JSONDecoder().decode(Journal.self,from:data)
        try validate(decoded)
        return decoded
    }
    static func encode(_ journal:Journal)throws->Data{
        try validate(journal)
        let e=JSONEncoder();e.outputFormatting=[.sortedKeys]
        let bytes=try e.encode(journal)
        guard bytes.count<=maxBytes else{throw CocoaError(.fileWriteOutOfSpace)}
        return bytes
    }
    static func checkedFile(_ file:URL)throws{
        _ = try JournalPaths.validateFile(file,allowMissing:false)
    }
    static func write(_ data:Data,to file:URL)throws {
        try JournalPaths.validateFolder(file.deletingLastPathComponent(),allowMissing:false)
        _ = try JournalPaths.validateFile(file,allowMissing:true)
        #if os(iOS) || os(watchOS)
        try data.write(to:file,options:[.atomic,.completeFileProtection])
        #else
        try data.write(to:file,options:.atomic)
        #endif
        _ = try JournalPaths.validateFile(file,allowMissing:false)
        try JournalPaths.ensureMode(file,0o600)
    }
    static func readFile(_ file:URL)throws->Journal{
        try checkedFile(file)
        guard let expected=try JournalPaths.info(file),expected.st_size>=0,expected.st_size<=Int64(maxBytes) else{throw CocoaError(.fileReadCorruptFile)}
        let fd=file.path.withCString{open($0,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)}
        guard fd>=0 else{throw CocoaError(.fileReadNoPermission)}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true);defer{try? handle.close()}
        var actual=stat()
        guard fstat(fd,&actual)==0,(actual.st_mode & mode_t(S_IFMT))==mode_t(S_IFREG),
              actual.st_uid==getuid(),actual.st_nlink==1,actual.st_ino==expected.st_ino,actual.st_dev==expected.st_dev,
              actual.st_size>=0,actual.st_size<=Int64(maxBytes) else{throw CocoaError(.fileReadNoPermission)}
        return try decode(try handle.read(upToCount:maxBytes+1) ?? Data())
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
        let chosen=override ?? (try? JournalPaths.publicFolder())
        folder=chosen ?? FileManager.default.temporaryDirectory.appendingPathComponent("GraphiteHubHealthUnavailable",isDirectory:true)
        file=folder.appendingPathComponent("journal.json",isDirectory:false)
        guard chosen != nil else{error="Не удалось определить приватную папку.";blocked=true;return}
        do {
            try JournalPaths.validateFolder(folder,allowMissing:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try JournalPaths.validateFolder(folder,allowMissing:false)
            try JournalPaths.ensureMode(folder,0o700)
            #if os(iOS) || os(watchOS)
            var directory=folder; var props=URLResourceValues()
            props.isExcludedFromBackup=true
            try directory.setResourceValues(props)
            #endif
            if try JournalPaths.validateFile(file,allowMissing:true) {
                journal = try JournalSchema.readFile(file)
                try JournalPaths.ensureMode(file,0o600)
            }
        } catch {blocked=true;self.error="Не удалось открыть журнал. Данные не перезаписываются. Проверьте доступ к локальному хранилищу."}
    }
    private func persist(_ next: Journal)->Bool {
        guard !blocked else{ return false }
        do {
            let data=try JournalSchema.encode(next)
            try JournalSchema.write(data,to:file)
            journal=next;error=nil;return true
        } catch {self.error="Не удалось сохранить. Проверьте локальное хранилище.";return false}
    }
    @discardableResult func add(_ entry:CheckIn)->Bool {
        guard (0...4).contains(entry.mood),[entry.anxiety,entry.energy,entry.wellbeing].allSatisfy({ $0.map{(0...4).contains($0)} ?? true }) else{return false}
        var next=journal;next.checkIns.append(entry);return persist(next)
    }
    @discardableResult func remove(id:UUID)->Bool {
        var next=journal;next.checkIns.removeAll{$0.id==id};next.importedIDs.remove(id);return persist(next)
    }
    @discardableResult func clear()->Bool {
        do{
            try JournalPaths.validateFolder(folder,allowMissing:false)
            if try JournalPaths.validateFile(file,allowMissing:true){try FileManager.default.removeItem(at:file)}
            journal=Journal();error=nil;blocked=false;return true
        }catch{self.error="Не удалось удалить журнал.";return false}
    }
    func importPlan(_ incoming:[CheckIn])throws->HubHealthImportPlan{
        guard !blocked,!demo else{throw CocoaError(.fileReadNoPermission)}
        return try HubHealthImport.plan(incoming,in:journal)
    }
    @discardableResult func applyImport(_ incoming:[CheckIn],confirmed:HubHealthImportPlan)->Bool{
        do{
            guard !blocked,!demo else{throw CocoaError(.fileReadNoPermission)}
            let current=try HubHealthImport.plan(incoming,in:journal)
            guard current==confirmed else{throw CocoaError(.fileWriteUnknown)}
            return try persist(HubHealthImport.merged(current,in:journal))
        }catch{self.error="Импорт не применён: данные изменились или файл недоступен. Журнал не перезаписан.";return false}
    }
    func exportData() throws -> Data {
        guard !blocked else{throw CocoaError(.fileReadNoPermission)}
        let e=JSONEncoder();e.outputFormatting=[.sortedKeys]
        // Exact, full precision v3 Hub interchange, distinct from legacy ISO8601 v2.
        let bytes=try e.encode(journal)
        guard bytes.count<=JournalSchema.maxBytes else{throw CocoaError(.fileWriteOutOfSpace)}
        return bytes
    }
}
#if !os(watchOS)
struct JournalDocument:FileDocument {
    static var readableContentTypes:[UTType]{[.json]}
    var data=Data()
    init(data:Data=Data()){self.data=data}
    init(configuration:ReadConfiguration)throws{
        guard let bytes=configuration.file.regularFileContents,bytes.count<=JournalSchema.maxBytes else{throw CocoaError(.fileReadCorruptFile)}
        data=bytes
    }
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper{FileWrapper(regularFileWithContents:data)}
}
#endif

struct GraphiteTheme {
    static let canvas=Color(white:0.66)
    static let paper=Color(white:0.91)
    static let ink=Color(white:0.07)
    static let dim=Color(white:0.38)
}
enum ActionContrast {
    static let enabledInk=1.0,enabledPaper=0.11,pressedPaper=0.25,disabledInk=0.16,disabledPaper=0.82
    static func ratio(_ a:Double,_ b:Double)->Double{
        func luminance(_ v:Double)->Double{v<=0.04045 ? v/12.92:pow((v+0.055)/1.055,2.4)}
        let x=luminance(a),y=luminance(b);return (max(x,y)+0.05)/(min(x,y)+0.05)
    }
}
struct GraphiteActionStyle:ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(.body,design:.monospaced).weight(.semibold))
            .foregroundStyle(Color(white:enabled ? ActionContrast.enabledInk:ActionContrast.disabledInk))
            .frame(maxWidth:.infinity,minHeight:44).padding(.horizontal,6)
            .background(Rectangle().fill(Color(white:enabled ? (configuration.isPressed ? ActionContrast.pressedPaper:ActionContrast.enabledPaper):ActionContrast.disabledPaper)))
            .overlay(Rectangle().stroke(GraphiteTheme.ink,lineWidth:1))
            .contentShape(Rectangle())
    }
}
struct RetroPanel<Content:View>:View {
    let title:String
    @ViewBuilder var content:Content
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:5){Rectangle().stroke(GraphiteTheme.ink,lineWidth:1).frame(width:9,height:9)
                Text(title).font(.system(.caption2,design:.monospaced).weight(.bold))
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
                Text(moodNames[index]).font(.system(.caption2,design:.monospaced).weight(.semibold)).multilineTextAlignment(.center).lineLimit(3)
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
            Text(label).font(.system(.caption,design:.monospaced).weight(.semibold))
            LazyVGrid(columns:[GridItem(.adaptive(minimum:44),spacing:4)],spacing:4){
                ForEach(0..<5){i in
                    Button{value=value==i ? nil:i}label:{Text(String(i)).frame(maxWidth:.infinity,minHeight:44).background(value==i ? Color(white:0.65):GraphiteTheme.paper).overlay(Rectangle().stroke(GraphiteTheme.ink,lineWidth:value==i ? 2:1))}
                        .buttonStyle(.plain).accessibilityLabel(label+", "+String(i)).accessibilityAddTraits(value==i ? .isSelected:[])
                }
                Button{value=nil}label:{Text("—").frame(minWidth:44,minHeight:44)}.buttonStyle(.bordered).accessibilityLabel("Сбросить: "+label)
            }
        }
    }
}
// Observational summaries only. Missing days and optional metrics are never imputed.
struct JournalInsights {
    struct Day:Identifiable,Equatable {
        let date:Date
        let mood:Double?
        let count:Int
        var id:Date{date}
    }
    let days:[Day],count:Int,activeDays:Int,latest:Date?
    let mood:Double?,anxiety:Double?,energy:Double?,wellbeing:Double?
    static func average(_ values:[Int])->Double?{values.isEmpty ? nil : Double(values.reduce(0,+))/Double(values.count)}
    static func calculate(entries:[CheckIn],period:Int,now:Date=Date(),calendar:Calendar = .current)->JournalInsights {
        let length=max(1,min(30,period))
        let today=calendar.startOfDay(for:now)
        let dates=(0..<length).reversed().compactMap{calendar.date(byAdding:.day,value:-$0,to:today)}
        let start=dates.first ?? today
        let kept=entries.filter{$0.time>=start && $0.time<=now}
        let groups=Dictionary(grouping:kept){calendar.startOfDay(for:$0.time)}
        let daily=dates.map{date in
            let rows=groups[date] ?? []
            return Day(date:date,mood:average(rows.map{$0.mood+1}),count:rows.count)
        }
        return JournalInsights(days:daily,count:kept.count,activeDays:daily.filter{$0.count>0}.count,latest:kept.map(\.time).max(),
            mood:average(kept.map{$0.mood+1}),anxiety:average(kept.compactMap(\.anxiety)),
            energy:average(kept.compactMap(\.energy)),wellbeing:average(kept.compactMap(\.wellbeing)))
    }
}
struct MoodTrend:View{
    let entries:[CheckIn]
    @State private var period=7
    func score(_ value:Double?)->String{value.map{String(format:"%.1f",$0)} ?? "—"}
    var body:some View {
        let summary=JournalInsights.calculate(entries:entries,period:period)
        VStack(alignment:.leading,spacing:9){
            #if os(watchOS)
            HStack(spacing:4){ForEach([7,30],id:\.self){days in Button{period=days}label:{Text("\(days) д").font(.caption).frame(maxWidth:.infinity).padding(5).background(period==days ? Color(white:0.66):GraphiteTheme.paper).overlay(Rectangle().stroke(GraphiteTheme.ink,lineWidth:period==days ? 2:1))}.buttonStyle(.plain).accessibilityLabel("\(days) дней").accessibilityAddTraits(period==days ? .isSelected:[])}}
            #else
            Picker("Период",selection:$period){Text("7 дней").tag(7);Text("30 дней").tag(30)}.pickerStyle(.segmented)
            #endif
            HStack(spacing:6){
                Text("\(summary.count) отметок").font(.system(size:12,weight:.bold,design:.monospaced))
                Spacer()
                Text("\(summary.activeDays)/\(period) дней").font(.caption)
            }
            if summary.count==0{Text("Пока нет отметок за период").font(.caption)}
            else{
                HStack(alignment:.bottom,spacing:2){
                    ForEach(summary.days){p in
                        VStack(spacing:2){
                            Spacer(minLength:0)
                            if let v=p.mood {Rectangle().fill(GraphiteTheme.ink).frame(height:CGFloat(v)*10)}
                            else{Rectangle().stroke(GraphiteTheme.dim,lineWidth:0.5).frame(height:2)}
                        }.frame(maxWidth:.infinity)
                        .accessibilityLabel(p.date.formatted(.dateTime.day().month())+", "+(p.mood.map{score($0)} ?? "нет отметок"))
                    }
                }.frame(height:60,alignment:.bottom)
                HStack{Text(summary.days.first?.date.formatted(.dateTime.day().month()) ?? "");Spacer();Text("Сегодня")}.font(.caption2)
                VStack(alignment:.leading,spacing:3){
                    Text("Настроение: "+score(summary.mood)+" / 5")
                    Text("Тревога: "+score(summary.anxiety)+" / 4")
                    Text("Энергия: "+score(summary.energy)+" / 4")
                    Text("Самочувствие: "+score(summary.wellbeing)+" / 4")
                }.font(.system(size:11,weight:.medium,design:.monospaced))
                Text("Среднее по записанным отметкам; пустые дни и шкалы без отметок не учитываются.").font(.caption)
            }
        }
    }
}
// watchOS does not provide DisclosureGroup; use a native button and conditional content.
struct HealthDisclosure<Content:View>:View {
    let title:String
    @Binding var isExpanded:Bool
    @ViewBuilder let content:Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(_ title:String,isExpanded:Binding<Bool>,@ViewBuilder content:()->Content){
        self.title=title;self._isExpanded=isExpanded;self.content=content()
    }
    var body:some View {
        #if os(watchOS)
        VStack(alignment:.leading,spacing:4){
            Button{
                if reduceMotion{isExpanded.toggle()}
                else{withAnimation(.easeInOut(duration:0.18)){isExpanded.toggle()}}
            }label:{HStack{Text(title).font(.caption);Spacer();Image(systemName:isExpanded ? "chevron.down":"chevron.right").accessibilityHidden(true)}}
                .buttonStyle(.plain).accessibilityLabel(title).accessibilityValue(isExpanded ? "Expanded":"Collapsed")
            if isExpanded{content}
        }
        #else
        DisclosureGroup(title,isExpanded:$isExpanded){content}
        #endif
    }
}
struct MetricIntervals {
    static func unionSeconds(_ ranges:[DateInterval], in bounds:DateInterval)->Double {
        let sorted=ranges.compactMap { r -> DateInterval? in
            let a=max(r.start,bounds.start),b=min(r.end,bounds.end)
            return a<b ? DateInterval(start:a,end:b):nil
        }.sorted{$0.start<$1.start}
        var total=0.0;var active:DateInterval?
        for r in sorted {
            if let a=active {
                if r.start<=a.end {active=DateInterval(start:a.start,end:max(a.end,r.end))}
                else {total+=a.duration;active=r}
            }else{active=r}
        }
        return total+(active?.duration ?? 0)
    }
}
// Explicitly approved read-only metric allowlist and deterministic deduplication.
// This pure planner is exercised with synthetic identifiers, never health data.
struct MetricDay:Identifiable,Equatable {
    let date:Date;let value:Double?
    var id:Date{date}
    static func dates(now:Date,calendar:Calendar = .current)->[Date]{
        let today=calendar.startOfDay(for:now)
        return (0..<7).reversed().compactMap{calendar.date(byAdding:.day,value:-$0,to:today)}
    }
    static func series(_ dates:[Date],values:[Date:Double])->[MetricDay]{
        dates.map{d in MetricDay(date:d,value:values[d].flatMap{$0.isFinite && $0>=0 ? $0:nil})}
    }
}
enum MetricReadPlan {
    static let approved:Set<String>=["steps","distance","energy","exercise","workouts","sleep","pulse","restingPulse","hrv","respiration","oxygen","vo2","speed","weight","temperature"]
    static func validated(_ types:[(String,String?)])->[String] {
        var keys=Set<String>(),ids=Set<String>();var result:[String]=[]
        for (key,id) in types where approved.contains(key) {
            guard let id,!id.isEmpty,!keys.contains(key),!ids.contains(id) else{continue}
            keys.insert(key);ids.insert(id);result.append(key)
        }
        return result
    }
}
// Permission review and data visibility have independent lifecycles. A system
// permission sheet may temporarily background the app; clearing private values
// must not discard the user's eventual authorization-sheet completion.
struct HealthPermissionReview {
    private(set) var pending:UUID?
    private(set) var batchReviewCompleted=false
    mutating func begin(batch:Bool)->UUID? {
        guard pending==nil else{return nil}
        if batch{batchReviewCompleted=false}
        let token=UUID();pending=token;return token
    }
    @discardableResult mutating func finish(_ token:UUID,batch:Bool,completed:Bool)->Bool {
        guard pending==token else{return false}
        pending=nil;if batch{batchReviewCompleted=completed};return true
    }
    // Deliberately preserves the pending permission result while data is cleared.
    mutating func dataHidden(){}
}
#if os(iOS) || os(watchOS)
import HealthKit
func safeHealthError(_ error:Error)->String {
    let e=error as NSError
    return "Ошибка Apple Health (код \(e.code)). Проверь разрешения в штатном приложении."
}
// Read-only, requested through explicit consolidated or per-metric taps; no persisted values.
enum PhysicalMetric:String,CaseIterable,Identifiable {
    case steps,distance,energy,exercise,workouts,sleep,pulse,restingPulse,hrv,respiration,oxygen,vo2,speed,weight,temperature
    var id:String{rawValue}
    var title:String {
        switch self {
        case .steps:return "Шаги";case .distance:return "Ходьба и бег";case .energy:return "Активная энергия"
        case .exercise:return "Упражнения";case .pulse:return "Пульс";case .restingPulse:return "Пульс в покое"
        case .hrv:return "Вариабельность пульса";case .respiration:return "Частота дыхания";case .sleep:return "Сон";case .workouts:return "Тренировки";case .oxygen:return "Кислород в крови";case .vo2:return "Кардиовыносливость (VO₂ max)";case .speed:return "Скорость ходьбы";case .weight:return "Масса тела";case .temperature:return "Температура тела"
        }
    }
    var context:String {
        switch self {case .pulse,.restingPulse,.hrv,.respiration,.oxygen,.speed,.temperature:return "Последняя запись за 7 дней";case .weight,.vo2:return "Последняя запись за 30 дней";case .sleep:return "Сон за последние 24 часа";default:return "Сегодня"}
    }
    var quantity:HKQuantityTypeIdentifier? {
        switch self {case .steps:return .stepCount;case .distance:return .distanceWalkingRunning;case .energy:return .activeEnergyBurned;case .exercise:return .appleExerciseTime;case .pulse:return .heartRate;case .restingPulse:return .restingHeartRate;case .hrv:return .heartRateVariabilitySDNN;case .respiration:return .respiratoryRate;case .oxygen:return .oxygenSaturation;case .vo2:return .vo2Max;case .speed:return .walkingSpeed;case .weight:return .bodyMass;case .temperature:return .bodyTemperature;default:return nil}
    }
    var sampleType:HKSampleType? {
        if let q=quantity{return HKObjectType.quantityType(forIdentifier:q)}
        if self == .sleep{return HKObjectType.categoryType(forIdentifier:.sleepAnalysis)}
        return HKObjectType.workoutType()
    }
    var isTotal:Bool{[.steps,.distance,.energy,.exercise].contains(self)}
    var unit:HKUnit {
        switch self {case .steps:return .count();case .distance:return .meterUnit(with:.kilo);case .energy:return .kilocalorie();case .exercise:return .minute();case .hrv:return .secondUnit(with:.milli);case .oxygen:return .percent();case .vo2:return .literUnit(with:.milli).unitDivided(by:.gramUnit(with:.kilo)).unitDivided(by:.minute());case .speed:return .meter().unitDivided(by:.second());case .weight:return .gramUnit(with:.kilo);case .temperature:return .degreeCelsius();default:return .count().unitDivided(by:.minute())}
    }
    var suffix:String {
        switch self {case .steps:return "";case .distance:return "км";case .energy:return "ккал";case .exercise:return "мин";case .hrv:return "мс";case .respiration:return "вд/мин";case .oxygen:return "%";case .vo2:return "мл/кг/мин";case .speed:return "м/с";case .weight:return "кг";case .temperature:return "°C";default:return "уд/мин"}
    }
    func format(_ value:Double)->String {
        let n=String(format:([.distance,.hrv,.respiration,.vo2,.speed,.weight,.temperature,.oxygen].contains(self)) ? "%.1f":"%.0f", self == .oxygen ? value*100:value)
        return suffix.isEmpty ? n:n+" "+suffix
    }
}
struct PhysicalReading {let value:String;let sampleDate:Date?}
@MainActor final class PhysicalMetricsModel:ObservableObject {
    @Published var readings:[PhysicalMetric:PhysicalReading]=[:]
    @Published var trends:[PhysicalMetric:[MetricDay]]=[:]
    @Published var trendStatus:[PhysicalMetric:String]=[:]
    @Published var status:[PhysicalMetric:String]=[:]
    @Published var inProgress:PhysicalMetric?
    @Published private(set) var batchBusy=false
    @Published private(set) var review=HealthPermissionReview()
    var batchRequested:Bool{review.batchReviewCompleted}
    var permissionPending:Bool{review.pending != nil}
    @Published private(set) var batchMessage=""
    private var generation=UUID()
    private var store:HKHealthStore?
    var busy:Bool {permissionPending || batchBusy || inProgress != nil}
    func clear() {generation=UUID();readings.removeAll();trends.removeAll();trendStatus.removeAll();status.removeAll();inProgress=nil;batchBusy=false;review.dataHidden();if !permissionPending{batchMessage=""}}
    static func supported() -> [(PhysicalMetric,HKSampleType)] {
        let candidates=PhysicalMetric.allCases.map{($0,$0.sampleType)}
        let keys=MetricReadPlan.validated(candidates.map{($0.0.rawValue,$0.1?.identifier)})
        return candidates.compactMap{m,type in guard keys.contains(m.rawValue),let type else{return nil};return(m,type)}
    }
    // Apple reports whether review is needed, never whether read access was granted.
    private func requestReview(_ read:Set<HKObjectType>,store:HKHealthStore)async throws->Bool {
        guard HubHealthCapability.enabled else{throw CocoaError(.featureUnsupported)}
        let status=try await store.statusForAuthorizationRequest(toShare:[],read:read)
        if status == .unnecessary{return false}
        try await store.requestAuthorization(toShare:[],read:read)
        return true
    }
    func connect() async {
        guard HubHealthCapability.enabled else{batchMessage=HubHealthCapability.unavailable;return}
        guard !busy else{return}
        guard HKHealthStore.isHealthDataAvailable() else{batchMessage="Apple Health недоступно на устройстве";return}
        let types=Self.supported();guard !types.isEmpty else{batchMessage="Поддерживаемые типы недоступны";return}
        guard let token=review.begin(batch:true) else{return}
        batchMessage="Ожидаем окно Apple…"
        let hk=store ?? HKHealthStore();store=hk
        do {
            // Exactly one review request, if needed, for 15 approved read-only types.
            let prompted=try await requestReview(Set<HKObjectType>(types.map{$0.1}),store:hk)
            guard review.finish(token,batch:true,completed:true) else{return}
            batchMessage=prompted ? "Запрос завершён. Нажми «Обновить все»." : "Apple уже обработала запрос. Нажми «Обновить все» или проверь разрешения ниже."
        }catch{
            guard review.finish(token,batch:true,completed:false) else{return}
            batchMessage=safeHealthError(error)
        }
    }
    private func requestMetricReview(_ type:HKSampleType,store:HKHealthStore)async throws {
        guard !batchRequested else{return}
        guard let token=review.begin(batch:false) else{return}
        defer{review.finish(token,batch:false,completed:true)}
        batchMessage="Ожидаем окно Apple…"
        do {
            let prompted=try await requestReview(Set<HKObjectType>([type]),store:store)
            batchMessage=prompted ? "Запрос завершён. При необходимости нажми показатель ещё раз." : "Apple уже обработала запрос к показателю."
        }catch{batchMessage=safeHealthError(error);throw error}
    }
    func refreshAll() async {
        guard HubHealthCapability.enabled else{batchMessage=HubHealthCapability.unavailable;return}
        guard !busy,batchRequested,HKHealthStore.isHealthDataAvailable() else{return}
        let token=UUID();generation=token;batchBusy=true;batchMessage="Обновление…"
        defer{if generation==token{batchBusy=false}}
        let hk=store ?? HKHealthStore();store=hk
        let supported=Self.supported();let lookup=Dictionary(uniqueKeysWithValues:supported.map{($0.0,$0.1)})
        for metric in PhysicalMetric.allCases {
            guard generation==token else{return}
            readings[metric]=nil
            guard let type=lookup[metric] else{status[metric]="Недоступно на устройстве";continue}
            status[metric]="Считывание…"
            await fetch(metric,type:type,store:hk,token:token)
        }
        guard generation==token else{return};batchMessage="Обновлено: \(readings.count) из \(PhysicalMetric.allCases.count) с доступными записями."
    }
    func refresh(_ metric:PhysicalMetric) async {
        guard HubHealthCapability.enabled else{status[metric]=HubHealthCapability.unavailable;return}
        guard !busy else{return}
        guard HKHealthStore.isHealthDataAvailable(),let type=Self.supported().first(where:{$0.0==metric})?.1 else{status[metric]="Недоступно на устройстве";return}
        let token=UUID();generation=token;inProgress=metric;readings[metric]=nil;status[metric]="Считывание…"
        defer{if generation==token{inProgress=nil}}
        let hk=store ?? HKHealthStore();store=hk
        do {
            // If not connected as a group, request only this selected metric.
            try await requestMetricReview(type,store:hk)
            guard generation==token else{return}
            await fetch(metric,type:type,store:hk,token:token)
        }catch{
            guard generation==token else{return};status[metric]=safeHealthError(error)
        }
    }
    func refreshTrend(_ metric:PhysicalMetric)async {
        guard HubHealthCapability.enabled else{trendStatus[metric]=HubHealthCapability.unavailable;return}
        guard !busy else{return}
        guard HKHealthStore.isHealthDataAvailable(),let type=Self.supported().first(where:{$0.0==metric})?.1 as? HKQuantityType else{trendStatus[metric]="График недоступен";return}
        let token=UUID();generation=token;inProgress=metric;trends[metric]=nil;trendStatus[metric]="Считывание…"
        defer{if generation==token{inProgress=nil}}
        let hk=store ?? HKHealthStore();store=hk
        do {
            // Same approved type; history fetched only by the explicit seven-day button.
            try await requestMetricReview(type,store:hk)
            guard generation==token else{return}
            let now=Date(),dates=MetricDay.dates(now:now)
            guard let start=dates.first,let today=dates.last else{return}
            let p=HKQuery.predicateForSamples(withStart:start,end:now,options:.strictStartDate)
            let d=HKStatisticsCollectionQueryDescriptor(predicate:.quantitySample(type:type,predicate:p),options:metric.isTotal ? .cumulativeSum:.discreteAverage,anchorDate:today,intervalComponents:DateComponents(day:1))
            let result=try await d.result(for:hk)
            guard generation==token else{return}
            var values:[Date:Double]=[:]
            for date in dates {
                let stat=result.statistics(for:date)
                let q=metric.isTotal ? stat?.sumQuantity():stat?.averageQuantity()
                if let v=q?.doubleValue(for:metric.unit){values[date]=v}
            }
            let series=MetricDay.series(dates,values:values)
            trends[metric]=series
            trendStatus[metric]=series.contains(where:{$0.value != nil}) ? (metric.isTotal ? "Сумма за день; сегодня неполный день":"Средние доступные записи за день") : "Нет доступных записей или разрешения"
        }catch{
            guard generation==token else{return};trendStatus[metric]=safeHealthError(error)
        }
    }
    private func fetch(_ metric:PhysicalMetric,type:HKSampleType,store:HKHealthStore,token:UUID)async{
        do {
            let reading=try await Self.get(metric,type,store:store)
            guard generation==token else{return}
            readings[metric]=reading
            // Apple intentionally does not distinguish denied read access from no records.
            status[metric]=reading==nil ? "Нет доступных записей или разрешения":"Из Apple Health"
        }catch{
            guard generation==token else{return};status[metric]=safeHealthError(error)
        }
    }
    static func get(_ metric:PhysicalMetric,_ type:HKSampleType,store:HKHealthStore,now:Date=Date())async throws->PhysicalReading? {
        guard HubHealthCapability.enabled else{throw CocoaError(.featureUnsupported)}
        let today=Calendar.current.startOfDay(for:now)
        let start=metric.isTotal || metric == .workouts ? today : (metric == .sleep ? now.addingTimeInterval(-86400):now.addingTimeInterval(-([PhysicalMetric.weight,.vo2].contains(metric) ? 30:7)*86400))
        let predicate=HKQuery.predicateForSamples(withStart:start,end:now,options:metric == .sleep ? []:.strictStartDate)
        if metric.isTotal,let qt=type as? HKQuantityType {
            let d=HKStatisticsQueryDescriptor(predicate:.quantitySample(type:qt,predicate:predicate),options:.cumulativeSum)
            let sum=try await d.result(for:store)?.sumQuantity()?.doubleValue(for:metric.unit)
            guard let sum,sum.isFinite,sum>=0 else{return nil}
            return PhysicalReading(value:metric.format(sum),sampleDate:nil)
        }
        if let qt=type as? HKQuantityType {
            let d=HKSampleQueryDescriptor(predicates:[.quantitySample(type:qt,predicate:predicate)],sortDescriptors:[SortDescriptor(\HKQuantitySample.endDate,order:.reverse)],limit:1)
            guard let row=try await d.result(for:store).first else{return nil}
            let n=row.quantity.doubleValue(for:metric.unit);guard n.isFinite,n>=0 else{return nil}
            return PhysicalReading(value:metric.format(n),sampleDate:row.endDate)
        }
        if metric == .sleep,let ct=type as? HKCategoryType {
            let d=HKSampleQueryDescriptor(predicates:[.categorySample(type:ct,predicate:predicate)],sortDescriptors:[SortDescriptor(\HKCategorySample.startDate)],limit:1001)
            let rows=try await d.result(for:store);guard rows.count<=1000 else{return nil}
            let asleep=Set([HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,HKCategoryValueSleepAnalysis.asleepCore.rawValue,HKCategoryValueSleepAnalysis.asleepDeep.rawValue,HKCategoryValueSleepAnalysis.asleepREM.rawValue])
            let ranges=rows.filter{asleep.contains($0.value) && $0.startDate<$0.endDate}.map{DateInterval(start:$0.startDate,end:$0.endDate)}
            guard !ranges.isEmpty else{return nil}
            let seconds=MetricIntervals.unionSeconds(ranges,in:DateInterval(start:start,end:now))
            guard seconds>0 else{return nil}
            let minutes=Int(seconds/60)
            return PhysicalReading(value:"\(minutes/60) ч \(minutes%60) мин",sampleDate:nil)
        }
        if metric == .workouts {
            let d=HKSampleQueryDescriptor(predicates:[.workout(predicate)],sortDescriptors:[SortDescriptor(\HKWorkout.startDate)],limit:1001)
            let rows=try await d.result(for:store);guard !rows.isEmpty,rows.count<=1000 else{return nil}
            return PhysicalReading(value:"\(rows.count) записей",sampleDate:nil)
        }
        return nil
    }
}
struct MetricWeekGraph:View {
    let metric:PhysicalMetric;let days:[MetricDay]
    var body:some View {
        let maximum=max(0.0001,days.compactMap(\.value).max() ?? 1)
        VStack(alignment:.leading,spacing:4){
            HStack(alignment:.bottom,spacing:2){
                ForEach(days){day in
                    VStack(spacing:2){Spacer(minLength:0)
                        if let value=day.value{Rectangle().fill(GraphiteTheme.ink).frame(height:max(1,CGFloat(value/maximum)*34))}
                        else{Rectangle().stroke(GraphiteTheme.dim,lineWidth:0.6).frame(height:2)}
                    }.frame(maxWidth:.infinity)
                    .accessibilityLabel(day.date.formatted(.dateTime.day().month())+", "+(day.value.map{metric.format($0)} ?? "нет записей"))
                }
            }.frame(height:36)
            HStack{Text(days.first?.date.formatted(.dateTime.day().month()) ?? "");Spacer();Text("Сегодня")}.font(.caption2)
            ForEach(days){day in HStack{Text(day.date.formatted(.dateTime.day().month()));Spacer();Text(day.value.map{metric.format($0)} ?? "—")}.font(.caption2)}
        }
    }
}
struct PhysicalMetricsView:View {
    let visible:Bool
    @StateObject private var model=PhysicalMetricsModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var expanded=false
    @State private var permissionHelp=false
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            if !visible || HubHealthPrivacy.protected(scenePhase) { Text("Личные данные скрыты").font(.caption) }
            else if !HubHealthCapability.enabled { Text(HubHealthCapability.unavailable).font(.caption) }
            else {
            Text("Один запрос на доступ к показателям. Только чтение, обновление по кнопке; данные не сохраняются.").font(.caption)
            HealthDisclosure("Показатели Apple Health",isExpanded:$expanded){
                VStack(alignment:.leading,spacing:8) {
                    Button{Task{await model.connect()}}label:{Label("Подключить показатели",systemImage:"link").frame(maxWidth:.infinity)}.buttonStyle(GraphiteActionStyle()).disabled(model.busy)
                    Button{Task{await model.refreshAll()}}label:{Label("Обновить все",systemImage:"arrow.clockwise").frame(maxWidth:.infinity)}.buttonStyle(.bordered).disabled(model.busy || !model.batchRequested)
                    if !model.batchMessage.isEmpty{Text(model.batchMessage).font(.caption2)}
                    if model.permissionPending{ProgressView().accessibilityLabel("Ожидаем ответ Apple")}
                    HealthDisclosure("Разрешения в штатном Здоровье",isExpanded:$permissionHelp){
                        VStack(alignment:.leading,spacing:5){
                            Text("В окне Apple включи нужные категории и нажми «Разрешить». Если Apple уже запомнила выбор, окно повторно не появится.").font(.caption2)
                            #if os(iOS)
                            Text("Открой штатное «Здоровье» → профиль → Конфиденциальность → Приложения → "+(Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String ?? "Macintosh")+". Выбери доступ и вернись сюда.").font(.caption2)
                            #else
                            Text("На Watch: Настройки → Здоровье → Приложения → "+(Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String ?? "Macintosh")+". Или проверь доступ в штатном «Здоровье» на iPhone.").font(.caption2)
                            #endif
                            Text("Приложение не может само включать системные разрешения. После выбора нажми «Обновить все».").font(.caption2)
                        }.padding(.top,4)
                    }
                    ForEach(PhysicalMetric.allCases){m in
                        VStack(alignment:.leading,spacing:4){
                            HStack{Text(m.title).font(.system(.caption,design:.monospaced)).bold();Spacer(minLength:2)}
                            Text(m.context).font(.caption2)
                            if let r=model.readings[m]{Text(r.value).font(.system(.title3,design:.monospaced)).bold();if let d=r.sampleDate{Text(d.formatted(date:.abbreviated,time:.shortened)).font(.caption2)}}
                            if let s=model.status[m]{Text(s).font(.caption2)}
                            Button{Task{await model.refresh(m)}}label:{Label(model.readings[m]==nil ? "Показать":"Обновить",systemImage:"arrow.clockwise")}.buttonStyle(.bordered).disabled(model.busy).accessibilityLabel("Показать: "+m.title)
                            if m.quantity != nil{
                                Button{Task{await model.refreshTrend(m)}}label:{Label("7 дней",systemImage:"chart.bar")}.buttonStyle(.bordered).disabled(model.busy).accessibilityLabel("График 7 дней: "+m.title)
                                if let status=model.trendStatus[m]{Text(status).font(.caption2)}
                                if let values=model.trends[m],values.contains(where:{$0.value != nil}){MetricWeekGraph(metric:m,days:values)}
                            }
                        }.padding(6).frame(maxWidth:.infinity,alignment:.leading).overlay(Rectangle().stroke(GraphiteTheme.dim,lineWidth:0.6))
                    }
                    Button("Скрыть и забыть показания"){model.clear();expanded=false}.buttonStyle(.bordered)
                    Text("Отсутствие записей не означает норму или отказ доступа. Показания отражают записи, а не измерения в реальном времени.").font(.caption2)
                }.padding(.top,5)
            }
            }
        }
        .onChange(of:scenePhase,initial:true){_,phase in if HubHealthPrivacy.protected(phase){model.clear()}}
        .privacySensitive()
        .onChange(of:expanded){_,value in if !value{model.clear()}}
        .onChange(of:visible){_,value in if !value{model.clear()}}
        .onDisappear{model.clear()}
    }
}
#endif

enum HubHealthCapability {
    #if HUB_HEALTHKIT_ENABLED
    static let enabled=true
    #else
    static let enabled=false
    #endif
    static let unavailable="Apple Health для нового приложения требует отдельного подключения и разрешения. В этой проверочной сборке доступ выключен."
}
// The only HealthKit write is one manually chosen existing mood check-in.
// This pure mapping is also tested on macOS, without HealthKit or user records.
enum MoodExportMapping {
    static func valence(_ score:Int)->Double? {
        guard (0...4).contains(score) else{return nil}
        return (Double(score)-2.0)/2.0
    }
    static func syncIdentifier(_ id:UUID)->String{"macintosh-health-mood-"+id.uuidString.lowercased()}
}
#if os(iOS) || os(watchOS)
@available(iOS 18.0,watchOS 11.0,*)
struct MoodExportButton:View {
    let entry:CheckIn
    @State private var confirmation=false
    @State private var busy=false
    @State private var sent=false
    @State private var status=""
    var body:some View {
        VStack(alignment:.leading,spacing:4){
            Button{confirmation=true}label:{Label(sent ? "Отправлено":"В Apple Health",systemImage:sent ? "checkmark":"arrow.up.right.square")}
                .buttonStyle(.bordered).disabled(busy || sent)
            if !status.isEmpty{Text(status).font(.caption2)}
        }.alert("Сохранить отметку настроения?",isPresented:$confirmation){
            Button("Отмена",role:.cancel){}
            Button("В Apple Health"){Task{await send()}}
        }message:{
            Text(moodNames[entry.mood]+" · "+entry.time.formatted(date:.abbreviated,time:.shortened)+". Будут отправлены только время и оценка настроения, без заметок, остальных шкал и показателей. Запись настроения по шкале −1…+1: "+String(format:"%.1f",MoodExportMapping.valence(entry.mood) ?? 0))
        }
    }
    @MainActor private func send()async {
        guard HubHealthCapability.enabled else{status=HubHealthCapability.unavailable;return}
        guard !busy,!sent,let valence=MoodExportMapping.valence(entry.mood),entry.time<=Date() else{return}
        guard HKHealthStore.isHealthDataAvailable() else{status="Apple Health недоступно";return}
        busy=true;status="";defer{busy=false}
        let store=HKHealthStore();let type=HKObjectType.stateOfMindType()
        do {
            // Exactly one write type; no reads, no sensor copies, no background sync.
            try await store.requestAuthorization(toShare:[type],read:[])
            guard store.authorizationStatus(for:type) == .sharingAuthorized else{status="Нет разрешения на запись настроения";return}
            // Apple-documented sync keys give idempotence for repeated manual export
            // of the same stable check-in from this app source. Version never increases.
            let metadata:[String:Any]=[HKMetadataKeySyncIdentifier:MoodExportMapping.syncIdentifier(entry.id),HKMetadataKeySyncVersion:NSNumber(value:1),HKMetadataKeyWasUserEntered:true]
            let sample=HKStateOfMind(date:entry.time,kind:.momentaryEmotion,valence:valence,labels:[],associations:[],metadata:metadata)
            try await store.save(sample)
            sent=true;status="Отметка отправлена в Apple Health"
        }catch{status=safeHealthError(error)}
    }
}
#endif

// Hide at the first inactive transition, including lock/app-switcher and
// temporary Apple permission UI. Keep the underlying editor state mounted.
enum HubHealthPrivacy {
    static func protected(_ phase:ScenePhase)->Bool {phase != .active}
}
struct HubHealthPrivacyCover:View {
    var body:some View {
        ZStack {
            Color(white:0.11).ignoresSafeArea()
            Label("Личные данные скрыты",systemImage:"lock.shield")
                .font(.system(.headline,design:.monospaced))
                .foregroundStyle(Color(white:0.92))
                .multilineTextAlignment(.center)
                .padding()
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
         .accessibilityElement(children:.ignore).accessibilityLabel("Личные данные скрыты")
    }
}
struct HubHealthView:View {
    @ObservedObject var store:JournalStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClose=false
    @State private var mood:Int?=nil
    @State private var anxiety:Int?=nil
    @State private var energy:Int?=nil
    @State private var wellbeing:Int?=nil
    @State private var symptoms:Set<String>=[]
    @State private var note=""
    @State private var details=false
    @State private var history=false
    @State private var historyLimit=20
    @State private var hidden=true
    @State private var status=""
    @State private var confirmClear=false
    @State private var deleteID:UUID?
    @State private var confirmDelete=false
    init(store:JournalStore,revealDemo:Bool=false){
        self.store=store
        _hidden=State(initialValue:!(store.demo && revealDemo))
        _history=State(initialValue:store.demo && revealDemo)
    }
    #if !os(watchOS)
    @State private var document:JournalDocument?
    @State private var exporting=false
    @State private var importing=false
    @State private var importEntries:[CheckIn]=[]
    @State private var importPlan:HubHealthImportPlan?
    @State private var confirmImport=false
    #endif
    private var hasDraft:Bool {mood != nil || anxiety != nil || energy != nil || wellbeing != nil || !symptoms.isEmpty || !note.isEmpty}
    var body:some View {
        ScrollView{
            VStack(alignment:.leading,spacing:13){
                HStack{
                    Spacer()
                    Button {if hasDraft{confirmClose=true}else{dismiss()}} label:{Label("Закрыть",systemImage:"xmark").frame(minHeight:44)}.buttonStyle(.bordered)
                }
                HStack{
                    VStack(alignment:.leading,spacing:2){
                        Text("HEALTH").font(.system(size:11,weight:.bold,design:.monospaced)).tracking(1)
                        Text("Как ты сейчас?").font(.system(.title2,design:.monospaced).weight(.bold))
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
                        if !hidden{
                            let today=JournalInsights.calculate(entries:store.journal.checkIns,period:1)
                            if let recent=today.latest{
                                Text("Сегодня: \(today.count) · "+recent.formatted(date:.omitted,time:.shortened)).font(.caption)
                            }else{Text("Сегодня ещё нет отметок").font(.caption)}
                        }
                        #if os(macOS)
                        HStack(spacing:5){ForEach(0..<5){i in MoodButton(index:i,selected:mood==i){mood=i}}}
                        #else
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:64),spacing:5)],spacing:5){ForEach(0..<5){i in MoodButton(index:i,selected:mood==i){mood=i}}}
                        #endif
                        Button{_ = save()}label:{Text("Сохранить отметку").font(.system(.body,design:.monospaced)).frame(maxWidth:.infinity,minHeight:44)}
                           .buttonStyle(GraphiteActionStyle()).disabled(mood==nil)
                        HealthDisclosure("Дополнительно",isExpanded:$details){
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
                RetroPanel(title:"02 / ПОКАЗАТЕЛИ"){
                    #if os(iOS) || os(watchOS)
                    PhysicalMetricsView(visible:!hidden)
                    #else
                    Text("Apple Health доступно на поддерживаемых iPhone и Watch. Здесь только личный локальный журнал.").font(.caption)
                    #endif
                }
                RetroPanel(title:"03 / ИСТОРИЯ"){
                    VStack(alignment:.leading,spacing:9){
                        if hidden{Text("Личные данные скрыты").font(.caption)}
                        else{
                            HealthDisclosure("История и график",isExpanded:$history){
                                VStack(alignment:.leading,spacing:8){
                                    MoodTrend(entries:store.journal.checkIns)
                                    ForEach(Array(store.journal.checkIns.sorted{$0.time>$1.time}.prefix(historyLimit))){entry in
                                        VStack(alignment:.leading,spacing:2){
                                            HStack{
                                                Text(moodNames[entry.mood]).font(.system(size:12,weight:.bold,design:.monospaced))
                                                Spacer()
                                                Button{deleteID=entry.id;confirmDelete=true}label:{Image(systemName:"trash").frame(minWidth:44,minHeight:44)}.buttonStyle(.plain).accessibilityLabel("Удалить отметку")
                                            }
                                            Text(entry.time.formatted(date:.abbreviated,time:.shortened)).font(.caption)
                                            let metrics=[entry.anxiety.map{"Тревога: "+String($0)},entry.energy.map{"Энергия: "+String($0)},entry.wellbeing.map{"Самочувствие: "+String($0)}].compactMap{$0}
                                            if !metrics.isEmpty{Text(metrics.joined(separator:" · ")).font(.caption)}
                                            if !entry.symptoms.isEmpty{Text(entry.symptoms.joined(separator:", ")).font(.caption)}
                                            if !entry.note.isEmpty{Text(entry.note).font(.caption)}
                                            #if os(iOS) || os(watchOS)
                                            if !store.demo{
                                                if store.journal.importedIDs.contains(entry.id) {
                                                    Text("Перенесено из другого приложения. Повторная отправка в Apple Health отключена.").font(.caption2)
                                                } else if HubHealthCapability.enabled {
                                                    if #available(iOS 18.0,watchOS 11.0,*){MoodExportButton(entry:entry)}
                                                    else{Text("Запись в Apple Health требует iOS 18 / watchOS 11").font(.caption2)}
                                                }
                                            }
                                            #endif
                                        }.padding(6).overlay(Rectangle().stroke(GraphiteTheme.dim,lineWidth:0.6))
                                    }
                                    if store.journal.checkIns.count>historyLimit {
                                        Button("Ещё 20 отметок"){historyLimit=min(store.journal.checkIns.count,historyLimit+20)}.buttonStyle(.bordered)
                                    }
                                }.padding(.top,7)
                            }.font(.caption)
                        }
                        #if !os(watchOS)
                        Button{importing=true}label:{Text("Перенести журнал из файла…").frame(minHeight:44)}.buttonStyle(.bordered).disabled(store.demo)
                        Text("В прежнем Health: История → Экспорт JSON → На моём iPhone. Здесь выберите этот файл; исходный журнал не меняется.").font(.caption)
                        Button{do{document=JournalDocument(data:try store.exportData());exporting=true}catch{status="Экспорт недоступен"}}label:{Text("Экспорт JSON…").frame(minHeight:44)}.buttonStyle(.bordered).disabled(hidden || store.demo)
                        Text("JSON не зашифрован. Выберите локальную защищённую папку, не общий доступ.").font(.caption2)
                        #else
                        Text("Watch хранит свой журнал отдельно. Перенос JSON возможен на iPhone; старое Watch-приложение не изменяется.").font(.caption2)
                        #endif
                        Button("Удалить все данные…",role:.destructive){confirmClear=true}.buttonStyle(.bordered).disabled(hidden || store.demo)
                    }
                }
                if let error=store.error{Text(error).font(.caption).foregroundStyle(GraphiteTheme.ink)}
                if !status.isEmpty{Text(status).font(.caption)}
                Text(HubHealthCapability.enabled ? "Личные наблюдения, не диагноз. Нет автоматической отправки или синхронизации. Сохранение выбранной отметки в Apple Health — только по подтверждению." : "Личные наблюдения, не диагноз. Записи остаются на устройстве. Подключение Apple Health в этой сборке выключено.").font(.caption)
            }.padding(14).foregroundStyle(GraphiteTheme.ink)
        }
        .background(GraphiteTheme.canvas.ignoresSafeArea())
        .preferredColorScheme(.light)
        .privacySensitive()
        .accessibilityHidden(HubHealthPrivacy.protected(scenePhase))
        .allowsHitTesting(!HubHealthPrivacy.protected(scenePhase))
        .overlay {
            if HubHealthPrivacy.protected(scenePhase) { HubHealthPrivacyCover() }
        }
        // No animated/fading transition may reveal the previous health frame.
        .transaction { if HubHealthPrivacy.protected(scenePhase){$0.animation=nil;$0.disablesAnimations=true} }
        .onChange(of:scenePhase,initial:true){_,phase in
            if HubHealthPrivacy.protected(phase){hidden=true}
        }
        .interactiveDismissDisabled(hasDraft)
        .confirmationDialog("Несохранённая отметка",isPresented:$confirmClose,titleVisibility:.visible){
            Button("Сохранить и закрыть"){if save(){dismiss()}}.disabled(mood==nil)
            Button("Отбросить",role:.destructive){dismiss()}
            Button("Продолжить",role:.cancel){}
        }message:{Text("Отметка не записана, пока вы не нажали «Сохранить».")}
        #if os(macOS)
        .frame(minWidth:500,minHeight:460)
        #endif
        .alert("Удалить запись без возможности восстановления?",isPresented:$confirmDelete){
            Button("Отмена",role:.cancel){deleteID=nil}; Button("Удалить",role:.destructive){if let id=deleteID,store.remove(id:id){status="Запись удалена"};deleteID=nil}
        }
        .alert("Удалить весь локальный журнал?",isPresented:$confirmClear){
            Button("Отмена",role:.cancel){};Button("Удалить всё",role:.destructive){if store.clear(){status="Локальный журнал удалён";mood=nil;anxiety=nil;energy=nil;wellbeing=nil;note="";symptoms=[];details=false;history=false}}
        }message:{Text("Это действие необратимо. Ранее экспортированные копии не удаляются.")}
        #if !os(watchOS)
        .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:"Graphite-Hub-Health-Journal"){result in
            switch result{case .success:status="Экспорт сохранён в выбранном месте";case .failure:status="Экспорт не завершён"}
            document=nil
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json],allowsMultipleSelection:false){result in
            do{
                guard let url=try result.get().first else{throw CocoaError(.fileReadUnknown)}
                let scoped=url.startAccessingSecurityScopedResource();defer{if scoped{url.stopAccessingSecurityScopedResource()}}
                let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
                guard info.isRegularFile==true,info.isSymbolicLink != true,let size=info.fileSize,size>0,size<=JournalSchema.maxBytes else{throw CocoaError(.fileReadCorruptFile)}
                importEntries=try HubHealthImport.decode(try HubHealthImport.readChosenFile(url,expectedSize:size))
                importPlan=try store.importPlan(importEntries);confirmImport=true
            }catch{importEntries=[];importPlan=nil;status="Импорт не выполнен. Допустим собственный JSON журнала v2/v3 до 4 МиБ. Данные не изменены."}
        }
        .alert("Добавить отметки из выбранного файла?",isPresented:$confirmImport){
            Button("Отмена",role:.cancel){importEntries=[];importPlan=nil}
            Button("Добавить без замены"){
                if let plan=importPlan,store.applyImport(importEntries,confirmed:plan){status="Добавлено: "+String(plan.additions.count)+". Старое приложение не изменено."}
                importEntries=[];importPlan=nil
            }
        }message:{
            if let plan=importPlan{
                Text("Новых: "+String(plan.additions.count)+". Уже есть: "+String(plan.duplicates)+". Конфликтов (не заменяются): "+String(plan.conflicts)+". Перенесённые отметки нельзя повторно отправить в Apple Health. Исходный файл не удаляется.")
            }
        }
        .onDisappear{importEntries=[];importPlan=nil;document=nil}
        #endif
    }
    var symptomPicker:some View{
        LazyVGrid(columns:[GridItem(.adaptive(minimum:105),spacing:4)],spacing:4){
            ForEach(symptomNames,id:\.self){s in
                Button{if symptoms.contains(s){symptoms.remove(s)}else{symptoms.insert(s)}}label:{
                    Text((symptoms.contains(s) ? "■ ":"□ ")+s).font(.system(.caption2,design:.monospaced)).frame(maxWidth:.infinity,minHeight:44).background(GraphiteTheme.paper).overlay(Rectangle().stroke(GraphiteTheme.ink,lineWidth:1))
                }.buttonStyle(.plain).accessibilityLabel(s).accessibilityAddTraits(symptoms.contains(s) ? .isSelected:[])
            }
        }
    }
    @discardableResult func save()->Bool{
        guard let mood else{return false}
        guard note.count<=4_000 else{status="Заметка длиннее 4 000 символов. Сократи текст; ничего не записано.";return false}
        if store.add(CheckIn(mood:mood,anxiety:anxiety,energy:energy,wellbeing:wellbeing,symptoms:symptoms.sorted(),note:note)){
            self.mood=nil;anxiety=nil;energy=nil;wellbeing=nil;symptoms=[];note="";details=false;status="Отметка сохранена ✓";return true
        }
        return false
    }
}

// The StateObject is constructed only in the explicitly opened Health module.
struct HubHealthRoot:View {
    @StateObject private var store=JournalStore()
    var body:some View { HubHealthView(store:store) }
}
