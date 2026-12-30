import Foundation
import SwiftUI
import AppKit
import ServiceManagement
import Darwin

@MainActor
final class TempMonitor: ObservableObject {
    @Published private(set) var snapshot: SystemSnapshot
    @Published private(set) var historyC: [Double] = []

    @Published var unit: TempUnit {
        didSet { UserDefaults.standard.set(unit.rawValue, forKey: "unit") }
    }
    @Published var refreshInterval: TimeInterval {
        didSet {
            UserDefaults.standard.set(refreshInterval, forKey: "refreshInterval")
            restartTimer()
        }
    }
    @Published var menuBarStyle: MenuBarStyle {
        didSet { UserDefaults.standard.set(menuBarStyle.rawValue, forKey: "menuBarStyle") }
    }
    @Published var alertEnabled: Bool {
        didSet { UserDefaults.standard.set(alertEnabled, forKey: "alertEnabled") }
    }
    @Published var alertThresholdC: Double {
        didSet { UserDefaults.standard.set(alertThresholdC, forKey: "alertThresholdC") }
    }
    @Published var dynamicMenuBarColor: Bool {
        didSet { UserDefaults.standard.set(dynamicMenuBarColor, forKey: "dynamicMenuBarColor") }
    }
    @Published var launchAtLogin: Bool = false

    // CSV Recording state
    @Published private(set) var isRecordingCSV: Bool = false
    @Published private(set) var csvSampleCount: Int = 0
    @Published private(set) var lastCSVURL: URL?

    let chipName: String

    nonisolated private let reader = SensorReader()
    private let bgQueue = DispatchQueue(label: "com.rizko.MacTemp.reader", qos: .utility)
    private var timer: Timer?
    private let maxHistoryPoints = 60
    private var lastAlertDate: Date?
    private let alertCooldownSeconds: TimeInterval = 300 // 5 min
    private var csvFileHandle: FileHandle?
    private let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    init() {
        self.chipName = reader.chipName

        let defaults = UserDefaults.standard
        self.unit = TempUnit(rawValue: defaults.string(forKey: "unit") ?? "") ?? .celsius
        let savedInterval = defaults.double(forKey: "refreshInterval")
        self.refreshInterval = savedInterval > 0 ? savedInterval : 2.0
        self.menuBarStyle = MenuBarStyle(rawValue: defaults.string(forKey: "menuBarStyle") ?? "") ?? .tempOnly
        self.alertEnabled = defaults.object(forKey: "alertEnabled") as? Bool ?? true
        let savedThreshold = defaults.double(forKey: "alertThresholdC")
        self.alertThresholdC = savedThreshold > 0 ? savedThreshold : 85.0
        self.dynamicMenuBarColor = defaults.object(forKey: "dynamicMenuBarColor") as? Bool ?? true

        let initial = reader.readSnapshot(includeProcesses: true)
        self.snapshot = initial
        if let cpu = initial.cpuAvgC {
            self.historyC = [cpu]
        }

        if #available(macOS 13.0, *) {
            self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }

