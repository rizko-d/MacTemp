import SwiftUI
import AppKit

enum PopoverTab: String, CaseIterable {
    case overview = "Overview"
    case details = "Details"
    case clean = "Clean"
    case settings = "Settings"
}

enum CleanScope: String, CaseIterable {
    case quick = "Quick Clean"
    case admin = "Deep Clean (Admin)"
}

struct MenuBarPopoverView: View {
    @ObservedObject var monitor: TempMonitor
    @ObservedObject var cleaner: DiskCleaner
    @State private var selectedTab: PopoverTab
    @State private var cleanScope: CleanScope = .quick
    @State private var copiedIP = false
    @State private var confirmKillPID: Int32? = nil
    @State private var confirmClean = false

    init(monitor: TempMonitor, cleaner: DiskCleaner, initialTab: PopoverTab = .overview) {
        self.monitor = monitor
        self.cleaner = cleaner
        self._selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 12) {
            headerSection
            tabBar

            Group {
                switch selectedTab {
                case .overview:
                    overviewTab
                case .details:
                    detailsTab
                case .clean:
                    cleanTab
                case .settings:
                    settingsTab
                }
            }

            Divider()
            footerBar
        }
        .padding(14)
        .frame(width: 364)
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(PopoverTab.allCases, id: \.self) { tab in
                let isSelected = (selectedTab == tab)
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .white : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? Color.accentColor : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.quaternary.opacity(0.6))
        )
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("MacTemp")
                        .font(.system(size: 14, weight: .semibold))
                    if monitor.isRecordingCSV {
                        HStack(spacing: 3) {
                            Circle().fill(.red).frame(width: 6, height: 6)
                            Text("REC")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.red)
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.red.opacity(0.14))
                        .clipShape(Capsule())
                    }
                }
                Text("\(monitor.chipName) · Up \(ByteFormatter.uptime(monitor.snapshot.uptimeSeconds))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if monitor.snapshot.isLowPowerMode {
                HStack(spacing: 3) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9))
                    Text("Low Power")
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(.yellow)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.yellow.opacity(0.15))
                .clipShape(Capsule())
            }
            HStack(spacing: 5) {
                Circle()
                    .fill(monitor.thermalStatusColor)
                    .frame(width: 7, height: 7)
                Text(monitor.thermalStatusText)
                    .font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(monitor.thermalStatusColor.opacity(0.14))
            .clipShape(Capsule())
        }
    }

    // MARK: - Tab 1: Overview

    private var overviewTab: some View {
        VStack(spacing: 9) {
            heroCard
            tempTilesGrid
            if !monitor.snapshot.fans.isEmpty {
                fansCard
            }
            if !monitor.snapshot.perCoreLoads.isEmpty {
                perCoreCard
            }
            systemMetricsCard
            if let battery = monitor.snapshot.battery {
                batteryCard(battery)
            }
        }
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("CPU TEMPERATURE")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(monitor.unit.format(monitor.snapshot.cpuAvgC, decimals: 1))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(monitor.color(for: monitor.snapshot.cpuAvgC))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("MAX")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(monitor.unit.format(monitor.snapshot.cpuMaxC, decimals: 1))
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
            }

            SparklineView(
                values: monitor.historyC,
                lineColor: monitor.color(for: monitor.snapshot.cpuAvgC)
            )
            .frame(height: 30)
        }
        .padding(10)
        .background(.quaternary.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var tempTilesGrid: some View {
        HStack(spacing: 8) {
            metricTile(
                title: "GPU",
                icon: "cpu",
                tempC: monitor.snapshot.gpuAvgC,
                subtitle: monitor.snapshot.gpuUsagePercent.map { String(format: "%.0f%% load", $0) }
            )
            metricTile(
                title: "SSD",
                icon: "internaldrive",
                tempC: monitor.snapshot.ssdC,
                subtitle: nil
            )
            metricTile(
                title: "Battery",
                icon: "battery.100",
                tempC: monitor.snapshot.batteryTempC,
                subtitle: nil
            )
        }
    }

    private func metricTile(title: String, icon: String, tempC: Double?, subtitle: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(monitor.unit.format(tempC, decimals: 1))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(monitor.color(for: tempC))
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.quaternary.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var fansCard: some View {
        HStack(spacing: 8) {
            Image(systemName: "fanblades")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text("Fans")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer()
            ForEach(monitor.snapshot.fans) { fan in
                Text("#\(fan.id + 1): \(fan.rpm) RPM")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var perCoreCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("CPU CORES")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "Total %.0f%%", monitor.snapshot.cpuUsagePercent))
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }

            HStack(alignment: .bottom, spacing: 5) {
                ForEach(monitor.snapshot.perCoreLoads) { core in
                    VStack(spacing: 3) {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(.quaternary)
                                .frame(height: 28)
                            RoundedRectangle(cornerRadius: 3)
                                .fill(core.isPerformance ? Color.orange : Color.cyan)
                                .frame(height: max(2, 28 * CGFloat(core.usagePercent / 100.0)))
                        }
                        Text(core.label)
                            .font(.system(size: 8, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(9)
        .background(.quaternary.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var systemMetricsCard: some View {
        let mem = monitor.snapshot.memory
        let disk = monitor.snapshot.disk
        let net = monitor.snapshot.network

        return VStack(spacing: 8) {
            // GPU Load
            if let gpuUse = monitor.snapshot.gpuUsagePercent {
                progressRow(
                    title: "GPU Load",
                    valueText: String(format: "%.0f%%", gpuUse),
                    fraction: gpuUse / 100.0,
                    tint: .teal
                )
            }

            // RAM + Pressure + Swap
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("Memory")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(mem.pressure.label)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(mem.pressure.color)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(mem.pressure.color.opacity(0.15))
                        .clipShape(Capsule())
                    Spacer()
                    Text("\(ByteFormatter.gigabytes(mem.usedBytes)) / \(ByteFormatter.gigabytes(mem.totalBytes))")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                barTrack(fraction: mem.usedPercent / 100.0, tint: mem.pressure.color)
                if mem.swapUsedBytes > 0 {
                    Text("Swap used: \(ByteFormatter.gigabytes(mem.swapUsedBytes))")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            // Disk
            progressRow(
                title: "Disk",
                valueText: "\(ByteFormatter.gigabytes(disk.freeBytes)) free",
                fraction: disk.usedPercent / 100.0,
                tint: disk.usedPercent > 85 ? .orange : .indigo
            )

            // Network + Wi-Fi + Local IP
            VStack(spacing: 4) {
                HStack {
                    HStack(spacing: 4) {
                        Image(systemName: "wifi")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Text(net.wifiSSID ?? "Network")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if let quality = net.signalQualityLabel {
                            Text("· \(quality)")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        Label(ByteFormatter.speed(net.downloadBytesPerSec), systemImage: "arrow.down")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.cyan)
                        Label(ByteFormatter.speed(net.uploadBytesPerSec), systemImage: "arrow.up")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.purple)
                    }
                }

                if let ip = net.localIP {
                    HStack {
                        Text("Local IP: \(ip)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(ip, forType: .string)
                            copiedIP = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                copiedIP = false
                            }
                        } label: {
                            Label(copiedIP ? "Copied" : "Copy IP", systemImage: copiedIP ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10))
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(copiedIP ? .green : .accentColor)
                    }
                }
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func batteryCard(_ battery: BatteryMetric) -> some View {
        VStack(spacing: 5) {
            HStack {
                Image(systemName: batteryIconName(battery))
                    .font(.system(size: 13))
                    .foregroundStyle(battery.isCharging ? .green : (battery.percentage <= 20 ? .red : .primary))
                Text("\(battery.percentage)%")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(batteryStatusText(battery))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                if let watts = battery.watts {
                    let sign = watts >= 0 ? "+" : ""
                    Text(String(format: "%@%.1f W", sign, watts))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(watts >= 0 ? .green : .orange)
                }
            }

            HStack(spacing: 12) {
                if let health = battery.healthPercent {
                    Label(String(format: "Health %.0f%%", health), systemImage: "heart.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                if let cycles = battery.cycleCount {
                    Label("\(cycles) cycles", systemImage: "arrow.triangle.2.circlepath")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let mins = battery.timeRemainingMinutes {
                    let h = mins / 60
                    let m = mins % 60
                    Text(h > 0 ? "\(h)h \(m)m left" : "\(m)m left")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(9)
        .background(.quaternary.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func batteryIconName(_ b: BatteryMetric) -> String {
        if b.isCharging { return "battery.100.bolt" }
        switch b.percentage {
        case 76...100: return "battery.100"
        case 51...75: return "battery.75"
        case 26...50: return "battery.50"
        case 11...25: return "battery.25"
        default: return "battery.0"
        }
    }

    private func batteryStatusText(_ b: BatteryMetric) -> String {
        if b.isCharging { return "Charging" }
        if b.isPluggedIn { return "Plugged In" }
        return "On Battery"
    }

    private func progressRow(title: String, valueText: String, fraction: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            barTrack(fraction: fraction, tint: tint)
        }
    }

    private func barTrack(fraction: Double, tint: Color) -> some View {
        let clamped = min(max(fraction, 0), 1)
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(tint)
                    .frame(width: max(4, geo.size.width * CGFloat(clamped)))
            }
        }
        .frame(height: 5)
    }

    // MARK: - Tab 2: Details (Top Processes + Quick Quit & All Sensors)

    private var detailsTab: some View {
        VStack(spacing: 10) {
            // Top CPU Processes
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("TOP CPU PROCESSES")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        monitor.openActivityMonitor()
                    } label: {
                        Label("Activity Monitor", systemImage: "waveform.path.ecg")
                            .font(.system(size: 10))
                    }
                    .buttonStyle(.borderless)
                }

                if monitor.snapshot.topProcesses.isEmpty {
                    Text("No process data")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(monitor.snapshot.topProcesses) { proc in
                        VStack(spacing: 4) {
                            HStack(spacing: 6) {
                                Text(proc.name)
                                    .font(.system(size: 11, weight: .medium))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text(String(format: "%.1f%%", proc.cpuPercent))
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(proc.cpuPercent >= 50 ? .orange : .primary)

                                if confirmKillPID == proc.id {
                                    Button("Quit") {
                                        monitor.terminateProcess(pid: proc.id, force: false)
                                        confirmKillPID = nil
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)

                                    Button("Force") {
                                        monitor.terminateProcess(pid: proc.id, force: true)
                                        confirmKillPID = nil
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(.red)
                                    .controlSize(.mini)

                                    Button {
                                        confirmKillPID = nil
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9))
                                    }
                                    .buttonStyle(.borderless)
                                } else {
                                    Button {
                                        confirmKillPID = proc.id
                                    } label: {
                                        Image(systemName: "xmark.circle")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Quit \(proc.name) (PID \(proc.id))")
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .padding(10)
            .background(.quaternary.opacity(0.45))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            // All Thermal Sensors
            VStack(alignment: .leading, spacing: 6) {
                Text("ALL THERMAL SENSORS (\(monitor.snapshot.sensors.count))")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)

                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(monitor.snapshot.sensors) { sensor in
                            HStack {
                                Text(sensor.name)
                                    .font(.system(size: 11))
                                    .lineLimit(1)
                                Spacer()
                                Text(monitor.unit.format(sensor.temperatureC, decimals: 1))
                                    .font(.system(size: 11, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(monitor.color(for: sensor.temperatureC))
                            }
                            .padding(.vertical, 2)
                            .padding(.horizontal, 4)
                        }
                    }
                }
                .frame(height: 190)
            }
            .padding(10)
            .background(.quaternary.opacity(0.45))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    // MARK: - Tab 3: Clean (Disk & Mole-Style Cleaner)

    private var cleanTab: some View {
        let disk = monitor.snapshot.disk

        return VStack(spacing: 10) {
            // Storage Summary Card
            settingsCard {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("FREE DISK SPACE")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(ByteFormatter.gigabytes(disk.freeBytes))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(disk.usedPercent > 85 ? .orange : .cyan)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        if cleaner.hasScanned {
                            Text("CLEANABLE")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text(DiskCleaner.formatSize(cleaner.totalCleanableBytes))
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(cleaner.totalCleanableBytes > 0 ? .green : .secondary)
                        } else {
                            Text("TOTAL")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text(ByteFormatter.gigabytes(disk.totalBytes))
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                    }
                }

                barTrack(fraction: disk.usedPercent / 100.0, tint: disk.usedPercent > 85 ? .orange : .indigo)

                HStack {
                    Text("\(ByteFormatter.gigabytes(disk.usedBytes)) used of \(ByteFormatter.gigabytes(disk.totalBytes))")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        cleaner.scan()
                    } label: {
                        HStack(spacing: 4) {
                            if cleaner.isScanning {
                                ProgressView()
                                    .controlSize(.mini)
                            } else {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 10))
                            }
                            Text(cleaner.isScanning ? "Scanning…" : (cleaner.hasScanned ? "Re-scan" : "Scan Disk"))
                                .font(.system(size: 10.5, weight: .medium))
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(cleaner.isScanning || cleaner.isCleaning)
                }
            }

            // Scope Switcher: Quick Clean vs Deep Clean (Admin)
            HStack(spacing: 4) {
                ForEach(CleanScope.allCases, id: \.self) { scope in
                    let isSelected = (cleanScope == scope)
                    Button {
                        withAnimation(.easeInOut(duration: 0.12)) {
                            cleanScope = scope
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if scope == .admin {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 9))
                            }
                            Text(scope.rawValue)
                                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                        }
                        .foregroundStyle(isSelected ? .white : (scope == .admin ? .orange : .secondary))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? (scope == .admin ? Color.orange : Color.accentColor) : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.quaternary.opacity(0.6))
            )

            // Active Scope Items Card (no cramped scroll needed!)
            settingsCard {
                let currentItems = (cleanScope == .quick) ? cleaner.standardItems : cleaner.adminItems
                HStack {
                    Text(cleanScope == .quick ? "NO PASSWORD REQUIRED" : "REQUIRES MACOS ADMIN PASSWORD")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(cleanScope == .quick ? Color.secondary : Color.orange)
                    Spacer()
                }

                VStack(spacing: 6) {
                    ForEach(currentItems) { item in
                        cleanItemRow(item)
                    }
                }
            }

            // Action / Confirmation Bar
            VStack(spacing: 6) {
                if let msg = cleaner.lastResultMessage {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.green)
                        Text(msg)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.green.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                if confirmClean {
                    HStack(spacing: 8) {
                        Text(cleaner.selectionRequiresAdmin ? "Clean + Admin prompt?" : "Clean selected items?")
                            .font(.system(size: 11, weight: .medium))
                        Spacer()
                        Button("Cancel") {
                            confirmClean = false
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Confirm") {
                            confirmClean = false
                            cleaner.cleanSelected {
                                monitor.refresh()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(cleaner.selectionRequiresAdmin ? .orange : .accentColor)
                        .controlSize(.small)
                    }
                } else {
                    Button {
                        confirmClean = true
                    } label: {
                        HStack(spacing: 6) {
                            if cleaner.isCleaning {
                                ProgressView()
                                    .controlSize(.mini)
                            } else {
                                Image(systemName: cleaner.selectionRequiresAdmin ? "lock.open.fill" : "sparkles")
                                    .font(.system(size: 11))
                            }
                            if cleaner.isCleaning {
                                Text("Cleaning…")
                            } else if cleaner.selectedBytes > 0 {
                                Text("Clean Selected (\(DiskCleaner.formatSize(cleaner.selectedBytes)))")
                            } else {
                                Text("Clean Selected")
                            }
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(cleaner.selectionRequiresAdmin ? .orange : .accentColor)
                    .controlSize(.regular)
                    .disabled(!cleaner.hasAnySelection || cleaner.isScanning || cleaner.isCleaning)
                }
            }
        }
        .onAppear {
            if !cleaner.hasScanned && !cleaner.isScanning {
                cleaner.scan()
            }
        }
    }

    private func cleanItemRow(_ item: CleanItem) -> some View {
        Button {
            cleaner.toggleSelection(item.id)
            confirmClean = false
        } label: {
            HStack(spacing: 8) {
                Image(systemName: item.isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundStyle(item.isSelected ? (item.requiresAdmin ? Color.orange : Color.accentColor) : .secondary)

                Image(systemName: item.icon)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 14)

                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(item.subtitle)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if item.isActionOnly {
                    Text("Action")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                } else if cleaner.isScanning && !cleaner.hasScanned {
                    Text("…")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                } else {
                    Text(DiskCleaner.formatSize(item.sizeBytes))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(item.sizeBytes > 104_857_600 ? .orange : .secondary)
                }
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 4: Settings

    private var settingsTab: some View {
        VStack(spacing: 10) {
            // Card 1: General (Unit & Refresh)
            settingsCard {
                HStack {
                    Label("Temperature Unit", systemImage: "thermometer.medium")
                        .font(.system(size: 12))
                    Spacer()
                    pillSegment(
                        options: TempUnit.allCases.map { ($0, $0.rawValue) },
                        selection: $monitor.unit
                    )
                }

                Divider().opacity(0.5)

                HStack {
                    Label("Refresh Rate", systemImage: "arrow.clockwise")
                        .font(.system(size: 12))
                    Spacer()
                    pillSegment(
                        options: [(1.0, "1s"), (2.0, "2s"), (5.0, "5s")],
                        selection: $monitor.refreshInterval
                    )
                }
            }

            // Card 2: Menu Bar
            settingsCard {
                HStack {
                    Label("Menu Bar Display", systemImage: "menubar.rectangle")
                        .font(.system(size: 12))
                    Spacer()
                    Picker("", selection: $monitor.menuBarStyle) {
                        ForEach(MenuBarStyle.allCases, id: \.self) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .labelsHidden()
                    .frame(width: 118)
                }

                Divider().opacity(0.5)

                switchRow(
                    title: "Dynamic Alert Color",
                    subtitle: "Highlight icon orange/red when hot",
                    icon: "paintpalette",
                    isOn: $monitor.dynamicMenuBarColor
                )
            }

            // Card 3: Alerts
            settingsCard {
                switchRow(
                    title: "High Temperature Alert",
                    subtitle: "Notify when CPU exceeds threshold",
                    icon: "bell.badge",
                    isOn: $monitor.alertEnabled
                )

                if monitor.alertEnabled {
                    Divider().opacity(0.5)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Threshold")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                monitor.sendTestNotification()
                            } label: {
                                Label("Test Alert", systemImage: "paperplane")
                                    .font(.system(size: 10.5, weight: .medium))
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(Color.accentColor)
                        }

                        pillSegment(
                            options: [(75.0, "75°C"), (80.0, "80°C"), (85.0, "85°C"), (90.0, "90°C")],
                            selection: $monitor.alertThresholdC,
                            expand: true
                        )
                    }
                }
            }

            // Card 4: CSV Logger
            settingsCard {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Label("CSV Logger", systemImage: "doc.text")
                                .font(.system(size: 12))
                            if monitor.isRecordingCSV {
                                Text("\(monitor.csvSampleCount) rows")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.red)
                            }
                        }
                        Text("Documents/MacTempLogs")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if monitor.lastCSVURL != nil {
                        Button {
                            monitor.revealLastCSV()
                        } label: {
                            Image(systemName: "folder")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Reveal CSV in Finder")
                    }
                    Button {
                        monitor.toggleCSVRecording()
                    } label: {
                        Label(
                            monitor.isRecordingCSV ? "Stop" : "Record",
                            systemImage: monitor.isRecordingCSV ? "stop.fill" : "record.circle"
                        )
                        .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(monitor.isRecordingCSV ? .red : .accentColor)
                    .controlSize(.small)
                }
            }

            // Card 5: Startup
            settingsCard {
                switchRow(
                    title: "Launch at Login",
                    subtitle: "Start automatically with macOS",
                    icon: "power",
                    isOn: Binding(
                        get: { monitor.launchAtLogin },
                        set: { monitor.setLaunchAtLogin($0) }
                    )
                )
            }
        }
    }

    private func settingsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            content()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.42))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.07), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func switchRow(title: String, subtitle: String, icon: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12))
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
    }

    private func pillSegment<T: Hashable>(
        options: [(T, String)],
        selection: Binding<T>,
        expand: Bool = false
    ) -> some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, label in
                let isSelected = (selection.wrappedValue == value)
                Button {
                    withAnimation(.easeInOut(duration: 0.12)) {
                        selection.wrappedValue = value
                    }
                } label: {
                    Text(label)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium, design: .rounded))
                        .foregroundStyle(isSelected ? .white : .secondary)
                        .padding(.horizontal, expand ? 4 : 9)
                        .padding(.vertical, 4)
                        .frame(maxWidth: expand ? .infinity : nil)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isSelected ? Color.accentColor : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(.quaternary.opacity(0.65))
        )
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack {
            Text("Updated \(monitor.snapshot.timestamp.formatted(date: .omitted, time: .standard))")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }
}

struct SparklineView: View {
    let values: [Double]
    let lineColor: Color

    var body: some View {
        GeometryReader { geo in
            if values.count >= 2 {
                let minVal = min((values.min() ?? 30) - 3, 35)
                let maxVal = max((values.max() ?? 70) + 3, minVal + 15)
                let span = max(maxVal - minVal, 1)

                let points: [CGPoint] = values.enumerated().map { idx, val in
                    let x = geo.size.width * CGFloat(idx) / CGFloat(values.count - 1)
                    let normY = (val - minVal) / span
                    let y = geo.size.height * (1.0 - CGFloat(normY))
                    return CGPoint(x: x, y: y)
                }

                ZStack {
                    Path { path in
                        guard let first = points.first, let last = points.last else { return }
                        path.move(to: CGPoint(x: first.x, y: geo.size.height))
                        path.addLine(to: first)
                        for pt in points.dropFirst() {
                            path.addLine(to: pt)
                        }
                        path.addLine(to: CGPoint(x: last.x, y: geo.size.height))
                        path.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [lineColor.opacity(0.28), lineColor.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    Path { path in
                        guard let first = points.first else { return }
                        path.move(to: first)
                        for pt in points.dropFirst() {
                            path.addLine(to: pt)
                        }
                    }
                    .stroke(lineColor, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
            } else {
                Text("Collecting samples…")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}
