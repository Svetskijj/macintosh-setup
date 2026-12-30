import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Separate editable local settings; opening this screen never contacts a service.
struct AssistantSetupView:View {
    @AppStorage(AssistantPreferences.nameKey) private var name=""
    @AppStorage(AssistantPreferences.routeKey) private var route=""
    @State private var enteredName=""
    @State private var enteredRoute=""
    @State private var status=""
    @State private var confirmRemove=false
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:9) {
                    Text("АССИСТЕНТ").font(.custom("GraphitePixelDisplay-Regular",size:18,relativeTo:.headline))
                    TextField("Название (Ассистент)",text:$enteredName)
                        .onChange(of:enteredName){_,v in if v.count>AssistantPreferences.maxNameCharacters{enteredName=String(v.prefix(AssistantPreferences.maxNameCharacters))}}
                    Text("Выберите сервис или введите допустимую HTTPS-ссылку.").font(.caption2)
                    ForEach(AssistantRoute.publicChoices,id:\.name){choice in
                        Button(choice.name){enteredRoute=choice.url}.buttonStyle(.bordered)
                    }
                    TextField("HTTPS-ссылка",text:$enteredRoute)
                        .onChange(of:enteredRoute){_,v in if v.count>2000{enteredRoute=String(v.prefix(2000))}}
                    #if os(iOS)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    #endif
                    if let url=AssistantRoute.validated(enteredRoute){Text("Сервис: "+(url.host ?? "")).font(.caption2).foregroundStyle(.secondary)}
                    Button("Сохранить"){
                        let cleaned=enteredName.isEmpty ? "":AssistantPreferences.validatedName(enteredName)
                        guard let cleaned else{status="Проверьте название.";return}
                        if enteredRoute==route {
                            // A legacy stored value remains unchanged unless the
                            // user explicitly replaces or removes it.
                            name=cleaned;dismiss();return
                        }
                        guard let url=AssistantRoute.validated(enteredRoute) else{status="Выберите допустимую HTTPS-ссылку или удалите ссылку отдельной кнопкой.";return}
                        name=cleaned;route=url.absoluteString;dismiss()
                    }.buttonStyle(.borderedProminent)
                    if !route.isEmpty {
                        Button("Удалить локальную ссылку",role:.destructive){confirmRemove=true}.buttonStyle(.bordered)
                    }
                    if !status.isEmpty{Text(status).font(.caption2)}
                    Text("Ссылка и название сохраняются только здесь. Сохранение не открывает сервис, не входит в аккаунт и не отправляет черновик.").font(.caption2).foregroundStyle(.secondary)
                }.padding(9)
            }.navigationTitle("Ассистент")
                .toolbar{ToolbarItem(placement:.cancellationAction){Button("Отмена"){dismiss()}}}
                .confirmationDialog("Удалить локальную ссылку?",isPresented:$confirmRemove,titleVisibility:.visible){
                    Button("Удалить",role:.destructive){route="";enteredRoute="";status="Локальная ссылка удалена."}
                    Button("Отмена",role:.cancel){}
                }message:{Text("Черновик и название сохранятся. Аккаунт сервиса не изменится.")}
                .onAppear{enteredName=name;enteredRoute=route}
        }.preferredColorScheme(.dark).tint(.white)
    }
}
struct AssistantSettingsPanel:View {
    @AppStorage(AssistantPreferences.visibilityKey) private var visibility="automatic"
    @AppStorage(AssistantPreferences.nameKey) private var name=""
    @AppStorage(AssistantPreferences.routeKey) private var route=""
    @State private var configure=false
    private var visible:Bool{AssistantPreferences.visible(visibility,legacyRoute:route,hasDraft:!(UserDefaults.standard.string(forKey:AssistantPreferences.draftKey) ?? "").isEmpty)}
    var body:some View {
        Toggle("Показывать Ассистент",isOn:Binding(get:{visible},set:{visibility=$0 ? "shown":"hidden"}))
        if visible {
            HStack{Text("Название");Spacer();Text(AssistantPreferences.displayName(name)).foregroundStyle(.secondary).lineLimit(1)}
            HStack{Text("Ссылка");Spacer();Text(AssistantRoute.validated(route)?.host ?? "Не настроена").foregroundStyle(.secondary).lineLimit(1)}
        }
        Button("Настроить ассистента"){configure=true}.buttonStyle(.bordered)
        .sheet(isPresented:$configure){AssistantSetupView()}
        Text("Необязательный модуль. Если скрыт, ярлык открывает Настройки, а ваш черновик и ссылка сохраняются.").font(.caption2).foregroundStyle(.secondary)
    }
}

/// Draft pad only, not a live assistant, account connection or message sender.
struct BroMobileView:View {
    @AppStorage(AssistantPreferences.draftKey) private var draft=""
    @AppStorage(AssistantPreferences.routeKey) private var route=""
    @AppStorage(AssistantPreferences.nameKey) private var name=""
    @State private var status=""
    @State private var configure=false
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:9) {
                    Text(AssistantPreferences.displayName(name)).font(.custom("GraphitePixelDisplay-Regular",size:21,relativeTo:.headline))
                    Text("ЛОКАЛЬНЫЙ ЧЕРНОВИК").font(.caption2.monospaced()).foregroundStyle(.secondary)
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
                        UIPasteboard.general.setItems([["public.utf8-plain-text":draft]],options:[.localOnly:true])
                        status="Черновик скопирован на этом устройстве. Вставьте и отправьте сами."
                    }.buttonStyle(.bordered).disabled(draft.isEmpty)
                    #else
                    TextField("Черновик",text:$draft)
                        .onChange(of:draft){_,v in if !BroDraft.valid(v){draft=String(v.prefix(BroDraft.maxCharacters))}}
                    #endif
                    if let url=AssistantRoute.validated(route) {
                        Button("Открыть "+(url.host ?? "сервис")){
                            // Explicit button only. No draft or credentials in request.
                            #if os(watchOS)
                            openURL(url)
                            status="Переход запрошен; поддержка зависит от watchOS. Отправки нет."
                            #else
                            openURL(url){accepted in status=accepted ? "Открытие запрошено. Отправьте сами.":"Открытие недоступно на этом устройстве."}
                            #endif
                        }.buttonStyle(.borderedProminent)
                    }else{
                        Text("Сервис не настроен.").font(.caption2).foregroundStyle(.secondary)
                    }
                    Button("Настроить ассистента"){configure=true}.buttonStyle(.bordered)
                    Text(status).font(.caption2).foregroundStyle(.secondary)
                    Text("Нет подключения к аккаунту, чтения переписки, автоматической вставки, отправки или прямого API.").font(.caption2).foregroundStyle(.secondary)
                }.padding(9).foregroundStyle(.white)
            }.background(Color.black).navigationTitle(AssistantPreferences.displayName(name))
            .toolbar{ToolbarItem(placement:.cancellationAction){Button("Готово"){dismiss()}}}
            .sheet(isPresented:$configure){AssistantSetupView()}
        }.preferredColorScheme(.dark).tint(.white)
    }
}
