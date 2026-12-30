import SwiftUI
import Foundation
struct HubCareSnapshot: Codable {
    var cpu: Double? = nil
    var ramBytes: UInt64 = ProcessInfo.processInfo.physicalMemory
    var memoryPressure = "Нет события"
    var diskFree:Int64? = nil
    var diskTotal:Int64? = nil
    var network = "Проверка…"
    var battery: Int? = nil
    var thermal = "—"
    // Current foreground monitor session elapsed only, not OS boot uptime.
    var sessionElapsed:TimeInterval? = nil
    var lowPower:Bool? = nil
    var updated = Date()
}
// In-memory only; bounded rolling readings, no logs and no new timer.
struct HubCareReadings {
    private(set) var samples:[HubCareSnapshot]=[]
    static let capacity=12
    mutating func record(_ sample:HubCareSnapshot){
        if let last=samples.last,sample.updated<last.updated{samples=[]}
        samples.append(sample)
        if samples.count>Self.capacity{samples.removeFirst(samples.count-Self.capacity)}
    }
    mutating func reset(){samples=[]}
    var duration:Double?{guard let first=samples.first,let last=samples.last,samples.count>1 else{return nil};return max(0,last.updated.timeIntervalSince(first.updated))}
    var cpuValues:[Double]{samples.compactMap(\.cpu)}
    var cpuAverage:Double?{let values=cpuValues;return values.isEmpty ? nil:values.reduce(0,+)/Double(values.count)}
    var batteryChange:Int?{guard samples.count>1,let start=samples.first?.battery,let end=samples.last?.battery else{return nil};return end-start}
    var diskChange:Double?{guard samples.count>1,let start=samples.first?.diskFree,let end=samples.last?.diskFree else{return nil};return Double(end)-Double(start)}
}
func hubCareElapsedText(_ value:Double?)->String{
    guard let value,value>=0,value.isFinite else{return "—"}
    let seconds=Int(min(value,Double(Int.max/2)))
    if seconds>=86_400{return "\(seconds/86400) д \(seconds/3600%24) ч"}
    if seconds>=3600{return "\(seconds/3600) ч \(seconds/60%60) мин"}
    if seconds>=60{return "\(seconds/60) мин \(seconds%60) с"}
    return "\(seconds) с"
}
func hubCareGigabytes(_ n:Int64?)->String{
    guard let n else{return "—"}
    return String(format:"%.1f ГБ",Double(n)/1_000_000_000)
}
func hubCareThermal()->String {
    switch ProcessInfo.processInfo.thermalState {
    case .nominal:return "Норма"
    case .fair:return "Повышено"
    case .serious:return "Высокая нагрузка"
    case .critical:return "Критическая"
    @unknown default:return "Неизвестно"
    }
}
