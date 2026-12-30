#if os(iOS)
import SwiftUI
import UIKit

struct KeyboardGuideView:View {
    @State private var layout=GKLayout()
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:9) {
                    Text("MACINTOSH / КЛАВИАТУРА").font(.system(.caption,design:.monospaced)).foregroundStyle(.secondary)
                    ForEach(Array(([layout.tabs]+layout.rows).enumerated()),id:\.offset) { _,row in
                        HStack(spacing:3) {
                            ForEach(Array(row.enumerated()),id:\.offset) { _,key in
                                Button {
                                    if key == .shift || key == .language || key == .numberMode || key == .symbolPage || key == .selectRU || key == .selectEN || key == .selectNumbers || key == .selectSymbols {_=layout.press(key)}
                                } label:{
                                    Text(layout.title(key)).font(key.isCharacter && UIFont(name:"GraphitePixelDisplay-Regular",size:14) != nil ? .custom("GraphitePixelDisplay-Regular",size:14,relativeTo:.caption) : .system(size:key.isCharacter ? 14:10,weight:.semibold,design:.monospaced))
                                        .lineLimit(1).minimumScaleFactor(0.55).frame(maxWidth:.infinity,minHeight:34)
                                        .foregroundStyle(layout.active(key) ? .black:.white)
                                        .background(.white.opacity(layout.active(key) ? 0.92:key.isCharacter ? 0.23:0.1),in:RoundedRectangle(cornerRadius:4))
                                }.buttonStyle(.plain).accessibilityLabel(layout.label(key))
                            }
                        }
                    }
                    Text("Предпросмотр без ввода текста.").font(.caption2).foregroundStyle(.secondary)
                    Divider()
                    Text("Включение в iOS").font(.headline)
                    Text("Настройки → Основные → Клавиатура → Клавиатуры → Новые клавиатуры → Macintosh Keyboard. Не включайте «Полный доступ». Переключайтесь глобусом в поле ввода.").font(.footnote)
                    Text("RU/EN, регистр, цифры и символы, пробел, удаление и новая строка. Нет сети, истории ввода, чтения текста или общего хранилища. Пароли и защищённые поля iOS обслуживает штатной клавиатурой; некоторые приложения запрещают сторонние клавиатуры.").font(.caption)
                }.padding(14)
            }.navigationTitle("Клавиатура")
                .toolbar{ToolbarItem(placement:.cancellationAction){Button("Готово"){dismiss()}}}
        }.preferredColorScheme(.dark)
    }
}
#endif
