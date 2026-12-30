import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Draft pad only, not a ChatGPT backend or message sender.
struct BroMobileView:View {
    @AppStorage("mobileBroDraftV1") private var draft=""
    @AppStorage("mobileBroRouteV1") private var route=""
    @State private var enteredRoute=""
    @State private var status=""
    @State private var configure=false
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:9) {
                    Text("БРО").font(.custom("GraphitePixelDisplay-Regular",size:21,relativeTo:.headline))
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:74))],spacing:5) {
                        ForEach(BroQuickReply.allCases) {reply in
                            Button(reply.rawValue){draft=reply.rawValue}.buttonStyle(.bordered)
                        }
                    }
                    #if os(iOS)
                    TextEditor(text:$draft).frame(minHeight:120).scrollContentBackground(.hidden).background(Color.white.opacity(0.12))
                        .onChange(of:draft){_,v in if !BroDraft.valid(v){draft=String(v.prefix(BroDraft.maxCharacters))}}
                    Button("Копировать черновик"){
                        guard !draft.isEmpty,BroDraft.valid(draft) else{return}
                        UIPasteboard.general.string=draft
                        status="Черновик скопирован. Вставьте и отправьте сами."
                    }.buttonStyle(.bordered)
                    #else
                    TextField("Черновик",text:$draft)
                        .onChange(of:draft){_,v in if !BroDraft.valid(v){draft=String(v.prefix(BroDraft.maxCharacters))}}
                    #endif
                    Button("Открыть ChatGPT"){
                        guard let url=BroRoute.validated(route) else{configure=true;return}
                        #if os(watchOS)
                        openURL(url)
                        status="Переход запрошен; поддержка зависит от watchOS. Отправки нет."
                        #else
                        openURL(url){accepted in status=accepted ? "Открытие запрошено. Отправьте сами.":"Открытие недоступно на этом устройстве."}
                        #endif
                    }.buttonStyle(.borderedProminent)
                    Button("Настроить ссылку"){enteredRoute=route;configure=true}.buttonStyle(.bordered)
                    Text(status).font(.caption2).foregroundStyle(.secondary)
                    Text("Только локальный черновик и переход в настоящий ChatGPT. Нет чтения переписки, автоматической вставки, отправки или прямого API.").font(.caption2).foregroundStyle(.secondary)
                }.padding(9).foregroundStyle(.white)
            }.background(Color.black).navigationTitle("Бро")
            .toolbar{ToolbarItem(placement:.cancellationAction){Button("Готово"){dismiss()}}}
            .sheet(isPresented:$configure) {
                NavigationStack {
                    ScrollView {
                        VStack(spacing:9) {
                            Text("Ссылка на ваш чат ChatGPT /dots").font(.headline)
                            TextField("https://chatgpt.com/dots?…",text:$enteredRoute)
                                .onChange(of:enteredRoute){_,v in if v.count>2000{enteredRoute=String(v.prefix(2000))}}
                            Button("Сохранить ссылку"){
                                if let parsed=BroRoute.validated(enteredRoute){route=parsed.absoluteString;status="Локальная ссылка сохранена.";configure=false}
                                else{status="Нужна корректная ссылка chatgpt.com/dots.";configure=false}
                            }.buttonStyle(.borderedProminent)
                            Button("Удалить локальную ссылку"){route="";enteredRoute="";configure=false}.buttonStyle(.bordered)
                            Text("Без автоматически настроенного аккаунта или ссылки.").font(.caption2)
                        }.padding(9)
                    }.toolbar{ToolbarItem(placement:.cancellationAction){Button("Отмена"){configure=false}}}
                }
            }
        }.preferredColorScheme(.dark).tint(.white)
    }
}
