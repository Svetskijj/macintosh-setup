import Foundation
enum CompanionMusicTransition{
    static func event(before:MusicReading,after:MusicReading)->CompanionReaction?{
        let knownBefore:[MusicReading.Availability]=[.playing,.paused,.stopped,.notRunning]
        let knownAfter:[MusicReading.Availability]=[.playing,.paused,.stopped,.notRunning]
        guard knownBefore.contains(before.availability),knownAfter.contains(after.availability) else{return nil}
        if before.playing && after.playing && (before.name != after.name || before.artist != after.artist){return .musicTrack}
        if !before.playing && after.playing{return .musicPlay}
        if before.playing && !after.playing{return .musicPause}
        return nil
    }
}
enum CompanionEventPriority{
    static func value(_ event:CompanionReaction)->Int{
        switch event{
        case .timerDone,.ownReminder:return 4
        case .playWin,.treat,.trash:return 3
        case .timer,.power:return 2
        default:return 1
        }
    }
    static func cooldown(_ event:CompanionReaction)->Double{
        switch event{
        case .musicPlay,.musicPause,.musicTrack,.music:return 2.5
        case .brightnessUp,.brightnessDown:return 0.8
        case .timerDone,.ownReminder:return 1
        default:return 1.2
        }
    }
}
/// Bounded actual-event motion arbitration. No polling, sensors, inference, or queue.
struct CompanionReactionArbiter{
    private var last:[CompanionReaction:Double]=[:]
    private var activePriority=0,until:Double=0,lastAny:Double = -.infinity
    mutating func accept(_ event:CompanionReaction,now:Double,visible:Bool,blocked:Bool)->Bool{
        guard visible,!blocked,now.isFinite,now>=0 else{return false}
        let priority=CompanionEventPriority.value(event)
        if let previous=last[event],now<previous || now-previous<CompanionEventPriority.cooldown(event){return false}
        if now<until && (priority<activePriority || (priority==activePriority && now-lastAny<0.35)){return false}
        last[event]=now;lastAny=now;activePriority=priority;until=now+1.1;return true
    }
    mutating func clear(){last.removeAll();activePriority=0;until=0;lastAny = -.infinity}
}


// Same opt-in and calm-state policy for both dashboard and desktop motion.
// Textual own timer/reminder state is not erased by this animation policy.
enum SeasonalReactionVisibility{
    static func allowed(_ event:CompanionReaction?,settings:SeasonalPreferences)->Bool{
        switch event{
        case .music,.musicPlay,.musicPause,.musicTrack:return settings.musicReactions
        case .timerDone,.playWin,.treat,.ownReminder:return settings.ownEventReactions
        default:return true
        }
    }
    static func dashboardPulse(_ event:CompanionReaction?,settings:SeasonalPreferences,visible:Bool,
                               resting:Bool,lowBattery:Bool,working:Bool,training:Bool,reduceMotion:Bool)->Bool{
        visible && !resting && !lowBattery && !working && !training && !reduceMotion && allowed(event,settings:settings)
    }
}