        restartTimer()
    }

    deinit {
        timer?.invalidate()
        try? csvFileHandle?.close()
    }

    func refresh() {
        bgQueue.async { [weak self] in
            guard let self else { return }
            let next = self.reader.readSnapshot(includeProcesses: true)
            Task { @MainActor in
                self.apply(next)
            }
        }
    }

    private func apply(_ next: SystemSnapshot) {
        snapshot = next
        if let cpu = next.cpuAvgC {
            historyC.append(cpu)
            if historyC.count > maxHistoryPoints {
                historyC.removeFirst(historyC.count - maxHistoryPoints)
            }
            checkHighTempAlert(cpuTempC: cpu)
        }
        if isRecordingCSV {
            appendCSVRow(next)
        }
    }

    private func restartTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    // MARK: - Process Controls

    func terminateProcess(pid: Int32, force: Bool) {
        let sig = force ? SIGKILL : SIGTERM
        _ = Darwin.kill(pid, sig)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.refresh()
        }
    }

    func openActivityMonitor() {
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - CSV Temperature Logger

    func toggleCSVRecording() {
        if isRecordingCSV {
            stopCSVRecording()
        } else {
            startCSVRecording()
        }
    }

    private func startCSVRecording() {
        let docsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let logsDir = docsDir.appendingPathComponent("MacTempLogs", isDirectory: true)
        try? FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)

        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmmss"
        let fileURL = logsDir.appendingPathComponent("MacTemp-\(df.string(from: Date())).csv")

        let header = "timestamp,cpu_avg_c,cpu_max_c,gpu_avg_c,gpu_usage_pct,cpu_usage_pct,ram_used_gb,ssd_c,battery_c,battery_watts\n"
        do {
            try header.write(to: fileURL, atomically: true, encoding: .utf8)
            let handle = try FileHandle(forWritingTo: fileURL)
            handle.seekToEndOfFile()
            csvFileHandle = handle
            lastCSVURL = fileURL
            csvSampleCount = 0
            isRecordingCSV = true
            appendCSVRow(snapshot)
        } catch {
            isRecordingCSV = false
        }
    }

    private func stopCSVRecording() {
        try? csvFileHandle?.close()
        csvFileHandle = nil
        isRecordingCSV = false
    }

    private func appendCSVRow(_ snap: SystemSnapshot) {
        guard let handle = csvFileHandle else { return }
        let ts = isoFormatter.string(from: snap.timestamp)
        let cpuAvg = snap.cpuAvgC.map { String(format: "%.2f", $0) } ?? ""
        let cpuMax = snap.cpuMaxC.map { String(format: "%.2f", $0) } ?? ""
        let gpuAvg = snap.gpuAvgC.map { String(format: "%.2f", $0) } ?? ""
        let gpuUse = snap.gpuUsagePercent.map { String(format: "%.1f", $0) } ?? ""
        let cpuUse = String(format: "%.1f", snap.cpuUsagePercent)
        let ramGB = String(format: "%.2f", Double(snap.memory.usedBytes) / 1_073_741_824.0)
        let ssd = snap.ssdC.map { String(format: "%.2f", $0) } ?? ""
        let batT = snap.batteryTempC.map { String(format: "%.2f", $0) } ?? ""
        let watts = snap.battery?.watts.map { String(format: "%.2f", $0) } ?? ""

        let row = "\(ts),\(cpuAvg),\(cpuMax),\(gpuAvg),\(gpuUse),\(cpuUse),\(ramGB),\(ssd),\(batT),\(watts)\n"
        if let data = row.data(using: .utf8) {
            handle.write(data)
            csvSampleCount += 1
        }
    }

    func revealLastCSV() {
        guard let url = lastCSVURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - Launch at Login

    func setLaunchAtLogin(_ enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                launchAtLogin = (SMAppService.mainApp.status == .enabled)
            } catch {
                launchAtLogin = (SMAppService.mainApp.status == .enabled)
            }
        }
    }

    // MARK: - High Temperature Notification

    private func checkHighTempAlert(cpuTempC: Double) {
        guard alertEnabled, cpuTempC >= alertThresholdC else { return }
        let now = Date()
        if let last = lastAlertDate, now.timeIntervalSince(last) < alertCooldownSeconds {
            return
        }
        lastAlertDate = now
        sendNotification(
            title: "MacTemp — High CPU Temperature",
            body: "CPU reached \(unit.format(cpuTempC, decimals: 1)) (threshold \(unit.format(alertThresholdC, decimals: 0)))."
        )
    }

    func sendTestNotification() {
        let currentStr = unit.format(snapshot.cpuAvgC, decimals: 1)
        sendNotification(
            title: "MacTemp — Alert Test",
            body: "Current CPU temperature is \(currentStr)."
        )
    }

    private func sendNotification(title: String, body: String) {
        let safeTitle = title.replacingOccurrences(of: "\"", with: "\\\"")
        let safeBody = body.replacingOccurrences(of: "\"", with: "\\\"")
        let script = "display notification \"\(safeBody)\" with title \"\(safeTitle)\" sound name \"Submarine\""

        bgQueue.async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", script]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
        }
    }

    // MARK: - Dynamic Menu Bar Icon & Label

    var menuBarAlertNSColor: NSColor? {
        guard dynamicMenuBarColor, let cpu = snapshot.cpuAvgC else { return nil }
        if cpu >= alertThresholdC {
            return .systemRed
        } else if cpu >= 70.0 {
            return .systemOrange
        }
        return nil
    }

    var menuBarIconImage: NSImage {
        let symbolName: String
        if let cpu = snapshot.cpuAvgC, cpu >= alertThresholdC {
            symbolName = "thermometer.high"
        } else if isRecordingCSV {
            symbolName = "record.circle.fill"
        } else {
            symbolName = "thermometer.medium"
        }

        let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: "MacTemp") ?? NSImage()
        if isRecordingCSV {
            let config = NSImage.SymbolConfiguration(paletteColors: [.systemRed])
            let colored = base.withSymbolConfiguration(config) ?? base
            colored.isTemplate = false
            return colored
        }
        if let alertColor = menuBarAlertNSColor {
            let config = NSImage.SymbolConfiguration(paletteColors: [alertColor])
            let colored = base.withSymbolConfiguration(config) ?? base
            colored.isTemplate = false
            return colored
        }
        base.isTemplate = true
        return base
    }

    var menuBarLabel: String {
        let tempStr = unit.format(snapshot.cpuAvgC, decimals: 0)
        switch menuBarStyle {
        case .tempOnly:
            return tempStr
        case .tempAndCPU:
            return "\(tempStr) · \(Int(snapshot.cpuUsagePercent.rounded()))%"
        case .tempAndRAM:
            return "\(tempStr) · \(Int(snapshot.memory.usedPercent.rounded()))%"
        case .tempAndNet:
            return "\(tempStr) · ↓\(ByteFormatter.speed(snapshot.network.downloadBytesPerSec, compact: true))"
        }
    }

    var thermalStatusText: String {
        switch snapshot.thermalState {
        case .nominal: return "Normal"
        case .fair: return "Warm"
        case .serious: return "Hot"
        case .critical: return "Critical"
        @unknown default: return "Normal"
        }
    }

    var thermalStatusColor: Color {
        switch snapshot.thermalState {
        case .nominal:
            if let cpu = snapshot.cpuAvgC, cpu >= 75 { return .orange }
            return .green
        case .fair: return .yellow
        case .serious: return .orange
        case .critical: return .red
        @unknown default: return .green
        }
    }

    func color(for celsius: Double?) -> Color {
        guard let c = celsius else { return .secondary }
        switch c {
        case ..<48: return .cyan
        case 48..<65: return .green
        case 65..<80: return .orange
        default: return .red
        }
    }
}
