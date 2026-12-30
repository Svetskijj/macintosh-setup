import SwiftUI
import UserNotifications

enum TimerAlertAuthorization:Equatable {case allowed,quiet,notDetermined,denied
    var canSchedule:Bool{self == .allowed || self == .quiet}
}
@MainActor protocol TimerAlertBackend:AnyObject {
    func authorization()async->TimerAlertAuthorization
    func requestAuthorization()async throws->Bool
    func cancelPending()
    func clearDelivered()
    func currentTicket()async->TimerAlertTicket?
    func add(_ ticket:TimerAlertTicket,now:Date)async throws
}

/// Uses only one own local request identifier per app/device; never enumerates
/// or clears notifications belonging to any other app. Payload contains internal
/// session token/deadline only, never titles, tasks, calendar events or health data.
@MainActor final class AppleTimerAlertBackend:TimerAlertBackend {
    static let requestID="local.macintoshtimer.session-complete.v1"
    private let center=UNUserNotificationCenter.current()
    func authorization()async->TimerAlertAuthorization {
        let s=await center.notificationSettings()
        switch s.authorizationStatus {
        case .authorized:return .allowed
        case .provisional:return .quiet
        case .notDetermined:return .notDetermined
        default:return .denied
        }
    }
    func requestAuthorization()async throws->Bool {
        try await center.requestAuthorization(options:[.alert,.sound])
    }
    func cancelPending(){center.removePendingNotificationRequests(withIdentifiers:[Self.requestID])}
    func clearDelivered(){center.removeDeliveredNotifications(withIdentifiers:[Self.requestID])}
    func currentTicket()async->TimerAlertTicket? {
        let requests=await center.pendingNotificationRequests()
        guard let r=requests.first(where:{$0.identifier==Self.requestID}),
              let uuid=r.content.userInfo["session"] as? String,let id=UUID(uuidString:uuid),
              let seconds=r.content.userInfo["deadline"] as? Double,seconds.isFinite else{return nil}
        return TimerAlertTicket(sessionID:id,end:Date(timeIntervalSince1970:seconds))
    }
    func add(_ ticket:TimerAlertTicket,now:Date)async throws {
        let seconds=ticket.end.timeIntervalSince(now)
        guard seconds>0,seconds.isFinite else{return}
        let content=UNMutableNotificationContent()
        content.title="Happy Mac"
        content.body="Таймер завершён."
        content.sound = .default
        content.threadIdentifier="macintosh-timer"
        content.userInfo=["session":ticket.sessionID.uuidString,"deadline":ticket.end.timeIntervalSince1970]
        // A single, nonrepeating real deadline. No background loop, push or badge.
        let trigger=UNTimeIntervalNotificationTrigger(timeInterval:max(1,seconds),repeats:false)
        try await center.add(UNNotificationRequest(identifier:Self.requestID,content:content,trigger:trigger))
    }
}

