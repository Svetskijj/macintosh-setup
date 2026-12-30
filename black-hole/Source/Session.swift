import Foundation
enum Phase:String {case available, planned, swallowed, reopened}
struct DemoItem:Identifiable,Equatable {let id:String;let title:String;let symbol:String;var phase:Phase = .available}
struct Session {
    private(set) var items:[DemoItem]
    init(_ items:[DemoItem]){self.items=items}
    mutating func select(_ id:String){guard let i=items.firstIndex(where:{$0.id==id}) else{return};switch items[i].phase{case .available,.reopened:items[i].phase = .planned;case .planned:items[i].phase = .available;case .swallowed:break}}
    var planned:[DemoItem]{items.filter{$0.phase == .planned}}
    var swallowed:[DemoItem]{items.filter{$0.phase == .swallowed}}
    mutating func swallow(_ confirmed:Set<String>)->Bool {
        guard !confirmed.isEmpty,confirmed==Set(planned.map(\.id)) else{return false}
        for i in items.indices where confirmed.contains(items[i].id){items[i].phase = .swallowed};return true
    }
    mutating func restore(_ id:String)->Bool {guard let i=items.firstIndex(where:{$0.id==id}),items[i].phase == .swallowed else{return false};items[i].phase = .reopened;return true}
    static let sample:[DemoItem]=[.init(id:"demo-clock",title:"Часы",symbol:"clock.fill"),.init(id:"demo-notes",title:"Заметки",symbol:"note.text"),.init(id:"demo-tools",title:"Инструменты",symbol:"wrench.and.screwdriver.fill"),.init(id:"demo-calendar",title:"Календарь",symbol:"calendar")]
}
/// Narrow manual workflow; never quits, reads windows or controls an application.
struct ManualSpec:Identifiable,Equatable {
    let id:String; let title:String; let relativePath:String
    static let allowed:[ManualSpec]=[
        .init(id:"local.macintosh.workspace-panel",title:"Macintosh Workspace",relativePath:"Documents/Macintosh Setup/workspace-panel/Macintosh Workspace Panel.app"),
        .init(id:"local.macintosh.toolbox.public",title:"Macintosh Toolbox",relativePath:"Documents/Macintosh Setup/toolbox/Macintosh Toolbox.app"),
        .init(id:"local.macintosh.settings.public",title:"Macintosh Settings",relativePath:"Documents/Macintosh Setup/settings/Macintosh Settings.app")
    ]
}
struct ManualState {
    enum Status:String {case ready="Работает",watching="Закройте вручную",closed="Закрыто вручную",requested="Открытие запрошено",running="Снова работает",unavailable="Не проверено"}
    private(set) var selected:Set<String>=[]
    private(set) var states:[String:Status]=[:]
    mutating func select(_ id:String,eligible:Set<String>)->Bool{guard !hasPending,eligible.contains(id) else{return false};selected.insert(id);states[id] = .watching;return true}
    mutating func confirmedClosed(_ id:String,exactAbsent:Bool)->Bool{guard selected.contains(id),states[id] == .watching,exactAbsent else{return false};states[id] = .closed;return true}
    mutating func requestReopen(_ id:String,verified:Bool)->Bool{guard !hasPending,selected.contains(id),states[id] == .closed,verified else{return false};states[id] = .requested;return true}
    mutating func completed(_ id:String,exactRunning:Bool){guard states[id] == .requested else{return};states[id]=exactRunning ? .running:.closed}
    mutating func markUnknown(_ id:String){if selected.contains(id),states[id] != .requested{states[id] = .unavailable}}
    mutating func observedRunning(_ id:String){if states[id] == .closed{states[id] = .running}}
    var hasPending:Bool { states.values.contains(.requested) }
    @discardableResult mutating func reset()->Bool {guard !hasPending else{return false};selected=[];states=[:];return true}
}
