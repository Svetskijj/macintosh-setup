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
    var version = 2
    var checkIns: [CheckIn] = []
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
        return canonicalHome.appendingPathComponent(relative,isDirectory:true).appendingPathComponent("MacintoshHealth.LocalJournalV2",isDirectory:true).standardizedFileURL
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
        let chosen=override ?? (try? JournalPaths.publicFolder())
        folder=chosen ?? FileManager.default.temporaryDirectory.appendingPathComponent("MacintoshHealthUnavailable",isDirectory:true)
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
            try JournalPaths.validateFolder(folder,allowMissing:false)
            if try JournalPaths.validateFile(file,allowMissing:true){try FileManager.default.removeItem(at:file)}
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
        let status=try await store.statusForAuthorizationRequest(toShare:[],read:read)
        if status == .unnecessary{return false}
        try await store.requestAuthorization(toShare:[],read:read)
        return true
    }
    func connect() async {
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
    @StateObject private var model=PhysicalMetricsModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var expanded=false
    @State private var permissionHelp=false
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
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
                            Text("Открой штатное «Здоровье» → профиль → Конфиденциальность → Приложения → Macintosh Health. Выбери доступ к нужным категориям и вернись сюда.").font(.caption2)
                            #else
                            Text("На Watch: Настройки → Здоровье → Приложения → Macintosh Health. Или проверь доступ в штатном «Здоровье» на iPhone.").font(.caption2)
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
        .onChange(of:scenePhase){_,phase in if phase == .background{model.clear()}}
        .privacySensitive()
        .onChange(of:expanded){_,value in if !value{model.clear()}}
        .onDisappear{model.clear()}
    }
}
#endif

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
    @State private var historyLimit=20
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
                        Button{save()}label:{Text("Сохранить отметку").font(.system(.body,design:.monospaced)).frame(maxWidth:.infinity,minHeight:34)}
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
                    if hidden{Text("Личные данные скрыты").font(.caption)}else{PhysicalMetricsView()}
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
                                                Button{deleteID=entry.id;confirmDelete=true}label:{Image(systemName:"trash")}.buttonStyle(.plain).accessibilityLabel("Удалить отметку")
                                            }
                                            Text(entry.time.formatted(date:.abbreviated,time:.shortened)).font(.caption)
                                            let metrics=[entry.anxiety.map{"Тревога: "+String($0)},entry.energy.map{"Энергия: "+String($0)},entry.wellbeing.map{"Самочувствие: "+String($0)}].compactMap{$0}
                                            if !metrics.isEmpty{Text(metrics.joined(separator:" · ")).font(.caption)}
                                            if !entry.symptoms.isEmpty{Text(entry.symptoms.joined(separator:", ")).font(.caption)}
                                            if !entry.note.isEmpty{Text(entry.note).font(.caption)}
                                            #if os(iOS) || os(watchOS)
                                            if !store.demo{
                                                if #available(iOS 18.0,watchOS 11.0,*){MoodExportButton(entry:entry)}
                                                else{Text("Запись в Apple Health требует iOS 18 / watchOS 11").font(.caption2)}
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
                        Button("Экспорт JSON…"){do{document=JournalDocument(data:try store.exportData());exporting=true}catch{status="Экспорт недоступен"}}.buttonStyle(.bordered).disabled(hidden || store.demo)
                        Text("Экспорт создаёт отдельную незашифрованную копию в выбранном месте.").font(.caption)
                        #endif
                        Button("Удалить все данные…",role:.destructive){confirmClear=true}.buttonStyle(.bordered)
                    }
                }
                if let error=store.error{Text(error).font(.caption).foregroundStyle(GraphiteTheme.ink)}
                if !status.isEmpty{Text(status).font(.caption)}
                Text("Личные наблюдения, не диагноз и не медицинский совет. Нет автоматических оценок риска, отправки или синхронизации. По отдельному подтверждению можно сохранить выбранную отметку настроения в Apple Health.").font(.caption)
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
        let folder:URL?
        if demo{
            guard let temp=try? JournalPaths.canonicalExisting(FileManager.default.temporaryDirectory) else{print("Demo storage unavailable");exit(1)}
            folder=temp.appendingPathComponent("MacintoshHealthDemo-"+UUID().uuidString,isDirectory:true)
        }else{folder=nil}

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
        precondition(ActionContrast.ratio(ActionContrast.enabledInk,ActionContrast.enabledPaper)>7)
        precondition(ActionContrast.ratio(ActionContrast.enabledInk,ActionContrast.pressedPaper)>7)
        precondition(ActionContrast.ratio(ActionContrast.disabledInk,ActionContrast.disabledPaper)>7)
        print("PASS: explicit primary button contrast >7:1 enabled/pressed/disabled")

        var reviewGate=HealthPermissionReview()
        let pendingReview=reviewGate.begin(batch:true)!
        precondition(reviewGate.begin(batch:true)==nil)
        reviewGate.dataHidden()
        precondition(reviewGate.pending==pendingReview && !reviewGate.batchReviewCompleted)
        precondition(reviewGate.finish(UUID(),batch:true,completed:true)==false)
        precondition(reviewGate.finish(pendingReview,batch:true,completed:true))
        precondition(reviewGate.pending==nil && reviewGate.batchReviewCompleted)
        let failedReview=reviewGate.begin(batch:true)!
        reviewGate.dataHidden()
        precondition(reviewGate.finish(failedReview,batch:true,completed:false) && !reviewGate.batchReviewCompleted)
        print("PASS: native permission-sheet completion survives data hide/background; duplicate/stale callbacks rejected (synthetic only)")

        let trendNow=Date(timeIntervalSince1970:1_800_000_000)
        let trendDays=MetricDay.dates(now:trendNow)
        precondition(trendDays.count==7 && trendDays.last==Calendar.current.startOfDay(for:trendNow))
        let trend=MetricDay.series(trendDays,values:[trendDays[0]:0,trendDays[1]:12,trendDays[2]:Double.nan,trendDays[3]:-1])
        precondition(trend[0].value==0 && trend[1].value==12 && trend[2].value==nil && trend[3].value==nil && trend[6].value==nil)
        print("PASS: seven-day chart preserves zeros, excludes invalid data and leaves missing days blank (synthetic only)")

        precondition(MetricReadPlan.approved.count==15)
        let plan=MetricReadPlan.validated([("steps","sample.steps"),("pulse","sample.pulse"),("steps","sample.steps"),("sleep",nil),("unknown","sample.unknown"),("weight","sample.pulse")])
        precondition(plan==["steps","pulse"])
        precondition(MetricReadPlan.validated(MetricReadPlan.approved.sorted().map{($0,"synthetic."+$0)}).count==15)
        print("PASS: consolidated read-only allowlist, unsupported exclusion, identifier deduplication (synthetic only)")

        precondition((0...4).compactMap{MoodExportMapping.valence($0)} == [-1,-0.5,0,0.5,1])
        precondition(MoodExportMapping.valence(-1)==nil && MoodExportMapping.valence(5)==nil)
        let testID=UUID(uuidString:"11111111-2222-3333-4444-555555555555")!
        precondition(MoodExportMapping.syncIdentifier(testID)==MoodExportMapping.syncIdentifier(testID))
        precondition(MoodExportMapping.syncIdentifier(testID) != MoodExportMapping.syncIdentifier(UUID()))
        print("PASS: five-level mood mapping and stable export identity (synthetic only)")

        let sampleEpoch=Date(timeIntervalSince1970:0)
        func interval(_ a:Double,_ b:Double)->DateInterval {DateInterval(start:sampleEpoch.addingTimeInterval(a),end:sampleEpoch.addingTimeInterval(b))}
        precondition(MetricIntervals.unionSeconds([interval(-10,30),interval(20,50),interval(50,60),interval(80,120),interval(200,300)],in:interval(0,100))==80)
        precondition(MetricIntervals.unionSeconds([],in:interval(0,100))==0)
        print("PASS: sleep interval clipping and overlap deduplication (synthetic only)")

        var cal=Calendar(identifier:.gregorian);cal.timeZone=TimeZone(secondsFromGMT:0)!
        let now=Date(timeIntervalSince1970:1_800_000_000)
        let start=cal.startOfDay(for:now)
        let prev=cal.date(byAdding:.day,value:-1,to:start)!
        let old=cal.date(byAdding:.day,value:-8,to:start)!
        let sample=[CheckIn(time:start,mood:2,anxiety:nil,energy:4),CheckIn(time:start.addingTimeInterval(60),mood:4,anxiety:2,energy:nil),CheckIn(time:prev,mood:0,wellbeing:3),CheckIn(time:old,mood:4),CheckIn(time:now.addingTimeInterval(10),mood:4)]
        let summary=JournalInsights.calculate(entries:sample,period:7,now:now,calendar:cal)
        precondition(summary.count==3 && summary.activeDays==2 && summary.days.count==7)
        precondition(summary.days.last?.mood==4 && summary.days[5].mood==1 && summary.days[0].mood==nil)
        precondition(summary.mood==3 && summary.anxiety==2 && summary.energy==4 && summary.wellbeing==3)
        precondition(JournalInsights.calculate(entries:[],period:30,now:now,calendar:cal).mood==nil)
        let folder=(try! JournalPaths.canonicalExisting(FileManager.default.temporaryDirectory)).appendingPathComponent("MacintoshHealthTest-"+UUID().uuidString,isDirectory:true)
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
        // A linked folder, linked/broken journal and folder swapped after open must fail closed.
        let sandbox=folder.appendingPathComponent("link-fixtures",isDirectory:true)
        let outside=sandbox.appendingPathComponent("outside",isDirectory:true)
        try! FileManager.default.createDirectory(at:outside,withIntermediateDirectories:true,attributes:[.posixPermissions:0o755])
        let sentinel=outside.appendingPathComponent("sentinel")
        let marker=Data("SYNTHETIC OUTSIDE".utf8);try! marker.write(to:sentinel)
        let beforeMode=(try! FileManager.default.attributesOfItem(atPath:outside.path)[.posixPermissions] as! NSNumber).intValue
        let linkedFolder=sandbox.appendingPathComponent("linked-folder",isDirectory:true)
        try! FileManager.default.createSymbolicLink(at:linkedFolder,withDestinationURL:outside)
        let blockedFolder=JournalStore(folder:linkedFolder,demo:true)
        precondition(blockedFolder.error != nil && !blockedFolder.add(synthetic) && !blockedFolder.clear())
        precondition((try! Data(contentsOf:sentinel))==marker && !FileManager.default.fileExists(atPath:outside.appendingPathComponent("journal.json").path))
        precondition((try! FileManager.default.attributesOfItem(atPath:outside.path)[.posixPermissions] as! NSNumber).intValue==beforeMode)
        let safeFolder=sandbox.appendingPathComponent("own",isDirectory:true)
        try! FileManager.default.createDirectory(at:safeFolder,withIntermediateDirectories:true)
        let linkedFile=safeFolder.appendingPathComponent("journal.json")
        try! FileManager.default.createSymbolicLink(at:linkedFile,withDestinationURL:sentinel)
        let blockedFile=JournalStore(folder:safeFolder,demo:true)
        precondition(blockedFile.error != nil && !blockedFile.add(synthetic) && !blockedFile.clear())
        precondition((try! Data(contentsOf:sentinel))==marker)
        let brokenFolder=sandbox.appendingPathComponent("broken",isDirectory:true)
        try! FileManager.default.createDirectory(at:brokenFolder,withIntermediateDirectories:true)
        let missingTarget=outside.appendingPathComponent("does-not-exist")
        try! FileManager.default.createSymbolicLink(at:brokenFolder.appendingPathComponent("journal.json"),withDestinationURL:missingTarget)
        let brokenStore=JournalStore(folder:brokenFolder,demo:true)
        precondition(brokenStore.error != nil && !brokenStore.add(synthetic) && !brokenStore.clear() && !FileManager.default.fileExists(atPath:missingTarget.path))
        let swap=sandbox.appendingPathComponent("swap",isDirectory:true)
        let swapStore=JournalStore(folder:swap,demo:true);precondition(swapStore.error==nil)
        try! FileManager.default.moveItem(at:swap,to:sandbox.appendingPathComponent("swap-original"))
        try! FileManager.default.createSymbolicLink(at:swap,withDestinationURL:outside)
        precondition(!swapStore.add(synthetic) && !swapStore.clear())
        precondition((try! Data(contentsOf:sentinel))==marker && !FileManager.default.fileExists(atPath:outside.appendingPathComponent("journal.json").path))
        print("PASS — synthetic generic journal, ordinary check-in reload/export, unknown schema rejection, linked folder/file, unchanged outside mode/data and post-open path swap rejection; no real records touched.")
    }
    #endif
}