/// Serializes pending-notification mutations. An in-flight add that completes
/// after pause/reset/disable is cleaned before any later request can be installed.
@MainActor final class TimerAlertCoordinator {
    private let backend:TimerAlertBackend
    private let clock:()->Date
    private var generation=0
    private var tail:Task<Void,Never>?
    private var latest:TimerAlertPlan = .cancel
    var onStatus:((String)->Void)?
    init(backend:TimerAlertBackend,clock:@escaping()->Date={Date()}) {
        self.backend=backend;self.clock=clock
    }
    func currentAuthorization()async->TimerAlertAuthorization {await backend.authorization()}
    func requestOnlyAfterUserEnable()async->Bool {
        let auth=await backend.authorization()
        if auth.canSchedule{return true}
        guard auth == .notDetermined else{
            onStatus?("Разрешение Apple отключено. Проверь системные уведомления приложения.")
            return false
        }
        do {
            let accepted=try await backend.requestAuthorization()
            guard accepted,(await backend.authorization()).canSchedule else{
                onStatus?("Разрешение не предоставлено. Уведомления выключены.")
                return false
            }
            return true
        } catch {
            onStatus?("Разрешение не получено. Таймер продолжает работать.")
            return false
        }
    }
    func submit(_ plan:TimerAlertPlan,clearDelivered:Bool=false) {
        latest=plan;generation &+= 1;let token=generation
        // Cancel immediately; then repeat after any outstanding add has returned.
        if plan == .cancel || clearDelivered {backend.cancelPending()}
        if clearDelivered {backend.clearDelivered()}
        let predecessor=tail
        tail=Task { @MainActor [weak self] in
            await predecessor?.value
            guard let self,token==self.generation else{return}
            await self.apply(plan,token:token)
        }
    }
    func drain()async{await tail?.value}
    private func apply(_ plan:TimerAlertPlan,token:Int)async {
        switch plan {
        case .cancel:
            backend.cancelPending()
            onStatus?("Нет запланированного уведомления.")
        case .preserveCompletion:
            // No new request; don't race the real notification when the UI reaches zero.
            onStatus?("Таймер завершён. Новых уведомлений нет.")
        case .schedule(let ticket):
            let auth=await backend.authorization()
            guard token==generation else{return}
            guard auth.canSchedule else{
                backend.cancelPending();onStatus?("Разрешение Apple отключено. Таймер работает без уведомления.");return
            }
            let existing=await backend.currentTicket()
            guard token==generation else{return}
            if existing==ticket {
                onStatus?(auth == .quiet ? "Запланировано тихое уведомление.":"Уведомление таймера запланировано.")
                return
            }
            backend.cancelPending()
            let now=clock()
            guard ticket.end.timeIntervalSince(now)>0 else{onStatus?("Таймер завершён. Новых уведомлений нет.");return}
            do {
                try await backend.add(ticket,now:now)
                guard token==generation else {
                    // A natural completion must not erase the real scheduled
                    // notification; any cancel or different start will be cleaned.
                    if latest != .preserveCompletion {backend.cancelPending()}
                    return
                }
                onStatus?(auth == .quiet ? "Запланировано тихое уведомление.":"Уведомление таймера запланировано.")
            }catch{
                guard token==generation else {if latest != .preserveCompletion {backend.cancelPending()};return}
                onStatus?("Не удалось запланировать уведомление. Сам таймер работает.")
            }
        }
    }
}

@MainActor final class TimerModel: ObservableObject {
    @Published private(set) var state: Session
    @Published private(set) var timerAlertsEnabled:Bool
    @Published private(set) var timerAlertsBusy=false
    @Published private(set) var timerAlertStatus=""
    @Published private(set) var timerPermissionLabel="Не проверено"
    private var permissionCheckGeneration=0
    private let defaults: UserDefaults
    private let key = "session-v1"
    private let alertKey = "timer-alert-opt-in-v1"
    private let alerts:TimerAlertCoordinator

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.alerts=TimerAlertCoordinator(backend:AppleTimerAlertBackend())
        self.timerAlertsEnabled=defaults.bool(forKey:alertKey)
        if let data = defaults.data(forKey: key), let stored = try? JSONDecoder().decode(Session.self, from: data), stored.isValid {
            state = stored
        } else { state = Session() }
        alerts.onStatus = { [weak self] message in
            self?.timerAlertStatus=message
        }
        refresh()
    }
    func refresh() { mutate(explicit:false) { $0.reconcile(at: Date()) } }
    func select(_ kind: Session.Kind) { mutate(explicit:true) { $0.select(kind) } }
    func toggle() { mutate(explicit:true) { $0.toggle(at: Date()) } }
    func reset() { mutate(explicit:true) { $0.reset() } }
    func refreshTimerPermissionStatus()async {
        permissionCheckGeneration &+= 1;let token=permissionCheckGeneration
        let status=await alerts.currentAuthorization()
        guard token==permissionCheckGeneration else{return}
        switch status{
        case .allowed:timerPermissionLabel="Разрешено"
        case .quiet:timerPermissionLabel="Тихая доставка"
        case .notDetermined:timerPermissionLabel="Не запрашивалось"
        case .denied:timerPermissionLabel="Отключено"
        }
    }
    func setTimerAlertsEnabled(_ value:Bool)async {
        guard !timerAlertsBusy,value != timerAlertsEnabled else{return}
        if !value {
            timerAlertsEnabled=false;defaults.set(false,forKey:alertKey)
            alerts.submit(.cancel,clearDelivered:true);await refreshTimerPermissionStatus();return
        }
        // Only this explicit Settings toggle may request native permission.
        timerAlertsBusy=true;defer{timerAlertsBusy=false}
        let allowed=await alerts.requestOnlyAfterUserEnable()
        await refreshTimerPermissionStatus()
        guard allowed else{return}
        timerAlertsEnabled=true;defaults.set(true,forKey:alertKey)
        syncAlerts(explicit:false)
    }
    private func syncAlerts(explicit:Bool) {
        let plan=TimerAlertPlan.make(session:state,enabled:timerAlertsEnabled,now:Date())
        alerts.submit(plan,clearDelivered:explicit)
    }
    private func mutate(explicit:Bool,_ operation: (inout Session) -> Void) {
        var next = state
        operation(&next)
        if next != state {
            state = next
            if let data = try? JSONEncoder().encode(next) { defaults.set(data, forKey: key) }
        }
        syncAlerts(explicit:explicit)
    }
}

