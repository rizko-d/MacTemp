import Foundation
import SwiftUI

enum CleanItemID: String, CaseIterable, Hashable {
    // Standard (no password)
    case userCaches
    case userLogs
    case trash
    case devCaches
    case downloadsInstallers

    // Admin (macOS password prompt)
    case systemCaches
    case systemLogs
    case systemTemp
    case flushDNS
}

struct CleanItem: Identifiable, Hashable {
    let id: CleanItemID
    let name: String
    let subtitle: String
    let icon: String
    let requiresAdmin: Bool
    let isActionOnly: Bool
    var isSelected: Bool
    var sizeBytes: UInt64
    var itemCount: Int
}

@MainActor
final class DiskCleaner: ObservableObject {
    @Published var items: [CleanItem] = []
    @Published private(set) var isScanning = false
    @Published private(set) var isCleaning = false
    @Published private(set) var lastResultMessage: String?
    @Published private(set) var hasScanned = false

    private let bgQueue = DispatchQueue(label: "com.rizko.MacTemp.cleaner", qos: .utility)

    init() {
        items = DiskCleaner.defaultItems()
    }

    var standardItems: [CleanItem] {
        items.filter { !$0.requiresAdmin }
    }

    var adminItems: [CleanItem] {
        items.filter { $0.requiresAdmin }
    }

    var totalCleanableBytes: UInt64 {
        items.reduce(0) { $0 + $1.sizeBytes }
    }

    var selectedBytes: UInt64 {
        items.filter(\.isSelected).reduce(0) { $0 + $1.sizeBytes }
    }

    var hasAnySelection: Bool {
        items.contains(where: { $0.isSelected && ($0.sizeBytes > 0 || $0.isActionOnly) })
    }

    var selectionRequiresAdmin: Bool {
        items.contains(where: { $0.isSelected && $0.requiresAdmin && ($0.sizeBytes > 0 || $0.isActionOnly) })
    }

    func toggleSelection(_ id: CleanItemID) {
        if let idx = items.firstIndex(where: { $0.id == id }) {
            items[idx].isSelected.toggle()
        }
    }

