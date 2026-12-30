import SwiftUI
import Foundation
#if os(macOS)
import AppKit
#endif
let ink=Color(red:0.11,green:0.12,blue:0.13)
let slate=Color(red:0.19,green:0.20,blue:0.21)
let paper=Color(red:0.89,green:0.90,blue:0.87)
enum ToolPage:String,CaseIterable,Identifiable {
    case calc="Счёт",clock="Время",convert="Единицы",notes="Блокнот",date="Дата"
    var id:String{rawValue}
    var icon:String{switch self{case .calc:return "plus.forwardslash.minus";case .clock:return "timer";case .convert:return "arrow.left.arrow.right";case .notes:return "note.text";case .date:return "calendar"}}
}
struct EmbeddedToolboxView:View {
    @State private var page:ToolPage = .calc
    @State private var a="0"
    @State private var b="0"
    @State private var op=Arithmetic.add
    @State private var result=""
    @State private var watch=ElapsedClock()
    @State private var timer=Countdown()
    @State private var now=ProcessInfo.processInfo.systemUptime
    @State private var conversion=Conversion.kmMi
    @State private var quantity="1"
    @AppStorage("mobileToolboxScratchpadV1") private var note=""
    @State private var date=Date()
    @Environment(\.scenePhase) private var phase
    private var pages:[ToolPage] {
        #if os(watchOS)
        [.calc,.clock,.date]
        #else
        ToolPage.allCases
        #endif
    }
    var body:some View {
        VStack(spacing:8) {
            HStack{Image(systemName:"desktopcomputer");Text("TOOLBOX").font(.system(.headline,design:.monospaced));Spacer()}
            Picker("Инструмент",selection:$page){ForEach(pages){p in Text(p.rawValue).tag(p)}}.labelsHidden()
            #if os(watchOS)
            .pickerStyle(.wheel)
            #else
            .pickerStyle(.segmented)
            #endif
            ScrollView{
                VStack(alignment:.leading,spacing:10){
                    switch page{
                    case .calc:calculator
                    case .clock:clocks
                    case .convert:
                        #if !os(watchOS)
                        conversions
                        #else
                        EmptyView()
                        #endif
                    case .notes:
                        #if !os(watchOS)
                        scratchpad
                        #else
                        EmptyView()
                        #endif
                    case .date:datePanel
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(10).background(slate).overlay(Rectangle().stroke(paper.opacity(0.35),lineWidth:1))
            }
        }.padding(10).foregroundStyle(paper).background(ink.ignoresSafeArea()).preferredColorScheme(.dark)
        .onChange(of:phase){new in if new == .active{tick()}}
        .task(id:phase == .active && page == .clock){guard phase == .active && page == .clock else{return};tick();while !Task.isCancelled{if watch.running || timer.clock.running{tick()};do {try await Task.sleep(nanoseconds:500_000_000)} catch {return}}}
    }
    func tick(){let now=ProcessInfo.processInfo.systemUptime;self.now=now;timer.update(at:now)}
    var calculator:some View {
        VStack(alignment:.leading,spacing:9){
            Text("КАЛЬКУЛЯТОР").font(.system(.caption,design:.monospaced))
            TextField("Число 1",text:$a)
            Picker("Операция",selection:$op){ForEach(Arithmetic.allCases){value in Text(value.rawValue).tag(value)}}
            TextField("Число 2",text:$b)
            HStack{Button("Равно"){result=op.evaluate(a,b) ?? "Ошибка / деление на ноль"};Button("Сброс"){a="0";b="0";result=""}}
            Text(result.isEmpty ? "—":result).font(.system(.title2,design:.monospaced)).accessibilityLabel("Результат "+result)
        }
    }
    var clocks:some View {
        VStack(alignment:.leading,spacing:10){
            Text("СЕКУНДОМЕР").font(.system(.caption,design:.monospaced))
            Text(ElapsedClock.format(watch.elapsed(at:now))).font(.system(.title2,design:.monospaced)).monospacedDigit()
            HStack{Button(watch.running ? "Пауза":"Старт"){watch.toggle(at:ProcessInfo.processInfo.systemUptime);tick()};Button("Сброс"){watch.reset()}}
            Divider()
            Text("ТАЙМЕР").font(.system(.caption,design:.monospaced))
            Picker("Минуты",selection:$timer.duration){ForEach([1.0,5,10,15,25,50,60],id:\.self){min in Text("\(Int(min)) мин").tag(min*60)}}.disabled(timer.clock.running || timer.clock.accumulated>0)
            Text(ElapsedClock.format(ceil(timer.remaining(at:now)))).font(.system(.title2,design:.monospaced)).monospacedDigit()
            HStack{Button(timer.clock.running ? "Пауза":"Старт"){timer.toggle(at:ProcessInfo.processInfo.systemUptime);tick()};Button("Сброс"){timer.reset()}}
            if timer.finished{Text("Готово").font(.caption)}
            Text("Работает пока открыт инструмент. Закрытие панели сбрасывает секундомер/таймер; не системный будильник.").font(.caption2)
        }
    }
    #if !os(watchOS)
    var conversions:some View {
        VStack(alignment:.leading,spacing:9){
            Text("КОНВЕРТЕР").font(.system(.caption,design:.monospaced))
            Picker("Единицы",selection:$conversion){ForEach(Conversion.allCases){value in Text(value.rawValue).tag(value)}}
            TextField("Значение",text:$quantity)
            Text(Double(quantity.replacingOccurrences(of:",",with:".")).flatMap{conversion.value($0)}.map{String(format:"%.8g",$0)} ?? "—").font(.system(.title2,design:.monospaced))
        }
    }
    var scratchpad:some View {
        VStack(alignment:.leading,spacing:9){
            Text("ЛОКАЛЬНЫЙ БЛОКНОТ").font(.system(.caption,design:.monospaced))
            TextEditor(text:$note).frame(minHeight:180).onChange(of:note){value in if value.count>20000{note=String(value.prefix(20000))}}
            Text("Только локальные настройки этого приложения. Не Apple Notes, без синхронизации и отдельного шифрования.").font(.caption)
        }
    }
    #endif
    var datePanel:some View {
        VStack(alignment:.leading,spacing:9){
            Text("КАЛЕНДАРЬ").font(.system(.caption,design:.monospaced))
            Text(date.formatted(.dateTime.day().month(.wide).year())).font(.system(.title2,design:.monospaced))
            Text(date.formatted(.dateTime.weekday(.wide))).font(.headline)
            #if !os(watchOS)
            DatePicker("Выбрать дату",selection:$date,displayedComponents:.date).datePickerStyle(.graphical)
            #endif
            Text("Локальная дата. Без чтения событий.").font(.caption)
        }
    }
}
