import SwiftUI
import CoreGraphics
import ImageIO

/// Optional owner-supplied single static pose, bundled locally with the extension.
/// No app-group or health/account access. Public build uses original pixel fallback.
struct StaticWidgetPet: View {
    private static let localPose:CGImage? = {
        guard let u=Bundle.main.url(forResource:"PrivateWidgetMascot",withExtension:"png"),
              let size=(try? u.resourceValues(forKeys:[.fileSizeKey]))?.fileSize,
              (1...1_000_000).contains(size),
              let src=CGImageSourceCreateWithURL(u as CFURL,nil),
              CGImageSourceGetCount(src)==1,
              let info=CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
              let w=info[kCGImagePropertyPixelWidth] as? Int,
              let h=info[kCGImagePropertyPixelHeight] as? Int,
              (1...512).contains(w),(1...512).contains(h) else{return nil}
        return CGImageSourceCreateImageAtIndex(src,0,nil)
    }()
    private static let glyph=[
        "................","...##########...","..#..........#..","..#.########.#..",
        "..#.#......#.#..","..#.#.#..#.#.#..","..#.#.#..#.#.#..","..#.#......#.#..",
        "..#.#..##..#.#..","..#.########.#..","..#..........#..","..#....####..#..",
        "..############..",".....##..##.....","....###..###....","................"
    ]
    var body:some View {
        Group {
            if let pose=Self.localPose {
                Image(decorative:pose,scale:1).resizable().interpolation(.none).scaledToFit()
            } else {
                Canvas {ctx,size in
                    let cell=min(size.width,size.height)/16
                    let x0=(size.width-16*cell)/2, y0=(size.height-16*cell)/2
                    var path=Path()
                    for (y,row) in Self.glyph.enumerated() {
                        for (x,pixel) in row.enumerated() where pixel=="#" {
                            path.addRect(CGRect(x:x0+CGFloat(x)*cell,y:y0+CGFloat(y)*cell,width:cell,height:cell))
                        }
                    }
                    ctx.fill(path,with:.foreground)
                }
            }
        }
        .accessibilityHidden(true)
    }
}


// MARK: - Lock Screen / Watch accessory widgets
import WidgetKit

/// Date-only accessory entries. Advance by calendar days, including DST rather than
/// by fixed seconds. Future entries allow WidgetKit to switch at midnight without
/// continuously running an extension; the system still controls refresh scheduling.
enum AccessoryDatePlan {
    static func entries(from now:Date,calendar:Calendar = .autoupdatingCurrent,days:Int = 7) -> (dates:[Date],reload:Date) {
        let start=calendar.startOfDay(for:now)
        let count=max(1,min(14,days))
        let dates=[now]+(1...count).compactMap{calendar.date(byAdding:.day,value:$0,to:start)}
        let reload=calendar.date(byAdding:.day,value:count+1,to:start) ?? now.addingTimeInterval(86400)
        return (dates,reload)
    }
}

/// All surfaces use system-adaptive monochrome foregrounds. No personal data.
enum RetroAccessoryAction: String {
    case timer, pet, tools
    var title:String {
        switch self{case .timer:"Таймер";case .pet:"Happy Mac";case .tools:"Инструменты"}
    }
    var subtitle:String {
        switch self{case .timer:"Открыть";case .pet:"Игры и отдых";case .tools:"Открыть"}
    }
    var symbol:String {
        switch self{case .timer:"timer";case .pet:"desktopcomputer";case .tools:"wrench.and.screwdriver"}
    }
    var spokenLabel:String {
        switch self{case .timer:"Открыть управление таймером";case .pet:"Открыть питомца и игры";case .tools:"Открыть локальные инструменты"}
    }
}

