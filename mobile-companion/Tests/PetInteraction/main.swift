import Foundation
@main struct PetInteractionTests{
 static func check(_ condition:@autoclosure ()->Bool,_ message:String){precondition(condition(),message)}
 static func main(){
   for i in 0..<16{
      let angle=Double(i)*Double.pi/8
      check(PetGaze.index(x:100*sin(angle),y:-100*cos(angle))==i,"exact clockwise gaze")
   }
   check(PetGaze.index(x:0,y:0)==nil && PetGaze.index(x:1,y:1)==nil,"dead zone")
   check(PetGaze.index(x:.nan,y:1)==nil && PetGaze.index(x:.infinity,y:1)==nil,"nonfinite reject")
   check(PetMotionPolicy.allowed(visible:true,active:true,userEnabled:true,reduceMotion:false),"motion enabled")
   check(!PetMotionPolicy.allowed(visible:true,active:true,userEnabled:true,reduceMotion:true),"reduce motion")
   check(!PetMotionPolicy.allowed(visible:true,active:true,userEnabled:false,reduceMotion:false),"user disabled")
   check(!PetMotionPolicy.allowed(visible:false,active:true,userEnabled:true,reduceMotion:false),"hidden")
   check(!PetMotionPolicy.allowed(visible:true,active:false,userEnabled:true,reduceMotion:false),"background")
   var gate=PetGestureGate()
   check(gate.accept(now:100,active:true),"first touch");check(!gate.accept(now:200,active:true),"cooldown")
   check(!gate.accept(now:50,active:true),"stale monotonic input")
   check(gate.accept(now:320,active:true),"cooldown ends");check(!gate.accept(now:900,active:false),"background touch")
   gate.reset();check(gate.accept(now:50,active:true),"lifecycle clear")
   for event in [PetLocalGesture.single,.double,.long,.dragEnd]{
      check(PetCareGesturePolicy.action(event,asleep:true) == .wake,"wake")
   }
   check(PetCareGesturePolicy.action(.single,asleep:false) == .greet,"single")
   check(PetCareGesturePolicy.action(.double,asleep:false) == .play,"double")
   check(PetCareGesturePolicy.action(.long,asleep:false) == .sleep,"hold")
   check(PetCareGesturePolicy.action(.dragEnd,asleep:false,direction:4) == .runRight,"right run")
   check(PetCareGesturePolicy.action(.dragEnd,asleep:false,direction:12) == .runLeft,"left run")
   check(PetCareGesturePolicy.action(.dragEnd,asleep:false,direction:0) == .greet,"vertical gaze return")
   let t0=Date(timeIntervalSince1970:1000)
   var timer=Session()
   func signal(active:Bool=true,level:Double?=0.8,charging:Bool?=false,network:Bool=false,mode:MobilePetMode = .automatic)->MobilePetSignals{
      .init(active:active,level:level,charging:charging,noNetwork:network,session:timer,mode:mode)
   }
   var m=MobilePetReactionMachine()
   m.update(signal(charging:nil),now:0);check(m.pose == .idle,"unknown not fabricated")
   m.update(signal(charging:true),now:50);check(m.transient==nil,"initial observation is not charge edge")
   m.update(signal(charging:false),now:100)
   m.update(signal(charging:true),now:200);check(m.pose == .happy && m.transient == .happy,"charge edge")
   let old=m.replay
   check(m.gesture(.double,now:300) && m.pose == .jump,"touch overrides charge")
   m.expire(expectedReplay:old,now:1800);check(m.pose == .jump,"stale expiry")
   m.expire(expectedReplay:m.replay,now:1200);check(m.transient==nil,"finite expiry")
   m.update(signal(level:0.1,charging:false),now:1300);check(m.pose == .lowBattery,"low battery priority")
   check(!m.gesture(.long,now:1500),"low battery cannot be hidden")
   m.update(signal(level:0.7,charging:false),now:1600)
   timer.toggle(at:t0)
   m.update(signal(),now:1700);check(m.pose == .focus && !m.gesture(.double,now:1800),"active focus overrides touch")
   timer.reconcile(at:t0.addingTimeInterval(2000))
   m.update(signal(),now:1900);check(m.transient == .happy,"observed actual same-session completion")
   check(!m.gesture(.double,now:2000),"timer completion outranks touch")
   m.expire(expectedReplay:m.replay,now:3500);check(m.pose == .idle,"no forever celebration")
   m.update(signal(mode:.sleep),now:3600);check(m.pose == .sleep && !m.gesture(.single,now:3700),"explicit sleep")
   m.update(signal(),now:3800);check(m.gesture(.long,now:4000) && m.pose == .rest,"long rest")
   m.update(signal(active:false),now:4100);check(m.pose == .sleep && m.deadline==nil,"background cancels")
   m.update(signal(),now:4200);check(m.pose == .idle && m.transient==nil,"no fake foreground completion")
   var other=MobilePetReactionMachine()
   other.update(signal(),now:5000);check(other.transient==nil,"cold finished timer no replay")
   var seasonal=MobilePetReactionMachine()
   seasonal.update(signal(),now:6000);check(seasonal.seasonal(now:6001,greeting:true),"seasonal eligible foreground event");check(seasonal.deadline==8201,"readable finite greeting")
   check(seasonal.gesture(.double,now:6200),"touch outranks seasonal")
   check(!seasonal.seasonal(now:6300),"seasonal cannot override touch")
   seasonal.update(signal(level:0.1),now:6400);check(!seasonal.seasonal(now:6401),"critical rejects seasonal")
   seasonal.update(signal(active:false),now:6500);check(!seasonal.seasonal(now:6501),"background rejects seasonal")
   print("PASS 16 gaze, invalid input, reduced motion, gesture gate/cooldown, touch priorities, actual timer/charge transitions, cancellation, stale expiration.")
 }
}
