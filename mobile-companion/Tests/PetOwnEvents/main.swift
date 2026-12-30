import Foundation
@main struct PetOwnEventTests{
 static func main(){
  var timer=Session()
  let now=Date(timeIntervalSince1970:1000)
  func rows(_ active:Bool=true,_ charge:Bool?=nil,_ level:Double?=nil,_ holiday:Bool=false,_ pet:MobilePetPose = .idle,_ reaction:MobilePetPose?=nil)->[PetOwnEvent]{
    PetOwnEvents.current(active:active,session:timer,charging:charge,level:level,holidayToday:holiday,pose:pet,transient:reaction)
  }
  precondition(rows(false).isEmpty)
  precondition(rows().map(\.id)==["pet"],"unknown charge and ready timer fabricate nothing")
  precondition(rows(true,nil,0.10).map(\.id)==["pet"],"low level with unknown charge not fabricated")
  precondition(rows(true,false,0.10).map(\.id)==["battery","pet"],"observed low battery")
  precondition(rows(true,true,0.10,true).map(\.id)==["battery","holiday","pet"])
  timer.toggle(at:now);precondition(rows().first?.title=="Фокус · идёт")
  timer.toggle(at:now.addingTimeInterval(30));precondition(rows().first?.title=="Таймер на паузе")
  timer.toggle(at:now.addingTimeInterval(60));timer.reconcile(at:now.addingTimeInterval(3600))
  precondition(rows().first?.title=="Таймер завершён")
  precondition(rows(true,nil,nil,false,.idle,.jump).last?.title=="Реакция питомца: Прыгает")
  timer.reset();precondition(rows().map(\.id)==["pet"],"no stored/fake history")
  print("PASS own current events only, absent unknown charge, actual timer phases, local holiday, transient pet feedback, no history/background")
 }
}
