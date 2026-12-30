import Foundation
import IOKit
import CoreWLAN
import Darwin

final class SensorReader {
    // MARK: - Private IOHID function pointers
    private typealias IOHIDEventSystemClientRef = CFTypeRef
    private typealias IOHIDServiceClientRef = CFTypeRef
    private typealias IOHIDEventRef = CFTypeRef

    private typealias CreateFn = @convention(c) (CFAllocator?) -> IOHIDEventSystemClientRef?
    private typealias SetMatchingFn = @convention(c) (IOHIDEventSystemClientRef, CFDictionary) -> Void
    private typealias CopyServicesFn = @convention(c) (IOHIDEventSystemClientRef) -> CFArray?
    private typealias CopyPropertyFn = @convention(c) (IOHIDServiceClientRef, CFString) -> CFTypeRef?
    private typealias CopyEventFn = @convention(c) (IOHIDServiceClientRef, Int64, Int32, Int64) -> IOHIDEventRef?
    private typealias GetFloatValueFn = @convention(c) (IOHIDEventRef, Int32) -> Double

    private let createClient: CreateFn?
    private let setMatching: SetMatchingFn?
    private let copyServices: CopyServicesFn?
    private let copyProperty: CopyPropertyFn?
    private let copyEvent: CopyEventFn?
    private let getFloatValue: GetFloatValueFn?
    private var hidClient: IOHIDEventSystemClientRef?

    // CPU total tick delta state
    private var prevUser: UInt32 = 0
    private var prevSystem: UInt32 = 0
    private var prevIdle: UInt32 = 0
    private var prevNice: UInt32 = 0
    private var hasPrevCPU = false

    // Per-core tick delta state
    private var prevCoreTicks: [(user: Int32, sys: Int32, idle: Int32, nice: Int32)] = []
    private let eCoreCount: Int
    private let pCoreCount: Int

    // Network byte delta state
    private var prevNetIn: UInt64 = 0
    private var prevNetOut: UInt64 = 0
    private var prevNetTime: Date?

    // SMC connection for Fan RPM (if present)
    private var smcConnection: io_connect_t = 0

    let chipName: String

    init() {
        self.chipName = SensorReader.readChipName()
        self.pCoreCount = SensorReader.readSysctlInt("hw.perflevel0.physicalcpu") ?? 0
        self.eCoreCount = SensorReader.readSysctlInt("hw.perflevel1.physicalcpu") ?? 0

        if let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) {
            createClient = dlsym(handle, "IOHIDEventSystemClientCreate").map { unsafeBitCast($0, to: CreateFn.self) }
            setMatching = dlsym(handle, "IOHIDEventSystemClientSetMatching").map { unsafeBitCast($0, to: SetMatchingFn.self) }
            copyServices = dlsym(handle, "IOHIDEventSystemClientCopyServices").map { unsafeBitCast($0, to: CopyServicesFn.self) }
            copyProperty = dlsym(handle, "IOHIDServiceClientCopyProperty").map { unsafeBitCast($0, to: CopyPropertyFn.self) }
            copyEvent = dlsym(handle, "IOHIDServiceClientCopyEvent").map { unsafeBitCast($0, to: CopyEventFn.self) }
            getFloatValue = dlsym(handle, "IOHIDEventGetFloatValue").map { unsafeBitCast($0, to: GetFloatValueFn.self) }

            if let create = createClient, let match = setMatching, let client = create(kCFAllocatorDefault) {
                let criteria: [String: Any] = [
                    "PrimaryUsagePage": 0xff00,
                    "PrimaryUsage": 5
                ]
                match(client, criteria as CFDictionary)
                hidClient = client
            }
        } else {
            createClient = nil
            setMatching = nil
            copyServices = nil
            copyProperty = nil
            copyEvent = nil
            getFloatValue = nil
        }

        openSMC()

