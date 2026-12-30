import Foundation
@main struct CoreTests {
 static func assert(_ test:@autoclosure ()->Bool,_ message:String) {
    guard test() else{fatalError(message)}
 }
 static func main(){
   var checks=0
   for seed in UInt64(0)..<256{
     var a=HMPGame(seed:seed), b=HMPGame(seed:seed)
     a.select(.reaction);b.select(.reaction);a.begin(now:1000);b.begin(now:1000)
     assert(a.reactionDue==b.reactionDue,"deterministic delay")
     assert((2200...4200).contains(a.reactionDue),"delay range")
     a.showReady(now:a.reactionDue-1);assert(a.phase == .reactionWaiting,"no early cue")
     a.reactionTap(now:a.reactionDue-1);assert(a.result == .tooEarly && a.phase == .finished,"early tap")
     b.showReady(now:b.reactionDue+500);assert(b.phase == .reactionReady,"late cue")
     b.reactionTap(now:b.readyAt+240);assert(b.result == .reaction(milliseconds:240),"cue actual presentation time")
     b.reactionTap(now:b.readyAt+500);assert(b.result == .reaction(milliseconds:240),"ignore extra taps")
     b.select(.memory);b.begin(now:1000);assert(b.phase == .memoryShow && b.sequence.count == 3,"first memory")
     b.memoryTap(.circle);assert(b.entered==0,"ignore taps while shown")
     var total=0
     for size in 3...6 {
        assert(b.sequence.count==size,"memory length")
        let row=b.sequence;b.hideMemory()
        for symbol in row { b.memoryTap(symbol) }
        total+=1
        assert(b.memoryLevel==total,"memory progress")
        if size<6 {assert(b.phase == .memoryShow,"next level")}
     }
     assert(b.result == .memory(level:4),"memory complete")
     b.begin(now:0);let wrong=HMPSymbol.allCases.first{$0 != b.sequence[0]}!
     b.hideMemory();b.memoryTap(wrong);assert(b.result == .memory(level:0),"memory wrong")
     b.select(.feed);b.begin(now:2000);b.feedTap(-1,now:2050);assert(b.attempts==0,"invalid slot")
     for n in 1...10 {
        let target=b.target
        b.feedTap(target,now:Int64(2000+n*120))
        if n<10 {assert(b.target != target,"target moves")}
     }
     assert(b.result == .pixels(hits:10,attempts:10,milliseconds:1200),"feed perfect")
     b.feedTap(0,now:5000);assert(b.attempts==10,"no extra rounds")
     b.begin(now:0)
     for n in 1...10 {b.feedTap((b.target+1)%3,now:Int64(n*300))}
     assert(b.result == .pixels(hits:0,attempts:10,milliseconds:3000),"feed wrong")
     b.select(.care);assert(b.result==nil && b.phase == .idle && b.mood == .idle,"mode resets")
     b.setCareMood(.sleep);assert(b.mood == .sleep,"care sleep")
     b.setCareMood(.wave);assert(b.mood == .wave,"care touch")
     b.select(.reaction);b.setCareMood(.sad);assert(b.mood == .idle,"care isolated")
     checks+=1
   }
   print("PASS 256 deterministic seeds: reaction early/late, memory success/miss, pixel all hits/misses, care, reset, invalid taps, duplicate taps.")
 }
}
