import AppKit
import SwiftUI
import Foundation

@MainActor func seasonalPreview()->Bool{
    var calendar=Calendar(identifier:.gregorian);calendar.timeZone = .current
    func date(_ month:Int,_ day:Int)->Date{calendar.date(from:DateComponents(year:2027,month:month,day:day,hour:12))!}
    func controller(month:Int,day:Int,theme:(inout PetTheme)->Void,staticHoliday:Bool=false)->SeasonalController{
        let c=SeasonalController(preferences:nil);c.theme(theme)
        c.refresh(now:date(month,day),surface:.dashboard,eligible:true,reduceMotion:staticHoliday)
        return c
    }
    let samples=[
        ("Зима · север",controller(month:1,day:15,theme:{$0.snow=true})),
        ("Дождь · вручную",controller(month:4,day:6,theme:{$0.mode = .manual;$0.manualCondition = .rain})),
        ("Лето · юг",controller(month:1,day:15,theme:{$0.hemisphere = .south})),
        ("Весна",controller(month:4,day:15,theme:{$0.hemisphere = .north})),
        ("Осень",controller(month:10,day:15,theme:{$0.hemisphere = .north})),
        ("Новый год · без движения",controller(month:1,day:1,theme:{$0.holidays=true;$0.snow=true},staticHoliday:true))
    ]
    let view=VStack(alignment:.leading,spacing:9){
        Text("HAPPY MAC / СЕЗОНЫ И ПОГОДА").font(.system(size:20,weight:.heavy,design:.monospaced))
        Text("Нейтральный исходный знак · оригинальные независимые слои · не утверждённый личный атлас").font(.caption2).foregroundStyle(.secondary)
        LazyVGrid(columns:Array(repeating:GridItem(.fixed(153)),count:3),spacing:8){
            ForEach(Array(samples.enumerated()),id:\.offset){_,sample in
                VStack(spacing:4){
                    ZStack{
                        RoundedRectangle(cornerRadius:5).fill(Color(white:0.14))
                        BasicPixelMark().frame(width:82,height:75)
                        SeasonalOverlay(controller:sample.1,surface:.dashboard)
                    }.frame(width:140,height:110).overlay(Rectangle().stroke(.white.opacity(0.35)))
                    Text(sample.0).font(.caption.monospaced()).lineLimit(2).fixedSize(horizontal:false,vertical:true)
                    Text(sample.1.visual.accessory.label).font(.caption2).foregroundStyle(.secondary)
                }.frame(width:153,height:152).padding(2)
            }
        }
        Text("ПРАЗДНИЧНЫЙ ЭФФЕКТ · 2,2 С · БЕЗ ВСПЫШЕК").font(.system(size:13,weight:.bold,design:.monospaced))
        HStack(spacing:8){
            ForEach([0.15,0.50,0.85],id:\.self){progress in
                VStack(spacing:3){
                    ZStack{
                        Color(white:0.14)
                        BasicPixelMark().frame(width:66,height:60)
                        Canvas{context,size in
                            for dot in HolidayParticlePolicy.positions(progress:progress,width:Double(size.width),height:Double(size.height),fireworks:true){
                                context.fill(Path(CGRect(x:dot.x,y:dot.y,width:dot.size,height:dot.size)),with:.color(Color(white:0.9,opacity:dot.opacity)))
                            }
                        }
                    }.frame(width:140,height:100).overlay(Rectangle().stroke(.white.opacity(0.35)))
                    Text(String(format:"%.2f с",progress*HolidayPulse.duration)).font(.caption2.monospaced())
                }
            }
        }
        Text("Календарный или ручной образ не выдаётся за прогноз. Open-Meteo — только личный явный запрос выбранного города. Эффект выключаемый и только видимый локально.").font(.caption2).frame(width:470,alignment:.leading).fixedSize(horizontal:false,vertical:true)
    }.padding(16).foregroundStyle(.white).background(.black).environment(\.colorScheme,.dark)
    let renderer=ImageRenderer(content:view);renderer.scale=2
    guard let cg=renderer.cgImage,
          let data=NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:]) else{return false}
    do{try data.write(to:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Seasonal-Preview.png"),options:.atomic)}catch{return false}
    print("Seasonal-Preview.png \(cg.width)×\(cg.height): actual original overlay shapes on neutral fallback, synthetic date/weather; no private art, no network.")
    return true
}
