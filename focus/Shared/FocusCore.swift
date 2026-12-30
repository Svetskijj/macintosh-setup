import Foundation

enum FocusProblem:Error {case malformed,limit,conflict,notFound,activeTimer,storage}
enum FocusLanguage:String {case english,russian
    init(_ locale:Locale){self=locale.language.languageCode?.identifier=="ru" ? .russian:.english}
    func text(_ en:String,_ ru:String)->String{self == .russian ? ru:en}
}
enum FocusRoute:String,CaseIterable,Hashable {
    case home,inbox,projects,notes,archive,settings,focus
    static func parse(_ url:URL)->Self?{
        guard let c=URLComponents(url:url,resolvingAgainstBaseURL:false),
              c.scheme=="macintoshfocusqa",c.user==nil,c.password==nil,c.port==nil,c.query==nil,c.fragment==nil,
              c.path.isEmpty || c.path=="/",let host=c.host else{return nil}
        return Self(rawValue:host)
    }
}
enum FocusTaskState:String,Codable,CaseIterable {case inbox,ready,done,archived
    func label(_ lang:FocusLanguage)->String{switch self{
        case .inbox:lang.text("Inbox","Входящие")
        case .ready:lang.text("Ready","К работе")
        case .done:lang.text("Done","Готово")
        case .archived:lang.text("Archived","Архив")
    }}
}
enum FocusDraftKind:String,Codable {case project,task,note}
struct FocusProject:Codable,Equatable,Identifiable{
    var id=UUID();var title:String;var detail:String;var archived=false
    var created:Date;var modified:Date
}
struct FocusTask:Codable,Equatable,Identifiable{
    var id=UUID();var title:String;var detail:String;var projectID:UUID?;var state:FocusTaskState = .inbox
    var created:Date;var modified:Date
}
struct FocusNote:Codable,Equatable,Identifiable{
    var id=UUID();var title:String;var text:String;var projectID:UUID?;var tags:[String]=[];var pinned=false;var archived=false
    var created:Date;var modified:Date
}
struct FocusDraft:Codable,Equatable,Identifiable{
    var id=UUID();var kind:FocusDraftKind;var title="";var body="";var projectID:UUID?;var editing=false
    var valid:Bool {title.count<=FocusBook.maxTitle && body.count<=FocusBook.maxBody &&
        title.utf8.count<=FocusBook.maxTitle*4 && body.utf8.count<=FocusBook.maxBody*4}
    var canSave:Bool{valid && !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
    func data()throws->Data{guard valid else{throw FocusProblem.limit};return try JSONEncoder().encode(self)}
    static func decode(_ data:Data)throws->Self{
        guard data.count<=FocusBook.maxDraftBytes else{throw FocusProblem.limit}
        let result=try JSONDecoder().decode(Self.self,from:data)
        guard result.valid else{throw FocusProblem.malformed};return result
    }
}
struct FocusCycle:Codable,Equatable{
    var session=Session()
    var linkedTaskID:UUID?
}
struct FocusCompletion:Codable,Equatable,Identifiable{
    let id:UUID;let completedAt:Date;let kind:Session.Kind;let taskID:UUID?
}
struct FocusArchive:Codable,Equatable{
    let format:String
    let schemaVersion:Int
    var projects:[FocusProject];var tasks:[FocusTask];var notes:[FocusNote]
    init(projects:[FocusProject]=[],tasks:[FocusTask]=[],notes:[FocusNote]=[]){
        format="macintosh-focus";schemaVersion=1;self.projects=projects;self.tasks=tasks;self.notes=notes
    }
    func validate()throws{
        guard format=="macintosh-focus",schemaVersion==1 else{throw FocusProblem.malformed}
        try FocusBook.validateRecords(projects:projects,tasks:tasks,notes:notes)
    }
    func data()throws->Data{
        try validate();let e=JSONEncoder();e.outputFormatting=[.sortedKeys]
        let bytes=try e.encode(self);guard bytes.count<=FocusBook.maxBytes else{throw FocusProblem.limit};return bytes
    }
    static func decode(_ data:Data)throws->Self{
        guard !data.isEmpty,data.count<=FocusBook.maxBytes else{throw FocusProblem.limit}
        let root=try JSONSerialization.jsonObject(with:data)
        guard let fields=root as? [String:Any] else{throw FocusProblem.malformed}
        if fields["format"] as? String=="macintosh-focus"{
            let result=try JSONDecoder().decode(Self.self,from:data);try result.validate();return result
        }
        // Explicit interoperability with the existing neutral 0.21 Notes export.
        // Never reads another app's container. Only the chosen file's records.
        if fields["schemaVersion"] as? Int==2,fields["notes"] != nil,fields["format"]==nil{
            let old=try JSONDecoder().decode(LegacyNotes.self,from:data)
            guard old.schemaVersion==2,old.notes.count<=FocusBook.maxNotes else{throw FocusProblem.limit}
            let mapped=old.notes.map{n in
                FocusNote(id:n.id,title:n.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ?
                    String(n.text.split(whereSeparator:\.isNewline).first.map(String.init)?.prefix(FocusBook.maxTitle) ?? "Untitled") : n.title,
                    text:n.text,projectID:nil,tags:n.tags,pinned:n.pinned,archived:n.archived,created:n.created,modified:n.modified)
            }
            let result=Self(notes:mapped);try result.validate();return result
        }
        throw FocusProblem.malformed
    }
    private struct LegacyNotes:Decodable{let schemaVersion:Int;let notes:[LegacyNote]}
    private struct LegacyNote:Decodable{
        let id:UUID;let title:String;let text:String;let tags:[String];let pinned:Bool;let archived:Bool;let created:Date;let modified:Date
    }
}
struct FocusBook:Codable,Equatable{
    static let maxBytes=1_048_576,maxDraftBytes=131_072,maxTitle=160,maxBody=20_000
    static let maxProjects=60,maxTasks=250,maxNotes=100,maxHistory=200
    var schemaVersion=1
    var projects:[FocusProject]=[]
    var tasks:[FocusTask]=[]
    var notes:[FocusNote]=[]
    var nextTaskID:UUID?
    var cycle=FocusCycle()
    var completions:[FocusCompletion]=[]
    var nextTask:FocusTask?{tasks.first{$0.id==nextTaskID && $0.state == .ready}}
    var activeTask:FocusTask?{tasks.first{$0.id==cycle.linkedTaskID}}
    var inbox:[FocusTask]{tasks.filter{$0.state == .inbox}.sorted{$0.created>$1.created}}
    var ready:[FocusTask]{tasks.filter{$0.state == .ready}.sorted{$0.modified>$1.modified}}
    static func validText(_ title:String,_ body:String)->Bool{
        !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty &&
        title.count<=maxTitle && title.utf8.count<=maxTitle*4 && body.count<=maxBody && body.utf8.count<=maxBody*4
    }
    static func validDate(_ date:Date)->Bool{date.timeIntervalSinceReferenceDate.isFinite}
    static func validateRecords(projects:[FocusProject],tasks:[FocusTask],notes:[FocusNote])throws{
        guard projects.count<=maxProjects,tasks.count<=maxTasks,notes.count<=maxNotes else{throw FocusProblem.limit}
        let allIDs=projects.map(\.id)+tasks.map(\.id)+notes.map(\.id)
        guard Set(allIDs).count==allIDs.count else{throw FocusProblem.malformed}
        let ids=Set(projects.map(\.id))
        guard projects.allSatisfy({validText($0.title,$0.detail) && validDate($0.created) && validDate($0.modified)}),
              tasks.allSatisfy({validText($0.title,$0.detail) && validDate($0.created) && validDate($0.modified) && ($0.projectID.map{ids.contains($0)} ?? true)}),
              notes.allSatisfy({validText($0.title,$0.text) && validDate($0.created) && validDate($0.modified) &&
                 ($0.projectID.map{ids.contains($0)} ?? true) && $0.tags.count<=12 && $0.tags.allSatisfy{$0.count<=40 && $0.utf8.count<=160}}) else{throw FocusProblem.malformed}
    }
    func validate()throws{
        guard schemaVersion==1,cycle.session.isValid,cycle.session.end.map(Self.validDate) ?? true,
              nextTaskID==nil || nextTask != nil,
              cycle.linkedTaskID==nil || activeTask != nil,
              completions.count<=Self.maxHistory,Set(completions.map(\.id)).count==completions.count,
              completions.allSatisfy({Self.validDate($0.completedAt) && ($0.taskID.map{id in tasks.contains{$0.id==id}} ?? true)}) else{throw FocusProblem.malformed}
        try Self.validateRecords(projects:projects,tasks:tasks,notes:notes)
    }
    func data()throws->Data{
        try validate();let d=try JSONEncoder().encode(self);guard d.count<=Self.maxBytes else{throw FocusProblem.limit};return d
    }
    static func decode(_ data:Data)throws->Self{
        guard !data.isEmpty,data.count<=maxBytes else{throw FocusProblem.limit}
        let value=try JSONDecoder().decode(Self.self,from:data);try value.validate();return value
    }
    // Transactions validate a value copy before replacing state.
    mutating func save(_ draft:FocusDraft,now:Date)throws{
        guard draft.canSave,Self.validDate(now) else{throw FocusProblem.malformed}
        var copy=self;let title=draft.title.trimmingCharacters(in:.whitespacesAndNewlines)
        let project=draft.projectID
        guard project.map({id in copy.projects.contains{$0.id==id}}) ?? true else{throw FocusProblem.notFound}
        switch draft.kind{
        case .project:
            if let i=copy.projects.firstIndex(where:{$0.id==draft.id}){
                if !draft.editing && (copy.projects[i].title != title || copy.projects[i].detail != draft.body){throw FocusProblem.conflict}
                copy.projects[i].title=title;copy.projects[i].detail=draft.body;copy.projects[i].modified=now
            }else{
                guard !draft.editing else{throw FocusProblem.notFound}
                copy.projects.append(.init(id:draft.id,title:title,detail:draft.body,created:now,modified:now))
            }
        case .task:
            if let i=copy.tasks.firstIndex(where:{$0.id==draft.id}){
                if !draft.editing && (copy.tasks[i].title != title || copy.tasks[i].detail != draft.body || copy.tasks[i].projectID != project){throw FocusProblem.conflict}
                copy.tasks[i].title=title;copy.tasks[i].detail=draft.body;copy.tasks[i].projectID=project;copy.tasks[i].modified=now
            }else{
                guard !draft.editing else{throw FocusProblem.notFound}
                copy.tasks.append(.init(id:draft.id,title:title,detail:draft.body,projectID:project,created:now,modified:now))
            }
        case .note:
            if let i=copy.notes.firstIndex(where:{$0.id==draft.id}){
                if !draft.editing && (copy.notes[i].title != title || copy.notes[i].text != draft.body || copy.notes[i].projectID != project){throw FocusProblem.conflict}
                copy.notes[i].title=title;copy.notes[i].text=draft.body;copy.notes[i].projectID=project;copy.notes[i].modified=now
            }else{
                guard !draft.editing else{throw FocusProblem.notFound}
                copy.notes.append(.init(id:draft.id,title:title,text:draft.body,projectID:project,created:now,modified:now))
            }
        }
        _=try copy.data();self=copy
    }
    func draft(for kind:FocusDraftKind,id:UUID)->FocusDraft?{
        switch kind{
        case .project:return projects.first{$0.id==id}.map{.init(id:id,kind:.project,title:$0.title,body:$0.detail,editing:true)}
        case .task:return tasks.first{$0.id==id}.map{.init(id:id,kind:.task,title:$0.title,body:$0.detail,projectID:$0.projectID,editing:true)}
        case .note:return notes.first{$0.id==id}.map{.init(id:id,kind:.note,title:$0.title,body:$0.text,projectID:$0.projectID,editing:true)}
        }
    }
    mutating func setTask(_ id:UUID,state:FocusTaskState,now:Date)throws{
        guard let i=tasks.firstIndex(where:{$0.id==id}) else{throw FocusProblem.notFound}
        var copy=self;copy.tasks[i].state=state;copy.tasks[i].modified=now
        if copy.nextTaskID==id,state != .ready{copy.nextTaskID=nil}
        _=try copy.data();self=copy
    }
    mutating func chooseNext(_ id:UUID,now:Date)throws{
        guard let item=tasks.first(where:{$0.id==id}),item.state == .inbox || item.state == .ready else{throw FocusProblem.notFound}
        var copy=self;try copy.setTask(id,state:.ready,now:now);copy.nextTaskID=id
        _=try copy.data();self=copy
    }
    mutating func setArchive(_ kind:FocusDraftKind,id:UUID,archived:Bool,now:Date)throws{
        var copy=self
        switch kind{
        case .task:try copy.setTask(id,state:archived ? .archived:.inbox,now:now)
        case .project:
            guard let i=copy.projects.firstIndex(where:{$0.id==id}) else{throw FocusProblem.notFound}
            copy.projects[i].archived=archived;copy.projects[i].modified=now
        case .note:
            guard let i=copy.notes.firstIndex(where:{$0.id==id}) else{throw FocusProblem.notFound}
            copy.notes[i].archived=archived;copy.notes[i].modified=now
        }
        _=try copy.data();self=copy
    }
    mutating func chooseTimer(_ kind:Session.Kind)throws{
        guard cycle.session.phase == .ready || cycle.session.phase == .finished else{throw FocusProblem.activeTimer}
        cycle.session.select(kind);cycle.linkedTaskID=nil
    }
    // Completion is actual elapsed deadline, never claims user concentration.
    mutating func reconcile(at now:Date){
        let prior=cycle.session
        cycle.session.reconcile(at:now)
        if prior.phase == .running,cycle.session.phase == .finished,let deadline=prior.end,
           !completions.contains(where:{$0.id==prior.id}){
            completions.append(.init(id:prior.id,completedAt:deadline,kind:prior.kind,taskID:cycle.linkedTaskID))
            if completions.count>Self.maxHistory{completions.removeFirst(completions.count-Self.maxHistory)}
        }
    }
    mutating func toggleTimer(at now:Date){
        let prior=cycle.session.phase
        reconcile(at:now)
        // A Pause tap racing expiry must not start a new session.
        if prior == .running && cycle.session.phase == .finished{return}
        if cycle.session.phase == .ready || cycle.session.phase == .finished{
            cycle.linkedTaskID=cycle.session.kind == .focus ? nextTaskID:nil
        }
        cycle.session.toggle(at:now)
    }
    mutating func resetTimer(){cycle.session.reset();cycle.linkedTaskID=nil}
    func archive()->FocusArchive{.init(projects:projects,tasks:tasks,notes:notes)}
    mutating func merge(_ archive:FocusArchive)throws{
        try archive.validate();var copy=self
        func union<T:Identifiable & Equatable>(_ existing:[T],_ imported:[T])throws->[T]{
            var output=existing
            for item in imported{
                if let same=output.first(where:{$0.id==item.id}){guard same==item else{throw FocusProblem.conflict}}
                else{output.append(item)}
            }
            return output
        }
        copy.projects=try union(projects,archive.projects);copy.tasks=try union(tasks,archive.tasks);copy.notes=try union(notes,archive.notes)
        _=try copy.data();self=copy
    }
}
