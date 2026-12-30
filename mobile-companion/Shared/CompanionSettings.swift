import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Settings for this app alone. All device settings remain in Apple's Settings.
struct CompanionSettingsView: View {
    @ObservedObject var model:TimerModel
    @AppStorage("mobileContrast") private var highContrast=false
    @AppStorage("petShowStatusStrip") private var statusStrip=true
    @AppStorage("petMotionEnabled") private var petMotion=true
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    Text("MACINTOSH").font(.custom("GraphitePixelDisplay-Regular",size:15,relativeTo:.headline))
                    Text("НАСТРОЙКИ").font(.system(.caption,design:.monospaced)).foregroundStyle(.secondary)
                    Toggle("Высокий контраст",isOn:$highContrast)
                    Toggle("Заряд и сеть",isOn:$statusStrip)
                    Toggle("Движение питомца",isOn:$petMotion)
                    Button(role:.none) {highContrast=false;statusStrip=true;petMotion=true} label:{
                        Label("Сбросить оформление",systemImage:"arrow.counterclockwise")
                    }.buttonStyle(.bordered)
                    Divider()
                    Text("УВЕДОМЛЕНИЯ").font(.system(.caption,design:.monospaced)).foregroundStyle(.secondary)
                    Toggle("Завершение таймера",isOn:Binding(get:{model.timerAlertsEnabled},set:{ enabled in
                        Task {await model.setTimerAlertsEnabled(enabled)}
                    })).disabled(model.timerAlertsBusy)
                        .accessibilityHint("По умолчанию выключено. Только завершение запущенного таймера.")
                    if model.timerAlertsBusy{ProgressView().accessibilityLabel("Ожидаем разрешение")}
                    if !model.timerAlertStatus.isEmpty {
                        Text(model.timerAlertStatus).font(.caption2).foregroundStyle(.secondary)
                    }
                    Text("Happy Mac: Таймер завершён. Это единственный локальный сигнал. Пауза и сброс отменяют ожидающее уведомление. Внешний вид и звук карточки определяет Apple.").font(.caption2).foregroundStyle(.secondary)
                    Divider()
                    Text("Настройки только этого приложения. Не изменяют системный интерфейс или разрешения.").font(.caption2).foregroundStyle(.secondary)
                    #if os(iOS)
                    Button {
                        guard let url=URL(string:UIApplication.openSettingsURLString) else{return}
                        UIApplication.shared.open(url)
                    } label:{Label("Системные настройки приложения",systemImage:"gearshape")}
                    .buttonStyle(.bordered)
                    #else
                    Text("Apple Watch: параметры устройства меняются в штатных Настройках.").font(.caption2)
                    #endif
                }.padding(12)
            }
            .navigationTitle("Настройки")
            .toolbar {ToolbarItem(placement:.cancellationAction){Button("Готово"){dismiss()}}}
        }
        .preferredColorScheme(.dark)
    }
}
