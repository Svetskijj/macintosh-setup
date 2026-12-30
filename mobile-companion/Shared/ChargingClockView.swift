import SwiftUI
import Foundation
#if os(iOS)
import UIKit
#endif

/// App-owned foreground clock only. The system controls idle, lock, StandBy,
/// always-on and screen brightness; this view never changes any of them.
struct ChargingClockView:View {
    let automatic:Bool
    let close:()->Void
    @StateObject private var status=DeviceStatusModel()
    @State private var visible=false
    @AppStorage("graphite-clock-format-v1") private var rawFormat=GraphiteClockFormat.system.rawValue
    @AppStorage("charging-clock-night-v1") private var calm=true
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isLuminanceReduced) private var luminanceReduced
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var format:GraphiteClockFormat {GraphiteClockFormat(rawValue:rawFormat) ?? .system}
    private var foreground:Color{Color(white:calm || luminanceReduced ? 0.84:0.98)}
    private var power:ChargingClockPower {ChargingClockPower(rawValue:status.charge.rawValue) ?? .unknown}
    var body:some View {
        GeometryReader { geom in
            ScrollView {
                VStack(spacing:12){
                    HStack {
                        Button(action:close) {
                            Image(systemName:"xmark").frame(minWidth:44,minHeight:44)
                        }.buttonStyle(.bordered).accessibilityLabel("Закрыть часы на зарядке")
                        Spacer(minLength:2)
                        Button { calm.toggle() } label:{
                            Image(systemName:calm ? "moon.fill":"moon").frame(minWidth:44,minHeight:44)
                        }.buttonStyle(.bordered).accessibilityLabel("Спокойный вид").accessibilityValue(calm ? "Включён":"Выключен")
                    }
                    if phase == .active {
                        TimelineView(.periodic(from:GraphiteClockMath.tickOrigin(at:.now,seconds:false),by:60)) { context in
                            clockLayout(at:context.date,width:max(100,geom.size.width-24))
                        }
                    } else {
                        clockLayout(at:Date(),width:max(100,geom.size.width-24))
                    }
                    Text("Экран приложения. Режим сна определяет система.").font(.caption)
                        .multilineTextAlignment(.center).foregroundStyle(foreground)
                }.frame(maxWidth:.infinity,minHeight:max(1,geom.size.height-24)).padding(12)
            }
        }
        .background(Color.black.ignoresSafeArea()).foregroundStyle(foreground).preferredColorScheme(.dark)
        .transaction { if reduceMotion || calm || luminanceReduced{$0.animation=nil;$0.disablesAnimations=true} }
        .onAppear{visible=true}
        .onDisappear{visible=false;status.stop()}
        .onChange(of:phase){_,value in if value != .active{status.stop()}}
        .onChange(of:status.charge){_,_ in
            if phase == .active && ChargingClockGate.shouldAutoClose(power:power,automatic:automatic){close()}
        }
        .task(id:visible && phase == .active){
            guard visible && phase == .active else{return}
            status.start(batteryOnly:true)
            while !Task.isCancelled {
                do{try await Task.sleep(nanoseconds:10_000_000_000)}catch{return}
                guard !Task.isCancelled else{return};status.sampleBattery()
            }
        }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for:UIDevice.batteryStateDidChangeNotification)){_ in
            if visible && phase == .active{status.sampleBattery()}
        }
        .onReceive(NotificationCenter.default.publisher(for:UIDevice.batteryLevelDidChangeNotification)){_ in
            if visible && phase == .active{status.sampleBattery()}
        }
        #endif
    }
    private func localTime(_ date:Date)->String{
        var c=calendar;c.timeZone=timeZone
        return GraphiteClockMath.text(at:date,format:format,seconds:false,calendar:c,locale:locale)
    }
    private func clockSize(width:CGFloat,text:String)->CGFloat{
        #if os(watchOS)
        return min(42,max(23,width/CGFloat(max(5,text.count))*1.45))
        #else
        return min(118,max(38,width/CGFloat(max(5,text.count))*1.45))
        #endif
    }
    private func face(_ date:Date,width:CGFloat)->some View {
        let text=localTime(date)
        return VStack(spacing:6){
            Group {
                if typeSize.isAccessibilitySize{
                    Text(text).font(.system(.largeTitle,design:.monospaced).weight(.bold))
                }else{
                    Text(text).font(.custom("GraphitePixelDisplay-Regular",size:clockSize(width:width,text:text),relativeTo:.largeTitle))
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
            }.monospacedDigit().multilineTextAlignment(.center)
                .accessibilityLabel("Текущее время").accessibilityValue(text)
            #if os(watchOS)
            Text(date,format:.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
                .font(.headline).multilineTextAlignment(.center)
            #else
            Text(date,format:.dateTime.weekday(.wide).day().month(.wide).year())
                .font(.headline).multilineTextAlignment(.center)
            #endif
        }.frame(maxWidth:.infinity)
    }
    private var battery:some View {
        VStack(spacing:4){
            Label(status.batteryLevel.map{"\(Int(($0*100).rounded()))%"} ?? "—",
                  systemImage:power.connected ? "battery.100percent.bolt":"battery.50percent")
                .font(.headline).monospacedDigit().accessibilityLabel("Заряд батареи")
                .accessibilityValue(status.batteryLevel.map{"\(Int(($0*100).rounded())) процентов"} ?? "Неизвестно")
            Text(status.charge.label).font(.body).multilineTextAlignment(.center)
        }.frame(maxWidth:.infinity)
    }
    @ViewBuilder private func clockLayout(at date:Date,width:CGFloat)->some View {
        #if os(watchOS)
        VStack(spacing:12){face(date,width:width);battery}
        #else
        if typeSize.isAccessibilitySize || width<560 {
            VStack(spacing:12){face(date,width:width);battery}
        }else{
            ViewThatFits(in:.horizontal){
                HStack(spacing:20){face(date,width:width*0.68);battery.frame(maxWidth:width*0.28)}
                VStack(spacing:12){face(date,width:width);battery}
            }
        }
        #endif
    }
}