    func scan() {
        guard !isScanning, !isCleaning else { return }
        isScanning = true
        lastResultMessage = nil

        let currentSelections = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.isSelected) })

        bgQueue.async { [weak self] in
            var scanned = DiskCleaner.defaultItems()
            for i in scanned.indices {
                let id = scanned[i].id
                if let prev = currentSelections[id] {
                    scanned[i].isSelected = prev
                }
                let result = DiskCleaner.measure(id: id)
                scanned[i].sizeBytes = result.bytes
                scanned[i].itemCount = result.count
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.items = scanned
                self.isScanning = false
                self.hasScanned = true
            }
        }
    }

    func cleanSelected(onComplete: @escaping () -> Void) {
        guard !isCleaning, !isScanning, hasAnySelection else { return }
        isCleaning = true
        lastResultMessage = nil

        let selectedStandard = items.filter { $0.isSelected && !$0.requiresAdmin && $0.sizeBytes > 0 }.map(\.id)
        let selectedAdmin = items.filter { $0.isSelected && $0.requiresAdmin && ($0.sizeBytes > 0 || $0.isActionOnly) }.map(\.id)

        bgQueue.async { [weak self] in
            var freedBytes: UInt64 = 0
            for id in selectedStandard {
                freedBytes += DiskCleaner.cleanStandard(id: id)
            }

            var adminNote: String? = nil
            if !selectedAdmin.isEmpty {
                let adminRes = DiskCleaner.cleanAdmin(ids: selectedAdmin)
                freedBytes += adminRes.estimatedFreed
                adminNote = adminRes.note
            }

            // Re-scan after cleaning
            var rescanned = DiskCleaner.defaultItems()
            let selectedSet = Set(selectedStandard + selectedAdmin)
            for i in rescanned.indices {
                rescanned[i].isSelected = selectedSet.contains(rescanned[i].id)
                let m = DiskCleaner.measure(id: rescanned[i].id)
                rescanned[i].sizeBytes = m.bytes
                rescanned[i].itemCount = m.count
            }

            let summary: String
            if let note = adminNote {
                summary = freedBytes > 0
                    ? "Freed \(DiskCleaner.formatSize(freedBytes)) · \(note)"
                    : note
            } else if freedBytes > 0 {
                summary = "Cleaned! Freed \(DiskCleaner.formatSize(freedBytes))"
            } else if selectedAdmin.contains(.flushDNS) {
                summary = "DNS cache flushed"
            } else {
                summary = "Nothing needed cleaning"
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.items = rescanned
                self.isCleaning = false
                self.hasScanned = true
                self.lastResultMessage = summary
                onComplete()
            }
        }
    }

    // MARK: - Formatting

    nonisolated static func formatSize(_ bytes: UInt64) -> String {
        if bytes >= 1_073_741_824 {
            return String(format: "%.2f GB", Double(bytes) / 1_073_741_824.0)
        } else if bytes >= 1_048_576 {
            return String(format: "%.1f MB", Double(bytes) / 1_048_576.0)
        } else if bytes >= 1024 {
            return String(format: "%.0f KB", Double(bytes) / 1024.0)
        } else {
            return "0 B"
        }
    }

    // MARK: - Default Items

    nonisolated private static func defaultItems() -> [CleanItem] {
        [
            CleanItem(
                id: .userCaches,
                name: "User App Caches",
                subtitle: "~/Library/Caches",
                icon: "folder.badge.minus",
                requiresAdmin: false,
                isActionOnly: false,
                isSelected: true,
                sizeBytes: 0,
                itemCount: 0
            ),
            CleanItem(
                id: .userLogs,
                name: "App Logs",
                subtitle: "~/Library/Logs",
                icon: "doc.plaintext",
                requiresAdmin: false,
                isActionOnly: false,
                isSelected: true,
                sizeBytes: 0,
                itemCount: 0
            ),
            CleanItem(
                id: .trash,
                name: "Trash",
                subtitle: "~/.Trash",
                icon: "trash",
                requiresAdmin: false,
                isActionOnly: false,
                isSelected: true,
                sizeBytes: 0,
                itemCount: 0
            ),
            CleanItem(
                id: .devCaches,
                name: "Developer Caches",
                subtitle: "Homebrew, npm, pip, Xcode, SwiftPM",
                icon: "hammer",
                requiresAdmin: false,
                isActionOnly: false,
                isSelected: true,
                sizeBytes: 0,
                itemCount: 0
            ),
            CleanItem(
                id: .downloadsInstallers,
                name: "Old Installers (.dmg / .pkg)",
                subtitle: "Installer files in ~/Downloads",
                icon: "shippingbox",
                requiresAdmin: false,
                isActionOnly: false,
                isSelected: false,
                sizeBytes: 0,
                itemCount: 0
            ),
            // Admin / sudo items
            CleanItem(
                id: .systemCaches,
                name: "System Caches",
                subtitle: "/Library/Caches",
                icon: "lock.shield",
                requiresAdmin: true,
                isActionOnly: false,
                isSelected: false,
                sizeBytes: 0,
                itemCount: 0
            ),
            CleanItem(
                id: .systemLogs,
                name: "System & Crash Logs",
                subtitle: "/Library/Logs & DiagnosticReports",
                icon: "exclamationmark.triangle",
                requiresAdmin: true,
                isActionOnly: false,
                isSelected: false,
                sizeBytes: 0,
                itemCount: 0
            ),
            CleanItem(
                id: .systemTemp,
                name: "System Temp Files",
                subtitle: "/private/var/tmp",
                icon: "clock.arrow.circlepath",
                requiresAdmin: true,
                isActionOnly: false,
                isSelected: false,
                sizeBytes: 0,
                itemCount: 0
            ),
            CleanItem(
                id: .flushDNS,
                name: "Flush DNS Cache",
                subtitle: "Refresh macOS DNS resolver",
                icon: "network",
                requiresAdmin: true,
                isActionOnly: true,
                isSelected: false,
                sizeBytes: 0,
                itemCount: 0
            )
        ]
    }

    // MARK: - Whitelisted Paths

    nonisolated private static let protectedUserCacheNames: Set<String> = [
        "CloudKit",
        "com.apple.bird",
        "com.apple.HomeKit",
        "com.apple.nsurlsessiond",
        "com.apple.accountsd",
        "com.rizko.MacTemp",
        "Homebrew" // counted separately in devCaches
    ]

    nonisolated private static func homeURL(_ relative: String) -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(relative)
    }

    nonisolated private static func devCacheDirectories() -> [URL] {
        [
            homeURL("Library/Caches/Homebrew"),
            homeURL("Library/Developer/Xcode/DerivedData"),
            homeURL("Library/Caches/org.swift.swiftpm"),
            homeURL("Library/Caches/CocoaPods"),
            homeURL("Library/Caches/pip"),
            homeURL("Library/Caches/Yarn"),
            homeURL("Library/pnpm/store"),
            homeURL(".npm/_cacache")
        ]
    }

    // MARK: - Measure

    nonisolated private static func measure(id: CleanItemID) -> (bytes: UInt64, count: Int) {
        let fm = FileManager.default
        switch id {
        case .userCaches:
            return directoryContentsSize(homeURL("Library/Caches"), excludingTopLevel: protectedUserCacheNames)
        case .userLogs:
            return directoryContentsSize(homeURL("Library/Logs"))
        case .trash:
            return directoryContentsSize(homeURL(".Trash"))
        case .devCaches:
            var totalBytes: UInt64 = 0
            var totalCount = 0
            for dir in devCacheDirectories() where fm.fileExists(atPath: dir.path) {
                let res = directoryContentsSize(dir)
                totalBytes += res.bytes
                totalCount += res.count
            }
            return (totalBytes, totalCount)
        case .downloadsInstallers:
            let downloads = homeURL("Downloads")
            guard let children = try? fm.contentsOfDirectory(at: downloads, includingPropertiesForKeys: [.fileSizeKey, .totalFileAllocatedSizeKey], options: [.skipsHiddenFiles]) else {
                return (0, 0)
            }
            var total: UInt64 = 0
            var count = 0
            for url in children {
                let ext = url.pathExtension.lowercased()
                if ext == "dmg" || ext == "pkg" {
                    let vals = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
                    let sz = UInt64(vals?.totalFileAllocatedSize ?? vals?.fileSize ?? 0)
                    total += sz
                    count += 1
                }
            }
            return (total, count)
        case .systemCaches:
            return directoryContentsSize(URL(fileURLWithPath: "/Library/Caches"))
        case .systemLogs:
            let a = directoryContentsSize(URL(fileURLWithPath: "/Library/Logs"))
            let b = directoryContentsSize(URL(fileURLWithPath: "/private/var/log/DiagnosticMessages"))
            return (a.bytes + b.bytes, a.count + b.count)
        case .systemTemp:
            return directoryContentsSize(URL(fileURLWithPath: "/private/var/tmp"))
        case .flushDNS:
            return (0, 0)
        }
    }

    nonisolated private static func directoryContentsSize(_ url: URL, excludingTopLevel: Set<String> = []) -> (bytes: UInt64, count: Int) {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey], options: []) else {
            return (0, 0)
        }

        var totalBytes: UInt64 = 0
        var totalCount = 0

        for child in children {
            if excludingTopLevel.contains(child.lastPathComponent) { continue }
            let vals = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey])
            if vals?.isSymbolicLink == true { continue }

            if vals?.isDirectory == true {
                totalBytes += subtreeSize(child)
                totalCount += 1
            } else {
                totalBytes += UInt64(vals?.totalFileAllocatedSize ?? vals?.fileSize ?? 0)
                totalCount += 1
            }
        }
        return (totalBytes, totalCount)
    }

    nonisolated private static func subtreeSize(_ root: URL) -> UInt64 {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: []) else {
            return 0
        }
        var total: UInt64 = 0
        for case let fileURL as URL in enumerator {
            guard let vals = try? fileURL.resourceValues(forKeys: keys),
                  vals.isSymbolicLink != true,
                  vals.isRegularFile == true else {
                continue
            }
            total += UInt64(vals.totalFileAllocatedSize ?? vals.fileSize ?? 0)
        }
        return total
    }

    // MARK: - Clean Standard (No Password)

    nonisolated private static func cleanStandard(id: CleanItemID) -> UInt64 {
        let fm = FileManager.default
        switch id {
        case .userCaches:
            return removeChildren(of: homeURL("Library/Caches"), excludingTopLevel: protectedUserCacheNames)
        case .userLogs:
            return removeChildren(of: homeURL("Library/Logs"))
        case .trash:
            return removeChildren(of: homeURL(".Trash"))
        case .devCaches:
            var freed: UInt64 = 0
            for dir in devCacheDirectories() where fm.fileExists(atPath: dir.path) {
                freed += removeChildren(of: dir)
            }
            return freed
        case .downloadsInstallers:
            let downloads = homeURL("Downloads")
            guard let children = try? fm.contentsOfDirectory(at: downloads, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileSizeKey], options: [.skipsHiddenFiles]) else {
                return 0
            }
            var freed: UInt64 = 0
            for url in children {
                let ext = url.pathExtension.lowercased()
                if ext == "dmg" || ext == "pkg" {
                    let vals = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
                    let sz = UInt64(vals?.totalFileAllocatedSize ?? vals?.fileSize ?? 0)
                    if (try? fm.removeItem(at: url)) != nil {
                        freed += sz
                    }
                }
            }
            return freed
        default:
            return 0
        }
    }

    nonisolated private static func removeChildren(of dir: URL, excludingTopLevel: Set<String> = []) -> UInt64 {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey], options: []) else {
            return 0
        }
        var freed: UInt64 = 0
        for child in children {
            if excludingTopLevel.contains(child.lastPathComponent) { continue }
            let vals = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey])
            let sz: UInt64 = (vals?.isDirectory == true && vals?.isSymbolicLink != true)
                ? subtreeSize(child)
                : UInt64(vals?.totalFileAllocatedSize ?? vals?.fileSize ?? 0)
            if (try? fm.removeItem(at: child)) != nil {
                freed += sz
            }
        }
        return freed
    }

    // MARK: - Clean Admin (Strict Whitelist via macOS Native Administrator Prompt)

    nonisolated private static func cleanAdmin(ids: [CleanItemID]) -> (estimatedFreed: UInt64, note: String?) {
        var beforeBytes: UInt64 = 0
        var commands: [String] = []

        for id in ids {
            beforeBytes += measure(id: id).bytes
            switch id {
            case .systemCaches:
                commands.append("find /Library/Caches -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true")
            case .systemLogs:
                commands.append("find /Library/Logs -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true")
                commands.append("find /private/var/log/DiagnosticMessages -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true")
            case .systemTemp:
                commands.append("find /private/var/tmp -mindepth 1 -maxdepth 1 -mtime +1 -exec rm -rf {} + 2>/dev/null || true")
            case .flushDNS:
                commands.append("dscacheutil -flushcache && killall -HUP mDNSResponder 2>/dev/null || true")
            default:
                break
            }
        }

        guard !commands.isEmpty else { return (0, nil) }

        let combinedShell = commands.joined(separator: "; ")
        let escapedForAppleScript = combinedShell
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = [
            "-e",
            "do shell script \"\(escapedForAppleScript)\" with administrator privileges"
        ]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice

        do {
            try proc.run()
            proc.waitUntilExit()
            if proc.terminationStatus != 0 {
                return (0, "Admin clean cancelled")
            }
        } catch {
            return (0, "Admin clean failed")
        }

        var afterBytes: UInt64 = 0
        for id in ids {
            afterBytes += measure(id: id).bytes
        }
        let freed = beforeBytes > afterBytes ? (beforeBytes - afterBytes) : 0
        return (freed, nil)
    }
}
