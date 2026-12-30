import SwiftUI
import Network
#if os(iOS)
import UIKit
#elseif os(watchOS)
import WatchKit
#endif

/// Foreground-only public device summaries, without SSID/IP, history or telemetry.
@MainActor final class DeviceStatusModel: ObservableObject {
    @Published private(set) var batteryLevel: Double?
    @Published private(set) var charge: Charge = .unknown
    @Published private(set) var connection: Connection = .unknown
    enum Charge: String { case unknown, unplugged, charging, full
        var label: String {
            switch self { case .unknown: return "Состояние зарядки неизвестно"
            case .unplugged: return "От батареи"
            case .charging: return "Заряжается"
            case .full: return "Заряжено" }
        }
    }
    enum Connection { case unknown, unavailable, wifi, mobile, other
        var label: String {
            switch self { case .unknown: return "Подключение неизвестно"
            case .unavailable: return "Нет доступного сетевого пути"
            case .wifi: return "Сетевой путь Wi-Fi"
            case .mobile: return "Сетевой путь сотовой сети"
            case .other: return "Сетевой путь доступен" }
        }
        var symbol: String {
            switch self { case .unknown: return "questionmark.circle"
            case .unavailable: return "wifi.slash"
            case .wifi: return "wifi"
            case .mobile: return "antenna.radiowaves.left.and.right"
            case .other: return "network" }
        }
        static func read(_ path: NWPath) -> Self {
            guard path.status == .satisfied else {
                return path.status == .unsatisfied ? .unavailable : .unknown
            }
            if path.usesInterfaceType(.wifi) { return .wifi }
            if path.usesInterfaceType(.cellular) { return .mobile }
            return .other
        }
    }
    private var generation = UUID()
    private var monitor: NWPathMonitor?
    private var previousBatteryMonitoring: Bool?
    func start() {
        stop()
        let id = UUID(); generation = id
        #if os(iOS)
        previousBatteryMonitoring = UIDevice.current.isBatteryMonitoringEnabled
        UIDevice.current.isBatteryMonitoringEnabled = true
        #elseif os(watchOS)
        previousBatteryMonitoring = WKInterfaceDevice.current().isBatteryMonitoringEnabled
        WKInterfaceDevice.current().isBatteryMonitoringEnabled = true
        #endif
        sampleBattery()
        let m = NWPathMonitor()
        m.pathUpdateHandler = { [weak self] path in
            let snapshot = Connection.read(path)
            Task { @MainActor in
                guard let self, self.generation == id else { return }
                self.connection = snapshot
            }
        }
        m.start(queue: DispatchQueue(label: "local.macintoshtimer.foreground-connectivity"))
        monitor = m
    }
    func stop() {
        generation = UUID()
        monitor?.cancel()
        monitor = nil
        if let previous = previousBatteryMonitoring {
            #if os(iOS)
            UIDevice.current.isBatteryMonitoringEnabled = previous
            #elseif os(watchOS)
            WKInterfaceDevice.current().isBatteryMonitoringEnabled = previous
            #endif
        }
        previousBatteryMonitoring = nil
        batteryLevel = nil; charge = .unknown; connection = .unknown
    }
    func sampleBattery() {
        guard previousBatteryMonitoring != nil else { return }
        #if os(iOS)
        let device = UIDevice.current
        let reading = device.batteryLevel
        switch device.batteryState {
        case .unplugged: charge = .unplugged
        case .charging: charge = .charging
        case .full: charge = .full
        default: charge = .unknown
        }
        #elseif os(watchOS)
        let device = WKInterfaceDevice.current()
        let reading = device.batteryLevel
        switch device.batteryState {
        case .unplugged: charge = .unplugged
        case .charging: charge = .charging
        case .full: charge = .full
        default: charge = .unknown
        }
        #else
        let reading: Float = -1
        #endif
        batteryLevel = reading.isFinite && (0...1).contains(reading) ? Double(reading) : nil
    }
}

struct DeviceStatusStrip: View {
    @ObservedObject var model:DeviceStatusModel
    @Environment(\.scenePhase) private var phase
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                Image(systemName: model.charge == .charging ? "battery.100percent.bolt" : batterySymbol)
                Text(model.batteryLevel.map { "\(Int(($0 * 100).rounded()))%" } ?? "–")
                    .monospacedDigit()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Батарея")
            .accessibilityValue("\(model.batteryLevel.map { "\(Int(($0 * 100).rounded()))%" } ?? "Неизвестно"), \(model.charge.label)")
            Image(systemName: model.connection.symbol)
                .accessibilityLabel(model.connection.label)
        }
        .font(.system(.caption2, design: .monospaced).weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
        .task(id: phase) {
            guard phase == .active else { model.stop(); return }
            model.start()
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 20_000_000_000) } catch { break }
                guard !Task.isCancelled else { break }
                model.sampleBattery()
            }
        }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for:UIDevice.batteryStateDidChangeNotification)){_ in
            if phase == .active{model.sampleBattery()}
        }
        .onReceive(NotificationCenter.default.publisher(for:UIDevice.batteryLevelDidChangeNotification)){_ in
            if phase == .active{model.sampleBattery()}
        }
        #endif
        .onChange(of: phase) { _, value in if value != .active { model.stop() } }
        .onDisappear { model.stop() }
    }
    private var batterySymbol: String {
        guard let level = model.batteryLevel else { return "questionmark.circle" }
        switch level {
        case 0..<0.13: return "battery.0percent"
        case 0.13..<0.38: return "battery.25percent"
        case 0.38..<0.63: return "battery.50percent"
        case 0.63..<0.88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}
