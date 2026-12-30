import SwiftUI
import Foundation

/// Real non-sensitive device metrics; no process inspection, cache scanning,
/// background monitor, deletion or privileged work. Existing Mac Care remains separate.
@MainActor final class HubCareModel:ObservableObject {
    @Published private(set) var snapshot=HubCareSnapshot()
    @Published private(set) var readings=HubCareReadings()
    init(demo:Bool=false){
        if demo {
            var fixture=HubCareSnapshot(ramBytes:8_000_000_000,diskFree:40_000_000_000,diskTotal:128_000_000_000,network:"Wi-Fi (демо)",battery:72,thermal:"Норма",sessionElapsed:30,lowPower:false)
            fixture.updated=Date(timeIntervalSinceReferenceDate:12_000)
            readings.record(fixture)
            fixture.battery=71;fixture.updated=fixture.updated.addingTimeInterval(30)
            readings.record(fixture);snapshot=fixture
        }
    }
    private var start:TimeInterval?
    private var active=false
    func begin() {
        guard !active else{return}
        active=true
        start=ProcessInfo.processInfo.systemUptime
        readings.reset()
    }
    func stop(){active=false;start=nil;readings.reset();snapshot=HubCareSnapshot()}
    func refresh(battery:Double?,network:String){
        guard active,let start else{return}
        var s=HubCareSnapshot()
        let root=URL(fileURLWithPath:NSHomeDirectory(),isDirectory:true)
        if let values=try? root.resourceValues(forKeys:[.volumeAvailableCapacityKey,.volumeTotalCapacityKey]){
            s.diskFree=values.volumeAvailableCapacity.map(Int64.init)
            s.diskTotal=values.volumeTotalCapacity.map(Int64.init)
        }
        s.battery=battery.flatMap{$0.isFinite && (0...1).contains($0) ? Int(($0*100).rounded()):nil}
        s.network=network;s.thermal=hubCareThermal()
        s.sessionElapsed=max(0,ProcessInfo.processInfo.systemUptime-start)
        s.lowPower=ProcessInfo.processInfo.isLowPowerModeEnabled
        readings.record(s);snapshot=s
    }
    func reset(battery:Double?,network:String){
        guard active else{return}
        start=ProcessInfo.processInfo.systemUptime;readings.reset()
        refresh(battery:battery,network:network)
    }
}
struct HubCareView:View {
    @StateObject private var model:HubCareModel
    let demo:Bool
    @StateObject private var status=DeviceStatusModel()
    init(demo:Bool=false){self.demo=demo;_model=StateObject(wrappedValue:HubCareModel(demo:demo))}
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @State private var visible=false
    @State private var showHelp=false
    var body:some View {
        let s=model.snapshot
        ScrollView{
            VStack(alignment:.leading,spacing:10){
                HStack{
                    Label(demo ? "Система · ДЕМО":"Система",systemImage:"gauge.with.dots.needle.67percent").font(.system(.headline,design:.monospaced))
                    Spacer(minLength:2)
                    Button{dismiss()}label:{Image(systemName:"xmark").frame(minWidth:44,minHeight:44)}.buttonStyle(.bordered).accessibilityLabel("Закрыть")
                }
                VStack(alignment:.leading,spacing:7){
                    metric("Свободно",value:hubCareGigabytes(s.diskFree),symbol:"internaldrive",fraction:diskFraction(s))
                    metric("Весь диск",value:hubCareGigabytes(s.diskTotal),symbol:"externaldrive")
                    metric("RAM (физическая)",value:hubCareGigabytes(Int64(s.ramBytes)),symbol:"memorychip")
                    metric("Батарея",value:s.battery.map{String($0)+"%"} ?? "—",symbol:"battery.50percent",fraction:s.battery.map{Double($0)/100})
                    metric("Зарядка",value:status.charge.label,symbol:"bolt.circle")
                    metric("Сеть",value:demo ? s.network:status.connection.label,symbol:status.connection.symbol)
                    metric("Нагрев",value:s.thermal,symbol:"thermometer")
                    metric("Экономия",value:s.lowPower.map{$0 ? "Вкл":"Выкл"} ?? "—",symbol:"leaf")
                    metric("Просмотр",value:hubCareElapsedText(s.sessionElapsed),symbol:"clock")
                    Text(model.readings.samples.isEmpty ? "Ожидаем первый замер":"Последний замер: "+s.updated.formatted(.dateTime.hour().minute().second())).font(.caption2).foregroundStyle(.secondary)
                    Button{sample()}label:{Label("Обновить",systemImage:"arrow.clockwise").frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.bordered).disabled(demo)
                }.padding(9).overlay(Rectangle().stroke(.primary.opacity(0.35),lineWidth:1))
                VStack(alignment:.leading,spacing:6){
                    Label("Сеанс",systemImage:"chart.bar").font(.headline)
                    Text("\(model.readings.samples.count)/\(HubCareReadings.capacity) замеров").font(.caption)
                    Text("Интервал: "+hubCareElapsedText(model.readings.duration)).font(.caption)
                    if let delta=model.readings.batteryChange{Text("Батарея: "+String(format:"%+d п.п.",delta)).font(.caption)}
                    if let delta=model.readings.diskChange{Text("Свободное место: "+String(format:"%+.1f ГБ",delta/1_000_000_000)).font(.caption)}
                    Button{
                        status.sampleBattery();model.reset(battery:status.batteryLevel,network:status.connection.label)
                    }label:{Label("Новый замер",systemImage:"arrow.counterclockwise").frame(minHeight:44)}.buttonStyle(.bordered).disabled(demo)
                    Text("Последние 12 замеров только в памяти. Не прогноз.").font(.caption2).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(9).overlay(Rectangle().stroke(.primary.opacity(0.35),lineWidth:1))
                Button{showHelp.toggle()}label:{Label(showHelp ? "Скрыть подсказку":"Как проверить хранилище",systemImage:"info.circle").frame(minHeight:44)}.buttonStyle(.bordered)
                if showHelp{
                    #if os(iOS)
                    Text("Настройки → Основные → Хранилище iPhone. Удаление приложений или их данных — только ваше действие в системе.").font(.caption)
                    #else
                    Text("Настройки Watch → Основные → Хранилище. Удаление — только ваше действие в штатных настройках.").font(.caption)
                    #endif
                }
                Text("iPhone и Watch не дают стороннему приложению очищать системные кеши, читать чужие приложения или измерять общий CPU. Ничего не удаляется.").font(.caption2).foregroundStyle(.secondary)
            }.padding(10).foregroundStyle(Color(white:0.91))
        }.background(Color(white:0.09).ignoresSafeArea()).preferredColorScheme(.dark)
        .onAppear{visible=true}
        .onDisappear{visible=false;status.stop();model.stop()}
        .onChange(of:phase){_,value in if value != .active{status.stop();model.stop()}}
        .task(id:visible && phase == .active){
            guard visible && phase == .active && !demo else{return}
            status.start();model.begin();sample()
            while !Task.isCancelled {
                do{try await Task.sleep(nanoseconds:5_000_000_000)}catch{return}
                guard !Task.isCancelled else{return};sample()
            }
        }
    }
    private func sample(){status.sampleBattery();model.refresh(battery:status.batteryLevel,network:status.connection.label)}
    private func diskFraction(_ s:HubCareSnapshot)->Double?{
        guard let free=s.diskFree,let total=s.diskTotal,total>0 else{return nil}
        return Double(free)/Double(total)
    }
    private func metric(_ title:String,value:String,symbol:String,fraction:Double?=nil)->some View {
        VStack(alignment:.leading,spacing:3){
            HStack(alignment:.top){
                Label(title,systemImage:symbol).font(.caption.weight(.medium))
                Spacer(minLength:2);Text(value).font(.caption.monospacedDigit()).multilineTextAlignment(.trailing)
            }
            if let fraction{ProgressView(value:max(0,min(1,fraction))).tint(.gray).accessibilityHidden(true)}
        }.accessibilityElement(children:.combine).accessibilityLabel(title+", "+value)
    }
}
