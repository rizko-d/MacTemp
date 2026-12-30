import Foundation
import SwiftUI

struct ThermalSensor: Identifiable, Hashable {
    let id: String
    let name: String
    let category: SensorCategory
    let temperatureC: Double
}

enum SensorCategory: String, CaseIterable {
    case cpu = "CPU"
    case gpu = "GPU"
    case ssd = "SSD"
    case battery = "Battery"
    case other = "Other"
}

struct CoreLoad: Identifiable, Hashable {
    let id: Int
    let label: String
    let isPerformance: Bool
    let usagePercent: Double
}

struct ProcessMetric: Identifiable, Hashable {
    let id: Int32
    let name: String
    let cpuPercent: Double
}

enum MemoryPressureLevel: Int {
    case normal = 1
    case warning = 2
    case critical = 4

    var label: String {
        switch self {
        case .normal: return "Normal"
        case .warning: return "Warning"
        case .critical: return "Critical"
        }
    }

    var color: Color {
        switch self {
        case .normal: return .green
        case .warning: return .yellow
        case .critical: return .red
        }
    }
}

struct MemoryMetric {
    let usedBytes: UInt64
    let totalBytes: UInt64
    let swapUsedBytes: UInt64
    let swapTotalBytes: UInt64
    let pressure: MemoryPressureLevel

    var usedPercent: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes) * 100.0, 0), 100)
    }
}

struct BatteryMetric {
    let percentage: Int
    let isCharging: Bool
    let isPluggedIn: Bool
    let timeRemainingMinutes: Int?
    let watts: Double?
    let cycleCount: Int?
    let healthPercent: Double?
}

struct FanMetric: Identifiable, Hashable {
    let id: Int
    let rpm: Int
}

struct NetworkMetric {
    let downloadBytesPerSec: Double
    let uploadBytesPerSec: Double
    let localIP: String?
    let wifiSSID: String?
    let wifiRSSI: Int?

    var signalQualityLabel: String? {
        guard let rssi = wifiRSSI, rssi < 0 else { return nil }
        switch rssi {
        case -55...0: return "Excellent"
        case -67 ..< -55: return "Good"
        case -78 ..< -67: return "Fair"
        default: return "Weak"
        }
    }
}

struct DiskMetric {
    let freeBytes: UInt64
    let totalBytes: UInt64

    var usedBytes: UInt64 {
        totalBytes > freeBytes ? (totalBytes - freeBytes) : 0
    }

    var usedPercent: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes) * 100.0, 0), 100)
    }
}

struct SystemSnapshot {
    let timestamp: Date
    let cpuAvgC: Double?
    let cpuMaxC: Double?
    let gpuAvgC: Double?
    let gpuUsagePercent: Double?
    let ssdC: Double?
    let batteryTempC: Double?
    let cpuUsagePercent: Double
    let perCoreLoads: [CoreLoad]
    let isLowPowerMode: Bool
    let thermalState: ProcessInfo.ThermalState
    let sensors: [ThermalSensor]
    let topProcesses: [ProcessMetric]
    let memory: MemoryMetric
    let battery: BatteryMetric?
    let fans: [FanMetric]
    let network: NetworkMetric
    let disk: DiskMetric
    let uptimeSeconds: TimeInterval
}

enum TempUnit: String, CaseIterable {
    case celsius = "°C"
    case fahrenheit = "°F"

    func convert(_ celsius: Double) -> Double {
        switch self {
        case .celsius: return celsius
        case .fahrenheit: return celsius * 9.0 / 5.0 + 32.0
        }
    }

    func format(_ celsius: Double?, decimals: Int = 0) -> String {
        guard let c = celsius else { return "--" + rawValue }
        let val = convert(c)
        return String(format: "%.\(decimals)f%@", val, rawValue)
    }
}

enum MenuBarStyle: String, CaseIterable {
    case tempOnly = "Temp"
    case tempAndCPU = "Temp + CPU"
    case tempAndRAM = "Temp + RAM"
    case tempAndNet = "Temp + Net"
}

enum ByteFormatter {
    static func gigabytes(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        return String(format: "%.1f GB", gb)
    }

    static func speed(_ bytesPerSec: Double, compact: Bool = false) -> String {
        if bytesPerSec >= 1_048_576 {
            let mb = bytesPerSec / 1_048_576.0
            return compact ? String(format: "%.1fM", mb) : String(format: "%.1f MB/s", mb)
        } else if bytesPerSec >= 1024 {
            let kb = bytesPerSec / 1024.0
            return compact ? String(format: "%.0fK", kb) : String(format: "%.0f KB/s", kb)
        } else {
            return compact ? "0K" : "0 KB/s"
        }
    }

    static func uptime(_ seconds: TimeInterval) -> String {
        let totalMinutes = max(0, Int(seconds) / 60)
        let days = totalMinutes / 1440
        let hours = (totalMinutes % 1440) / 60
        let mins = totalMinutes % 60
        if days > 0 {
            return "\(days)d \(hours)h \(mins)m"
        } else if hours > 0 {
            return "\(hours)h \(mins)m"
        } else {
            return "\(mins)m"
        }
    }
}
