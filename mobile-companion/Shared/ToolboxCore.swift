import Foundation
enum Arithmetic:String,CaseIterable,Identifiable {
    case add="+",subtract="−",multiply="×",divide="÷"
    var id:String{rawValue}
    func evaluate(_ a:String,_ b:String)->String? {
        let locale=Locale(identifier:"en_US_POSIX")
        func decimal(_ s:String)->Decimal? {
            let input=s.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".")
            guard input.count<=40,input.range(of:"^[+-]?(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)$",options:.regularExpression) != nil else{return nil}
            return Decimal(string:input,locale:locale)
        }
        guard var x=decimal(a),var y=decimal(b) else{return nil}
        var result=Decimal()
        let status:Decimal.CalculationError
        switch self{case .add:status=NSDecimalAdd(&result,&x,&y,.plain)
        case .subtract:status=NSDecimalSubtract(&result,&x,&y,.plain)
        case .multiply:status=NSDecimalMultiply(&result,&x,&y,.plain)
        case .divide:guard y != 0 else{return nil};status=NSDecimalDivide(&result,&x,&y,.plain)}
        guard status == .noError || status == .lossOfPrecision, !result.isNaN else{return nil}
        return NSDecimalNumber(decimal:result).stringValue
    }
}
enum Conversion:String,CaseIterable,Identifiable {
    case kmMi="км → мили",miKm="мили → км",kgLb="кг → фунты",lbKg="фунты → кг",cF="°C → °F",fC="°F → °C",cmIn="см → дюймы",inCm="дюймы → см"
    var id:String{rawValue}
    func value(_ x:Double)->Double? {
        guard x.isFinite else{return nil}
        let result:Double
        switch self{case .kmMi:result=x/1.609344;case .miKm:result=x*1.609344;case .kgLb:result=x/0.45359237;case .lbKg:result=x*0.45359237;case .cF:result=x*9/5+32;case .fC:result=(x-32)*5/9;case .cmIn:result=x/2.54;case .inCm:result=x*2.54}
        return result.isFinite ? result:nil
    }
}
struct ElapsedClock {
    var accumulated:TimeInterval=0
    var started:TimeInterval?
    var running:Bool {started != nil}
    func elapsed(at now:TimeInterval)->TimeInterval {max(0,accumulated+(started.map{max(0,now-$0)} ?? 0))}
    mutating func toggle(at now:TimeInterval) {
        if running {accumulated=elapsed(at:now);started=nil}
        else {started=now}
    }
    mutating func reset(){accumulated=0;started=nil}
    static func format(_ seconds:TimeInterval)->String {
        guard seconds.isFinite,seconds>=0,seconds<Double(Int.max/2) else{return "—"}
        let total=Int(seconds)
        return String(format:"%02d:%02d:%02d",total/3600,(total/60)%60,total%60)
    }
}
struct Countdown {
    var duration:TimeInterval=300
    var clock=ElapsedClock()
    var finished=false
    func remaining(at now:TimeInterval)->TimeInterval {max(0,duration-clock.elapsed(at:now))}
    mutating func update(at now:TimeInterval) {
        if clock.running && remaining(at:now)<=0 {clock.accumulated=duration;clock.started=nil;finished=true}
    }
    mutating func toggle(at now:TimeInterval) {update(at:now);if finished{reset()};clock.toggle(at:now)}
    mutating func reset(){clock.reset();finished=false}
}
enum ScratchpadTransfer {
    static let maxCharacters=20_000
    static let maxBytes=131_072
    struct Payload:Codable {let schemaVersion:Int;let text:String}
    enum Problem:Error {case tooLarge,invalid,unsupported,overflow}
    static func validate(_ text:String)throws->String {
        guard text.count<=maxCharacters,text.utf8.count<=maxBytes else{throw Problem.tooLarge}
        return text
    }
    static func encode(_ text:String)throws->Data {
        let data=try JSONEncoder().encode(Payload(schemaVersion:1,text:validate(text)))
        guard data.count<=maxBytes else{throw Problem.tooLarge}
        return data
    }
    static func decode(_ data:Data,plain:Bool=false)throws->String {
        guard data.count<=maxBytes else{throw Problem.tooLarge}
        if plain {guard let text=String(data:data,encoding:.utf8) else{throw Problem.invalid};return try validate(text)}
        let decoded=try JSONDecoder().decode(Payload.self,from:data)
        guard decoded.schemaVersion==1 else{throw Problem.unsupported}
        return try validate(decoded.text)
    }
    static func append(_ current:String,_ incoming:String)throws->String {
        let join=current.isEmpty || incoming.isEmpty ? "":"\n"
        return try validate(current+join+incoming)
    }
}

// Real local wall-clock readout; no timer arithmetic, network or personal data.
enum GraphiteClockFormat:String,CaseIterable,Identifiable {
    case system, h24, h12
    var id:String{rawValue}
    var title:String{switch self{case .system:"Система";case .h24:"24 ч";case .h12:"12 ч"}}
}
enum GraphiteClockMath {
    static func text(at date:Date,format:GraphiteClockFormat,seconds:Bool,calendar:Calendar = .autoupdatingCurrent,locale:Locale = .autoupdatingCurrent)->String {
        if format == .system {
            return date.formatted(Date.FormatStyle(date:.omitted,time:seconds ? .standard:.shortened,
                                                  locale:locale,calendar:calendar,timeZone:calendar.timeZone))
        }
        let parts=calendar.dateComponents([.hour,.minute,.second],from:date)
        let h=parts.hour ?? 0, m=parts.minute ?? 0, s=parts.second ?? 0
        let hour=format == .h24 ? h : (h%12==0 ? 12:h%12)
        var value=String(format:"%02d:%02d",hour,m)
        if seconds {value+=String(format:":%02d",s)}
        if format == .h12 {
            var c=calendar;c.locale=locale
            let period=h<12 ? c.amSymbol:c.pmSymbol
            value+=" "+(period.isEmpty ? (h<12 ? "AM":"PM"):period)
        }
        return value
    }
    static func tickOrigin(at date:Date,seconds:Bool)->Date {
        let step=seconds ? 1.0:60.0
        return Date(timeIntervalSince1970:floor(date.timeIntervalSince1970/step)*step)
    }
}