enum RetroAccessoryLayout {
    case inline, circular, rectangular
    init(_ family:WidgetFamily) {
        switch family {
        case .accessoryInline:self = .inline
        case .accessoryCircular:self = .circular
        default:self = .rectangular
        }
    }
}
struct RetroAccessoryLauncher:View {
    let layout:RetroAccessoryLayout
    let action:RetroAccessoryAction
    init(family:WidgetFamily,action:RetroAccessoryAction){self.layout=RetroAccessoryLayout(family);self.action=action}
    init(layout:RetroAccessoryLayout,action:RetroAccessoryAction){self.layout=layout;self.action=action}
    var body:some View {
        Group {
            switch layout {
            case .inline:
                Label(action.title,systemImage:action.symbol)
            case .circular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing:1) {
                        mark.frame(width:23,height:23)
                        Text(action == .pet ? "MAC" : action.title)
                             .font(.system(size:8,weight:.semibold,design:.monospaced))
                             .lineLimit(1).minimumScaleFactor(0.65)
                    }.padding(3)
                }
            case .rectangular:
                HStack(spacing:6) {
                    mark.frame(width:30,height:30)
                    VStack(alignment:.leading,spacing:2) {
                        Text(action.title).font(.system(.caption,design:.monospaced).weight(.bold))
                            .lineLimit(1).minimumScaleFactor(0.65)
                        Text(action.subtitle).font(.system(.caption2,design:.monospaced))
                            .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.65)
                    }
                    Spacer(minLength:0)
                }
            }
        }.accessibilityElement(children:.ignore).accessibilityLabel(action.spokenLabel)
    }
    @ViewBuilder private var mark:some View {
        switch action {
        case .pet:
            StaticWidgetPet()
        case .timer:
            // Original 16×16 pixel hourglass, not a timer gauge.
            Canvas { ctx,size in
                let pixels=[
                    "................","..############..","...#........#...","...#........#...",
                    "....#......#....",".....#....#.....","......#..#......",".......##.......",
                    ".......##.......","......#..#......",".....#....#.....","....#..##..#....",
                    "...#..####..#...","...##########...","..############..","................"]
                let cell=min(size.width,size.height)/16
                let x0=(size.width-16*cell)/2, y0=(size.height-16*cell)/2
                var path=Path()
                for(y,row) in pixels.enumerated(){for(x,pixel) in row.enumerated() where pixel=="#" {
                    path.addRect(CGRect(x:x0+CGFloat(x)*cell,y:y0+CGFloat(y)*cell,width:cell,height:cell))
                }}
                ctx.fill(path,with:.foreground)
            }
        case .tools:
            Canvas {ctx,size in
                let pixels=[
                    "................................",
                    "................................",
                    "................................",
                    "................................",
                    "................................",
                    "...........##########...........",
                    "...........##########...........",
                    "...........##......##...........",
                    "...........##......##...........",
                    "...........##########...........",
                    "....########################....",
                    "....########################....",
                    "....##....................##....",
                    "....##....................##....",
                    "....########################....",
                    "....##........########....##....",
                    "....##........###...##....##....",
                    "....##........###..###....##....",
                    "....##.......########.....##....",
                    "....##......########......##....",
                    "....##.....######.........##....",
                    "....##....######..........##....",
                    "....##...######...........##....",
                    "....##..######............##....",
                    "....##..#####.............##....",
                    "....########################....",
                    "....########################....",
                    "................................",
                    "................................",
                    "................................",
                    "................................",
                    "................................"]
                let cell=min(size.width,size.height)/32
                let x0=(size.width-32*cell)/2, y0=(size.height-32*cell)/2
                var path=Path()
                for (y,row) in pixels.enumerated(){for (x,pixel) in row.enumerated() where pixel=="#" {
                    path.addRect(CGRect(x:x0+CGFloat(x)*cell,y:y0+CGFloat(y)*cell,width:cell,height:cell))
                }}
                ctx.fill(path,with:.foreground)
            }
        }
    }
}

struct RetroAccessoryDate:View {
    let layout:RetroAccessoryLayout
    let date:Date
    init(family:WidgetFamily,date:Date){self.layout=RetroAccessoryLayout(family);self.date=date}
    init(layout:RetroAccessoryLayout,date:Date){self.layout=layout;self.date=date}
    private var calendar:Calendar{.autoupdatingCurrent}
    private var week:[Date] {
        let start=calendar.dateInterval(of:.weekOfYear,for:date)?.start ?? calendar.startOfDay(for:date)
        return (0..<7).compactMap{calendar.date(byAdding:.day,value:$0,to:start)}
    }
    var body:some View {
        Group {
            switch layout {
            case .inline:
                Text(date,format:.dateTime.weekday(.abbreviated).day().month(.abbreviated))
                    .lineLimit(1)
            case .circular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing:0) {
                        Text(date,format:.dateTime.weekday(.abbreviated))
                            .font(.system(size:8,weight:.semibold,design:.monospaced))
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text(date,format:.dateTime.day())
                            .font(.system(size:24,weight:.bold,design:.monospaced))
                            .monospacedDigit().widgetAccentable()
                    }.padding(3)
                }
            case .rectangular:
                VStack(alignment:.leading,spacing:3) {
                    Text(date,format:.dateTime.weekday(.abbreviated).day().month(.abbreviated))
                        .font(.system(.caption,design:.monospaced).weight(.bold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                    HStack(spacing:2) {
                        ForEach(week,id:\.self) { day in
                            let today=calendar.isDate(day,inSameDayAs:date)
                            Text(day,format:.dateTime.day())
                                .font(.system(size:9,weight:today ? .bold:.regular,design:.monospaced))
                                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                                .frame(maxWidth:.infinity,minHeight:13)
                                .overlay(Rectangle().stroke(.foreground,lineWidth:today ? 1:0))
                                .widgetAccentable(today)
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(date.formatted(date:.complete,time:.omitted))
        .accessibilityHint("Открыть календарь")
    }
}
