import Foundation
@main struct PetCareTests {
 static func check(_ condition: @autoclosure ()->Bool,_ message:String){precondition(condition(),message)}
 static func mustThrow(_ operation:()throws->Void){do{try operation();fatalError("accepted invalid input")}catch{}}
 static func main()throws{
   check(HMPCarePreset.allCases.map(\.title)==["Утро","Работа","Фокус","Перерыв","Спорт","Отдых","Вечер"],"seven exact titles")
   for action in HMPCareAction.allCases{
      var c=HMPCareState();let t=c.begin(action,now:1000)
      check(c.fedPixels == (action == .feed ? 1:0),"only explicit feed counts")
      let expected=HMPCarePlan.action(action)
      _=c.advance(token:t,now:10_000)
      check(!c.pending && c.mood==expected.finalMood,"care completes")
   }
   for preset in HMPCarePreset.allCases{
      var c=HMPCareState();let t=c.choose(preset,now:1000)
      _=c.advance(token:t,now:10_000)
      check(c.mood==HMPCarePlan.preset(preset).finalMood && c.fedPixels==0,"preset completion")
      check(c.preset==preset,"preset selection")
   }
   var c=HMPCareState();let t=c.choose(.sport,now:0)
   check(c.mood == .runRight,"right animation");check(c.advance(token:t,now:1100)==1100 && c.mood == .runLeft,"left animation")
   let old=t;let new=c.begin(.sleep,now:1200);check(c.advance(token:old,now:3000)==nil && c.pending,"ignore old callback")
   _=c.advance(token:new,now:3000);check(c.asleep,"sleep")
   let wake=c.begin(.wake,now:3001);_=c.advance(token:wake,now:4000);check(!c.asleep,"wake")
   c.cancel();check(!c.pending && c.mood == .idle,"cancel")
   for i in 0..<1200{_=c.begin(.feed,now:Int64(i))};check(c.fedPixels==999,"counter bound")
   let pet=HMPScenarioStep(kind:.petAction,value:"feed")
   let timer=HMPScenarioStep(kind:.timerPreset,value:"focus")
   let bad=HMPScenarioStep(kind:.module,value:"https://example.invalid")
   let module=HMPScenarioStep(kind:.module,value:"clock")
   check(HMPScenarioStep.choices.allSatisfy{ $0.valid },"whitelisted")
   check(!bad.valid,"reject external URL")
   check(!HMPUserScenario(name:"test",steps:[timer,pet]).valid,"terminal only last")
   check(!HMPUserScenario(name:"test",steps:[pet,module,timer]).valid,"single terminal")
   check(!HMPUserScenario(name:"",steps:[pet]).valid,"empty name")
   check(!HMPUserScenario(name:"test\u{0001}",steps:[pet]).valid,"control chars")
   check(!HMPUserScenario(name:String(repeating:"я",count:41),steps:[pet]).valid,"name length")
   check(!HMPUserScenario(name:"test",steps:Array(repeating:pet,count:7)).valid,"step bound")
   var store=HMPScenarioStore.empty
   var one=HMPUserScenario(name:"  Мой сценарий  ",steps:[pet,timer]);try store.save(one)
   check(store.scenarios[0].name=="Мой сценарий","trim name")
   let two=HMPUserScenario.copy(of:.work);check(two.valid && two.steps.last?.module == .toolbox,"generic work copy")
   check(HMPUserScenario.copy(of:.work).id != two.id,"fresh UUID")
   try store.save(two);store.move(id:two.id,delta:-1);check(store.scenarios[0].id==two.id,"reorder")
   one.name="Новое имя";try store.save(one);check(store.scenarios.count==2 && store.scenarios[1].name=="Новое имя","edit same identity")
   let decoded=try HMPScenarioStore.decode(store.encode());check(decoded==store,"roundtrip")
   mustThrow{_=try HMPScenarioStore.decode(Data("broken".utf8))}
   mustThrow{_=try HMPScenarioStore.decode(Data(repeating:0,count:65_537))}
   mustThrow{try store.save(.init(name:"bad",steps:[bad]))}
   check(store==decoded,"invalid save preserved")
   store.delete(id:two.id);check(store.scenarios.map(\.id)==[one.id],"delete one")
   for i in 1..<20{try store.save(.init(name:"S\(i)",steps:[pet]))};check(store.scenarios.count==20,"limit")
   mustThrow{try store.save(.init(name:"overflow",steps:[pet]))}
   var runner=HMPScenarioRunner();check(runner.start(one) && runner.index==0 && runner.next==pet,"starting has no side effects")
   check(runner.executeNext()==pet && runner.index==1,"one explicit step")
   check(runner.executeNext()==timer && runner.complete,"terminal explicit")
   check(runner.executeNext()==nil,"no repeats");runner.cancel();check(runner.next==nil,"cancel")
   check(!HMPScenarioTimerPolicy.canSelect(.running) && !HMPScenarioTimerPolicy.canSelect(.paused),"active timer preserved")
   check(HMPScenarioTimerPolicy.canSelect(.ready) && HMPScenarioTimerPolicy.canSelect(.finished),"safe selection")
   print("Pet care + scenario synthetic tests PASS; 10 actions, 7 presets, bounded scenarios, explicit terminal and timer guards")
 }
}
