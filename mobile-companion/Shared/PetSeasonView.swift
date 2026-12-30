import SwiftUI
#if os(iOS)
import UIKit
#endif
private func seasonalText(_ en:String,_ ru:String)->String {Locale.preferredLanguages.first?.hasPrefix("ru")==true ? ru:en}
struct PetSeasonSettings:View {
    @AppStorage("pet-season-v1") private var enabled=true
    @AppStorage("pet-hemisphere-v1") private var hemisphere="north"
    @AppStorage("pet-weather-v1") private var weather="calendar"
    @AppStorage("pet-snow-v1") private var snow=true
    @AppStorage("pet-holiday-v1") private var holiday=true
    @AppStorage("pet-brightness-v1") private var brightness=false
    var body:some View {
        Toggle(seasonalText("Seasonal outfit","Сезонный костюм"),isOn:$enabled)
        if enabled {
            Picker(seasonalText("Hemisphere","Полушарие"),selection:$hemisphere){Text(seasonalText("North","Северное")).tag("north");Text(seasonalText("South","Южное")).tag("south")}
            Picker(seasonalText("Weather (manual)","Погода (вручную)"),selection:$weather){
                Text(seasonalText("Calendar style","По сезону")).tag("calendar");Text(seasonalText("Snow","Снег")).tag("snow");Text(seasonalText("Rain","Дождь")).tag("rain");Text(seasonalText("Sun","Солнце")).tag("sun");Text(seasonalText("No effect","Без эффекта")).tag("clear")
            }
            Toggle(seasonalText("Decorative snow","Декоративный снег"),isOn:$snow)
            Toggle(seasonalText("New Year greeting","Новогоднее приветствие"),isOn:$holiday)
            Text(seasonalText("Calendar artwork and manual weather only; no forecast or location access.","Только календарное оформление и выбранная вручную погода. Без геолокации и прогноза.")).font(.caption2).foregroundStyle(.secondary)
        }
        #if os(iOS)
        Toggle(seasonalText("React to screen brightness","Реакция на яркость экрана"),isOn:$brightness)
        Text(seasonalText("Only while Happy Mac is visible; never changes brightness.","Только на открытом экране питомца. Яркость не изменяется.")).font(.caption2).foregroundStyle(.secondary)
        #else
        Text(seasonalText("Screen brightness is not available to Watch apps.","Яркость экрана недоступна приложению на часах.")).font(.caption2).foregroundStyle(.secondary)
        #endif
    }
}
/// Small original pixel embellishments outside the mascot's face. Static where reduced motion is enabled.
struct PetSeasonDecoration:View {
    let snapshot:PetSeasonSnapshot
    let snowEnabled:Bool
    let animate:Bool
    @State private var offset=0
    var body:some View {
        Canvas { context,size in
            let cell=max(2,min(size.width,size.height)/32)
            func pixel(_ x:Int,_ y:Int,_ color:Color) {context.fill(Path(CGRect(x:CGFloat(x)*cell,y:CGFloat(y)*cell,width:cell,height:cell)),with:.color(color))}
            let shape:[String]
            let tint:Color
            switch snapshot.season {
            case .winter:shape=["..###..",".#####.","#######",".#####.","#######"];tint=Color(red:0.76,green:0.81,blue:0.89)
            case .spring:shape=["..#.#..",".#####.","..###..","...#...","..###.."];tint=Color(red:0.75,green:0.82,blue:0.70)
            case .summer:shape=["#..#..#",".#####.","#######","#######",".#####."];tint=Color(red:0.88,green:0.84,blue:0.63)
            case .autumn:shape=["...##..","..###..",".####..",".###...","..#...."];tint=Color(red:0.83,green:0.69,blue:0.57)
            }
            let edge=max(0,Int(size.width/cell)-8)
            for (y,r) in shape.enumerated(){for (x,c) in r.enumerated() where c=="#"{pixel(edge+x,y+1,tint)}}
            if snapshot.snow && snowEnabled {
                let height=max(1,Int(size.height/cell)-2)
                for (i,x) in [1,3,edge+6,edge+4].enumerated(){pixel(x,(i*7+offset)%height,.white.opacity(0.65))}
            }
            if snapshot.rain {for i in 0..<4{pixel(1+i%2,3+i*3,.gray)}}
            if snapshot.sun {pixel(2,2,.yellow);pixel(1,3,.yellow);pixel(2,3,.yellow);pixel(3,3,.yellow);pixel(2,4,.yellow)}
        }.allowsHitTesting(false).accessibilityHidden(true)
            .task(id:animate && snapshot.snow && snowEnabled){
                offset=0;guard animate,snapshot.snow,snowEnabled else{return}
                while !Task.isCancelled {do{try await Task.sleep(nanoseconds:1_000_000_000)}catch{return};guard !Task.isCancelled else{return};offset=(offset+1)%256}
            }
    }
}