        // Prime delta counters
        _ = readCPUUsagePercent()
        _ = readPerCoreLoads()
        _ = readNetworkMetric()
    }

    deinit {
        if smcConnection != 0 {
            IOServiceClose(smcConnection)
        }
    }

    func readSnapshot(includeProcesses: Bool = true) -> SystemSnapshot {
        let sensors = readHIDThermalSensors()

        let cpuSensors = sensors.filter { $0.category == .cpu }
        let gpuSensors = sensors.filter { $0.category == .gpu }
        let ssdSensors = sensors.filter { $0.category == .ssd }
        let batterySensors = sensors.filter { $0.category == .battery }

        return SystemSnapshot(
            timestamp: Date(),
            cpuAvgC: average(cpuSensors.map(\.temperatureC)),
            cpuMaxC: cpuSensors.map(\.temperatureC).max(),
            gpuAvgC: average(gpuSensors.map(\.temperatureC)),
            gpuUsagePercent: readGPUUsagePercent(),
            ssdC: average(ssdSensors.map(\.temperatureC)),
            batteryTempC: average(batterySensors.map(\.temperatureC)),
            cpuUsagePercent: readCPUUsagePercent(),
            perCoreLoads: readPerCoreLoads(),
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            thermalState: ProcessInfo.processInfo.thermalState,
            sensors: sensors,
            topProcesses: includeProcesses ? readTopProcesses(limit: 5) : [],
            memory: readMemoryMetric(),
            battery: readBatteryMetric(),
            fans: readFans(),
            network: readNetworkMetric(),
            disk: readDiskMetric(),
            uptimeSeconds: readUptimeSeconds()
        )
    }

    // MARK: - Thermal Sensors (IOKit HID)

    private func readHIDThermalSensors() -> [ThermalSensor] {
        guard let client = hidClient,
              let copyServices = copyServices,
              let copyProperty = copyProperty,
              let copyEvent = copyEvent,
              let getFloatValue = getFloatValue,
              let services = copyServices(client) as? [IOHIDServiceClientRef] else {
            return []
        }

        var grouped: [String: [Double]] = [:]
        for svc in services {
            guard let name = copyProperty(svc, "Product" as CFString) as? String,
                  let event = copyEvent(svc, 15, 0, 0) else {
                continue
            }
            let temp = getFloatValue(event, 15 << 16)
            guard temp > 1.0 && temp < 130.0 else { continue }
            grouped[name, default: []].append(temp)
        }

        return grouped.compactMap { name, values -> ThermalSensor? in
            guard let avg = average(values) else { return nil }
            return ThermalSensor(
                id: name,
                name: name,
                category: classify(sensorName: name),
                temperatureC: avg
            )
        }
        .sorted { lhs, rhs in
            if lhs.category != rhs.category {
                return SensorCategory.allCases.firstIndex(of: lhs.category)! <
                       SensorCategory.allCases.firstIndex(of: rhs.category)!
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private func classify(sensorName: String) -> SensorCategory {
        let lower = sensorName.lowercased()
        if lower.hasPrefix("pmu tdie") || lower.contains("eacc") || lower.contains("pacc") || lower.contains("cpu") {
            return .cpu
        }
        if lower.hasPrefix("pmu2 tdie") || lower.contains("gpu") || lower.contains("soc") {
            return .gpu
        }
        if lower.contains("nand") || lower.contains("ssd") {
            return .ssd
        }
        if lower.contains("battery") || lower.contains("gas gauge") {
            return .battery
        }
        return .other
    }

    private func average(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    // MARK: - GPU Utilization % (IOAccelerator)

    private func readGPUUsagePercent() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var propsRef: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let props = propsRef?.takeRetainedValue() as? [String: Any],
               let stats = props["PerformanceStatistics"] as? [String: Any] {
                if let util = stats["Device Utilization %"] as? NSNumber {
                    return min(max(util.doubleValue, 0), 100)
                }
                if let renderer = stats["Renderer Utilization %"] as? NSNumber {
                    return min(max(renderer.doubleValue, 0), 100)
                }
            }
        }
        return nil
    }

    // MARK: - CPU Total & Per-Core Load

    private func readCPUUsagePercent() -> Double {
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        var info = host_cpu_load_info()

        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }

        let user = info.cpu_ticks.0
        let system = info.cpu_ticks.1
        let idle = info.cpu_ticks.2
        let nice = info.cpu_ticks.3

        defer {
            prevUser = user
            prevSystem = system
            prevIdle = idle
            prevNice = nice
            hasPrevCPU = true
        }

        guard hasPrevCPU else { return 0 }

        let dUser = Double(user &- prevUser)
        let dSystem = Double(system &- prevSystem)
        let dIdle = Double(idle &- prevIdle)
        let dNice = Double(nice &- prevNice)
        let total = dUser + dSystem + dIdle + dNice
        guard total > 0 else { return 0 }

        return min(max(((dUser + dSystem + dNice) / total) * 100.0, 0), 100)
    }

    private func readPerCoreLoads() -> [CoreLoad] {
        var cpuCount: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCpuInfo: mach_msg_type_number_t = 0

        let kr = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &cpuCount,
            &cpuInfo,
            &numCpuInfo
        )
        guard kr == KERN_SUCCESS, let info = cpuInfo else { return [] }
        defer {
            let size = vm_size_t(numCpuInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        let count = Int(cpuCount)
        var currentTicks: [(user: Int32, sys: Int32, idle: Int32, nice: Int32)] = []
        currentTicks.reserveCapacity(count)

        let stride = Int(CPU_STATE_MAX)
        for i in 0..<count {
            let base = i * stride
            currentTicks.append((
                user: info[base + Int(CPU_STATE_USER)],
                sys: info[base + Int(CPU_STATE_SYSTEM)],
                idle: info[base + Int(CPU_STATE_IDLE)],
                nice: info[base + Int(CPU_STATE_NICE)]
            ))
        }

        defer { prevCoreTicks = currentTicks }
        guard prevCoreTicks.count == count else {
            return (0..<count).map { makeCoreLoad(index: $0, usage: 0) }
        }

        var loads: [CoreLoad] = []
        loads.reserveCapacity(count)
        for i in 0..<count {
            let cur = currentTicks[i]
            let prev = prevCoreTicks[i]
            let dUser = Double(cur.user &- prev.user)
            let dSys = Double(cur.sys &- prev.sys)
            let dIdle = Double(cur.idle &- prev.idle)
            let dNice = Double(cur.nice &- prev.nice)
            let total = dUser + dSys + dIdle + dNice
            let pct = total > 0 ? min(max(((dUser + dSys + dNice) / total) * 100.0, 0), 100) : 0
            loads.append(makeCoreLoad(index: i, usage: pct))
        }
        return loads
    }

    private func makeCoreLoad(index: Int, usage: Double) -> CoreLoad {
        // On Apple Silicon, lower logical core indices are E-cores, upper indices are P-cores
        if eCoreCount > 0 && pCoreCount > 0 {
            if index < eCoreCount {
                return CoreLoad(id: index, label: "E\(index + 1)", isPerformance: false, usagePercent: usage)
            } else {
                return CoreLoad(id: index, label: "P\(index - eCoreCount + 1)", isPerformance: true, usagePercent: usage)
            }
        }
        return CoreLoad(id: index, label: "C\(index + 1)", isPerformance: true, usagePercent: usage)
    }

    // MARK: - Top CPU Processes

    private func readTopProcesses(limit: Int) -> [ProcessMetric] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-Aceo", "pid,pcpu,comm", "-r"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            guard let output = String(data: data, encoding: .utf8) else { return [] }
            var results: [ProcessMetric] = []
            let lines = output.split(separator: "\n").dropFirst()

            for line in lines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                let parts = trimmed.split(maxSplits: 2, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
                guard parts.count == 3,
                      let pid = Int32(parts[0]),
                      let cpu = Double(parts[1]) else {
                    continue
                }
                let rawName = String(parts[2])
                let cleanName = URL(fileURLWithPath: rawName).lastPathComponent
                if cleanName == "ps" { continue }
                results.append(ProcessMetric(id: pid, name: cleanName, cpuPercent: cpu))
                if results.count >= limit { break }
            }
            return results
        } catch {
            return []
        }
    }

    // MARK: - RAM, Swap & Memory Pressure

    private func readMemoryMetric() -> MemoryMetric {
        let totalBytes = ProcessInfo.processInfo.physicalMemory
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)

        var vmStat = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &vmStat) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }

        var usedBytes: UInt64 = 0
        if kr == KERN_SUCCESS {
            let active = UInt64(vmStat.active_count)
            let wired = UInt64(vmStat.wire_count)
            let compressed = UInt64(vmStat.compressor_page_count)
            let internalPages = UInt64(vmStat.internal_page_count)
            let purgeable = UInt64(vmStat.purgeable_count)
            let appPages = internalPages > purgeable ? (internalPages - purgeable) : active
            let usedPages = appPages + wired + compressed
            usedBytes = min(usedPages * UInt64(pageSize), totalBytes)
        }

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.stride
        sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0)

        var pressureRaw: Int32 = 1
        var pressureSize = MemoryLayout<Int32>.stride
        sysctlbyname("kern.memorystatus_vm_pressure_level", &pressureRaw, &pressureSize, nil, 0)
        let pressure = MemoryPressureLevel(rawValue: Int(pressureRaw)) ?? .normal

        return MemoryMetric(
            usedBytes: usedBytes,
            totalBytes: totalBytes,
            swapUsedBytes: swap.xsu_used,
            swapTotalBytes: swap.xsu_total,
            pressure: pressure
        )
    }

    // MARK: - Battery & Power (IOKit AppleSmartBattery)

    private func readBatteryMetric() -> BatteryMetric? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var propsRef: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let props = propsRef?.takeRetainedValue() as? [String: Any] else {
            return nil
        }

        let currentCap = props["CurrentCapacity"] as? Int ?? 0
        let maxCap = props["MaxCapacity"] as? Int ?? 100
        let pct = maxCap > 0 ? min(max(Int(round(Double(currentCap) / Double(maxCap) * 100.0)), 0), 100) : currentCap

        let isCharging = props["IsCharging"] as? Bool ?? false
        let isPluggedIn = props["ExternalConnected"] as? Bool ?? false

        let rawTime = props["TimeRemaining"] as? Int
        let timeRemaining: Int? = (rawTime != nil && rawTime! > 0 && rawTime! < 65535) ? rawTime : nil

        let cycleCount = props["CycleCount"] as? Int

        let batteryData = props["BatteryData"] as? [String: Any]
        let rawMaxCap = (props["AppleRawMaxCapacity"] as? Int) ?? (batteryData?["AppleRawMaxCapacity"] as? Int)
        let designCap = (props["DesignCapacity"] as? Int) ?? (batteryData?["DesignCapacity"] as? Int)

        var healthPercent: Double? = nil
        if let rawMax = rawMaxCap, let design = designCap, design > 0 {
            healthPercent = min(Double(rawMax) / Double(design) * 100.0, 100.0)
        }

        var watts: Double? = nil
        if let voltageMv = props["Voltage"] as? Int,
           let rawAmpNum = props["InstantAmperage"] as? NSNumber {
            let signedAmpMa = rawAmpNum.int64Value
            watts = (Double(voltageMv) * Double(signedAmpMa)) / 1_000_000.0
        }

        return BatteryMetric(
            percentage: pct,
            isCharging: isCharging,
            isPluggedIn: isPluggedIn,
            timeRemainingMinutes: timeRemaining,
            watts: watts,
            cycleCount: cycleCount,
            healthPercent: healthPercent
        )
    }

    // MARK: - Fan Speed (AppleSMC, auto-empty on fanless Macs)

    private struct SMCKeyData {
        struct Vers {
            var major: UInt8 = 0
            var minor: UInt8 = 0
            var build: UInt8 = 0
            var reserved: UInt8 = 0
            var release: UInt16 = 0
        }
        struct PLimitData {
            var version: UInt16 = 0
            var length: UInt16 = 0
            var cpuPLimit: UInt32 = 0
            var gpuPLimit: UInt32 = 0
            var memPLimit: UInt32 = 0
        }
        struct KeyInfo {
            var dataSize: UInt32 = 0
            var dataType: UInt32 = 0
            var dataAttributes: UInt8 = 0
        }
        var key: UInt32 = 0
        var vers = Vers()
        var pLimitData = PLimitData()
        var keyInfo = KeyInfo()
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: (
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
        ) = (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)
    }

    private func openSMC() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var conn: io_connect_t = 0
        if IOServiceOpen(service, mach_task_self_, 0, &conn) == KERN_SUCCESS {
            smcConnection = conn
        }
    }

    private func fourCharCode(_ str: String) -> UInt32 {
        var result: UInt32 = 0
        for byte in str.utf8.prefix(4) {
            result = (result << 8) | UInt32(byte)
        }
        return result
    }

    private func readSMCKey(_ key: String) -> (dataType: UInt32, size: UInt32, bytes: [UInt8])? {
        guard smcConnection != 0 else { return nil }

        var input = SMCKeyData()
        var output = SMCKeyData()
        input.key = fourCharCode(key)
        input.data8 = 9 // kSMCGetKeyInfo

        var outputSize = MemoryLayout<SMCKeyData>.stride
        let kr1 = IOConnectCallStructMethod(smcConnection, 2, &input, MemoryLayout<SMCKeyData>.stride, &output, &outputSize)
        guard kr1 == KERN_SUCCESS, output.keyInfo.dataSize > 0 else { return nil }

        input.keyInfo.dataSize = output.keyInfo.dataSize
        input.data8 = 5 // kSMCReadKey
        let dataType = output.keyInfo.dataType
        let size = output.keyInfo.dataSize

        output = SMCKeyData()
        outputSize = MemoryLayout<SMCKeyData>.stride
        let kr2 = IOConnectCallStructMethod(smcConnection, 2, &input, MemoryLayout<SMCKeyData>.stride, &output, &outputSize)
        guard kr2 == KERN_SUCCESS else { return nil }

        let bytes = withUnsafeBytes(of: output.bytes) { Array($0.prefix(Int(size))) }
        return (dataType, size, bytes)
    }

    private func readFans() -> [FanMetric] {
        guard let fnum = readSMCKey("FNum"), let countByte = fnum.bytes.first, countByte > 0 else {
            return []
        }

        var fans: [FanMetric] = []
        for idx in 0..<Int(countByte) {
            guard let val = readSMCKey("F\(idx)Ac") else { continue }
            let rpm: Int
            if val.dataType == fourCharCode("flt "), val.bytes.count >= 4 {
                let floatVal = val.bytes.withUnsafeBytes { $0.load(as: Float32.self) }
                rpm = max(0, Int(floatVal.rounded()))
            } else if val.dataType == fourCharCode("fpe2"), val.bytes.count >= 2 {
                let raw = (UInt16(val.bytes[0]) << 8) | UInt16(val.bytes[1])
                rpm = Int(raw >> 2)
            } else {
                continue
            }
            fans.append(FanMetric(id: idx, rpm: rpm))
        }
        return fans
    }

    // MARK: - Network Speed, Local IP & Wi-Fi Info

    private func readNetworkMetric() -> NetworkMetric {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        var totalIn: UInt64 = 0
        var totalOut: UInt64 = 0
        var localIP: String? = nil

        if getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr {
            defer { freeifaddrs(firstAddr) }
            var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
            while let addr = cursor {
                let flags = Int32(addr.pointee.ifa_flags)
                let isUp = (flags & IFF_UP) != 0
                let isLoopback = (flags & IFF_LOOPBACK) != 0

                if isUp && !isLoopback,
                   let sa = addr.pointee.ifa_addr,
                   let namePtr = addr.pointee.ifa_name {
                    let name = String(cString: namePtr)
                    let family = sa.pointee.sa_family

                    if family == UInt8(AF_LINK), name.hasPrefix("en"), let dataPtr = addr.pointee.ifa_data {
                        let ifData = dataPtr.assumingMemoryBound(to: if_data.self).pointee
                        totalIn &+= UInt64(ifData.ifi_ibytes)
                        totalOut &+= UInt64(ifData.ifi_obytes)
                    } else if family == UInt8(AF_INET), name.hasPrefix("en") {
                        var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                        if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                            let ip = String(cString: hostname)
                            if localIP == nil || name == "en0" {
                                localIP = ip
                            }
                        }
                    }
                }
                cursor = addr.pointee.ifa_next
            }
        }

        let wifiInterface = CWWiFiClient.shared().interface()
        let ssid = wifiInterface?.ssid()
        let rssiRaw = wifiInterface?.rssiValue()
        let rssi: Int? = (rssiRaw != nil && rssiRaw! < 0) ? rssiRaw : nil

        let now = Date()
        var downBps: Double = 0
        var upBps: Double = 0

        if let lastTime = prevNetTime {
            let dt = now.timeIntervalSince(lastTime)
            if dt > 0.1 {
                let dIn = totalIn >= prevNetIn ? Double(totalIn - prevNetIn) : 0
                let dOut = totalOut >= prevNetOut ? Double(totalOut - prevNetOut) : 0
                downBps = dIn / dt
                upBps = dOut / dt
            }
        }

        prevNetIn = totalIn
        prevNetOut = totalOut
        prevNetTime = now

        return NetworkMetric(
            downloadBytesPerSec: downBps,
            uploadBytesPerSec: upBps,
            localIP: localIP,
            wifiSSID: ssid,
            wifiRSSI: rssi
        )
    }

    // MARK: - Disk Space

    private func readDiskMetric() -> DiskMetric {
        let rootURL = URL(fileURLWithPath: "/")
        if let values = try? rootURL.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeTotalCapacityKey
        ]) {
            let free = UInt64(max(0, values.volumeAvailableCapacityForImportantUsage ?? 0))
            let total = UInt64(max(0, values.volumeTotalCapacity ?? 0))
            return DiskMetric(freeBytes: free, totalBytes: total)
        }
        return DiskMetric(freeBytes: 0, totalBytes: 0)
    }

    // MARK: - Uptime & Sysctl Helpers

    private func readUptimeSeconds() -> TimeInterval {
        var bootTime = timeval()
        var size = MemoryLayout<timeval>.stride
        guard sysctlbyname("kern.boottime", &bootTime, &size, nil, 0) == 0 else {
            return ProcessInfo.processInfo.systemUptime
        }
        let bootDate = Date(timeIntervalSince1970: TimeInterval(bootTime.tv_sec))
        return max(0, Date().timeIntervalSince(bootDate))
    }

    private static func readSysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.stride
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    private static func readChipName() -> String {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        guard size > 0 else { return "Apple Silicon" }
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }
}
