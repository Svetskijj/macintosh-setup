import AppKit
import SwiftUI

enum ChargingClockText {
    static func power(_ status:PowerStatus)->String {
        guard let value=status.percent else {return "Заряд не определён"}
        if status.charging {return "ЗАРЯЖАЕТСЯ · \(value)%"}
        if status.onAC == true {return "ОТ СЕТИ · \(value)%"}
        if status.onAC == false {return "БАТАРЕЯ · \(value)%"}
        return "ЗАРЯД · \(value)%"
    }
    static func time(_ date:Date,locale:Locale = .current,zone:TimeZone = .current)->String {
        let f=DateFormatter();f.locale=locale;f.timeZone=zone;f.setLocalizedDateFormatFromTemplate("jmm");return f.string(from:date)
    }
    static func day(_ date:Date,locale:Locale = .current,zone:TimeZone = .current)->String {
        let f=DateFormatter();f.locale=locale;f.timeZone=zone;f.setLocalizedDateFormatFromTemplate("EEEE d MMMM");return f.string(from:date)
    }
}

struct ChargingClockView:View {
    let date:Date
    let power:PowerStatus
    let art:NSImage?
    let exit:()->Void
    var body:some View {
        VStack(spacing:20) {
            HStack {
                Button(action:exit){Label("Назад",systemImage:"chevron.left").frame(minHeight:44)}
                    .buttonStyle(.bordered).keyboardShortcut(.cancelAction)
                Spacer()
                Text("HAPPY MAC").font(.system(size:12,weight:.bold,design:.monospaced))
            }
            Spacer(minLength:0)
            Group {
                if let art {
                    Image(nsImage:art).resizable().interpolation(.none).scaledToFit()
                }else{BasicPixelMark()}
            }.frame(width:100,height:104).accessibilityLabel("Happy Mac").accessibilityHidden(true)
            Text(ChargingClockText.time(date))
                .font(.system(size:48,weight:.heavy,design:.monospaced)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.62).accessibilityLabel("Время "+ChargingClockText.time(date))
            Text(ChargingClockText.day(date)).font(.system(size:15,weight:.medium,design:.monospaced))
                .multilineTextAlignment(.center).lineLimit(2)
            VStack(spacing:10){
                Text(ChargingClockText.power(power)).font(.system(size:12,weight:.semibold,design:.monospaced))
                if let percent=power.percent{
                    ProgressView(value:Double(percent),total:100).progressViewStyle(.linear).tint(.white).accessibilityLabel("Заряд батареи").accessibilityValue("\(percent)%")
                }
            }.frame(maxWidth:232).padding(12).background(Color(white:0.16)).overlay(Rectangle().stroke(Color(white:0.5),lineWidth:1))
            Spacer(minLength:0)
            Text("Обычный сон Mac сохраняется").font(.system(size:12,design:.monospaced)).foregroundStyle(Color(white:0.75))
        }.padding(18).foregroundStyle(Color(white:0.95)).frame(maxWidth:.infinity,maxHeight:.infinity).background(Color(white:0.105))
    }
}
func chargingClockTests()->Bool {
    let date=Date(timeIntervalSince1970:0),zone=TimeZone(secondsFromGMT:0)!
    let yes=ChargingClockText.power(PowerStatus(percent:100,charging:false,onAC:true)) == "ОТ СЕТИ · 100%"
      && ChargingClockText.power(PowerStatus(percent:56,charging:true,onAC:true)) == "ЗАРЯЖАЕТСЯ · 56%"
      && ChargingClockText.power(PowerStatus(percent:43,charging:false,onAC:false)) == "БАТАРЕЯ · 43%"
      && ChargingClockText.power(PowerStatus(percent:43,charging:false)) == "ЗАРЯД · 43%"
      && ChargingClockText.power(PowerStatus(percent:nil,charging:false)) == "Заряд не определён"
      && ChargingClockText.time(date,locale:Locale(identifier:"ru_RU"),zone:zone) == "00:00"
      && ChargingClockText.time(date.addingTimeInterval(60),locale:Locale(identifier:"ru_RU"),zone:zone) == "00:01"
      && ChargingClockText.day(date,locale:Locale(identifier:"en_US"),zone:zone).contains("January")
    print(yes ? "PASS: clock local format, date and time progression; charging vs AC vs battery vs unknown." : "FAIL: charging clock")
    return yes
}
func chargingClockPreview()->Bool {
    _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
    let date=Date(timeIntervalSince1970:1700000000)
    let host=NSHostingController(rootView:ChargingClockView(date:date,power:PowerStatus(percent:75,charging:true,onAC:true),art:nil,exit:{}));host.sizingOptions=[]
    let panel=NSWindow(contentRect:NSRect(x:0,y:0,width:326,height:535),styleMask:[.borderless],backing:.buffered,defer:false)
    panel.isReleasedWhenClosed=false;panel.contentViewController=host;panel.setContentSize(NSSize(width:326,height:535))
    host.view.layoutSubtreeIfNeeded()
    guard let rep=host.view.bitmapImageRepForCachingDisplay(in:host.view.bounds),!panel.isVisible else{return false}
    host.view.cacheDisplay(in:host.view.bounds,to:rep)
    guard let data=rep.representation(using:.png,properties:[:]) else{return false}
    do { try data.write(to:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("ChargingClockPreview.png"),options:.atomic) }catch{return false}
    panel.close();print("PASS: synthetic hidden charging clock 326x535, no real data or window presentation");return true
}