/// Monochrome segmented countdown, not an audio waveform.
struct PixelTimerProgress: View {
    let fraction: Double
    private var clamped: Double { fraction.isFinite ? max(0, min(1, fraction)) : 0 }
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<12, id: \.self) { index in
                let fill = max(0, min(1, clamped * 12 - Double(index)))
                GeometryReader { proxy in
                    ZStack(alignment: .bottom) {
                        Rectangle().fill(.white.opacity(0.13))
                        Rectangle().fill(.white.opacity(0.92))
                            .frame(height: proxy.size.height * CGFloat(fill))
                    }
                }
            }
        }
        .frame(height: 13)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Остаток времени")
        .accessibilityValue(Text(clamped, format: .percent.precision(.fractionLength(0))))
    }
}

struct TimerView: View {
    @ObservedObject var model: TimerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach(Session.Kind.allCases, id: \.self) { kind in
                    Button { model.select(kind) } label: {
                        Image(systemName: kind.symbol)
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(model.state.kind == kind ? Color.white.opacity(0.22) : Color.white.opacity(0.07), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(kind.label)
                    .accessibilityAddTraits(model.state.kind == kind ? .isSelected : [])
                    .disabled(model.state.phase == .running || model.state.phase == .paused)
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = model.state.seconds(at: context.date)
                let progress = Double(seconds) / Double(model.state.duration)
                VStack(spacing: 2) {
                    ZStack {
                        Circle().strokeBorder(.white.opacity(0.12), lineWidth: 3)
                        Circle().trim(from: 0, to: progress)
                            .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .padding(1.5)
                        Text(String(format: "%02d:%02d", seconds/60, seconds%60))
                            .font(.system(.title2, design: .monospaced).weight(.medium))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .minimumScaleFactor(0.55)
                            .padding(10)
                            .accessibilityLabel("Осталось \(seconds / 60) мин \(seconds % 60) сек")
                    }
                    .aspectRatio(1, contentMode: .fit)
                    #if os(watchOS)
                    .frame(maxHeight: 92)
                    #else
                    .frame(maxHeight: 260)
                    #endif
                    PixelTimerProgress(fraction: progress)
                    Text(model.state.phase == .finished ? "Готово" : model.state.kind.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: seconds)
                .onChange(of: seconds) { _, value in if value == 0 { model.refresh() } }
            }
            HStack(spacing: 10) {
                Button(action: model.toggle) {
                    Image(systemName: model.state.phase == .running ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(.black)
                        .background(.white, in: Capsule())
                }
                .accessibilityLabel(model.state.phase == .running ? "Пауза" : "Запустить")
                Button(action: model.reset) {
                    Image(systemName: "arrow.counterclockwise")
                        .frame(width: 48, height: 44)
                        .background(.white.opacity(0.13), in: Capsule())
                }
                .accessibilityLabel("Сбросить")
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .onChange(of: phase) { _, new in if new == .active { model.refresh() } }
    }
}
