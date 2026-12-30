import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Settings for this app alone. All device settings remain in Apple's Settings.
struct CompanionSettingsView: View {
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
