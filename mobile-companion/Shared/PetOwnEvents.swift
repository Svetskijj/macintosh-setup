import Foundation

/// Current app-owned statuses only, never a global notification inbox or history.
struct PetOwnEvent:Identifiable,Equatable {
    let id:String
    let title:String
    let symbol:String
}
enum PetOwnEvents {
    static func current(active:Bool,session:Session,charging:Bool?,level:Double?,
                        holidayToday:Bool,pose:MobilePetPose,transient:MobilePetPose?)->[PetOwnEvent] {
        guard active else{return []}
        var items:[PetOwnEvent]=[]
        switch session.phase{
        case .running:items.append(.init(id:"timer",title:session.kind.label+" · идёт",symbol:"timer"))
        case .paused:items.append(.init(id:"timer",title:"Таймер на паузе",symbol:"pause.circle"))
        case .finished:items.append(.init(id:"timer",title:"Таймер завершён",symbol:"checkmark.circle"))
        case .ready:break
        }
        if charging == true {
            items.append(.init(id:"battery",title:"Устройство на зарядке",symbol:"bolt.batteryblock"))
        }else if charging == false,let level,level.isFinite,(0...1).contains(level),level<0.15 {
            items.append(.init(id:"battery",title:"Низкий заряд",symbol:"battery.25percent"))
        }
        if holidayToday {items.append(.init(id:"holiday",title:"Новый год · местный календарь",symbol:"sparkles"))}
        items.append(.init(id:"pet",title:(transient != nil ? "Реакция питомца: ":"Питомец: ")+(transient ?? pose).label,symbol:"face.smiling"))
        return items
    }
}
