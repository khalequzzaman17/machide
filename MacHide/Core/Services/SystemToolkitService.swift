import Foundation
import AppKit
import Darwin
import UserNotifications

/// Provides Mac health metrics, browser/IDE extension discovery, and macOS maintenance actions.
public final class SystemToolkitService: @unchecked Sendable {
    private let processRunner: ProcessRunning
    private let sizeCalculator: AppUninstallerService

    public init(
        processRunner: ProcessRunning = SystemProcessRunner(),
        sizeCalculator: AppUninstallerService = AppUninstallerService()
    ) {
        self.processRunner = processRunner
        self.sizeCalculator = sizeCalculator
    }

    // MARK: - System Health Snapshot

    public func captureHealthSnapshot() -> SystemHealthSnapshot {
        let rootURL = URL(fileURLWithPath: "/")
        let values = try? rootURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        let freeBytes = values?.volumeAvailableCapacityForImportantUsage ?? 0
        let totalBytes = Int64(values?.volumeTotalCapacity ?? 0)

        let totalMem = ProcessInfo.processInfo.physicalMemory
        let mem = readMemoryBreakdown(totalMem: totalMem)
        var loadAvg: [Double] = [0]
        _ = getloadavg(&loadAvg, 1)
        let uptime = ProcessInfo.processInfo.systemUptime

        let runningApps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            .compactMap { app -> RunningAppProcess? in
                guard let name = app.localizedName, !name.isEmpty else { return nil }
                return RunningAppProcess(pid: app.processIdentifier, name: name, bundleIdentifier: app.bundleIdentifier)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        return SystemHealthSnapshot(
            diskFreeBytes: freeBytes,
            diskTotalBytes: totalBytes,
            memoryUsedBytes: mem.used,
            memoryTotalBytes: totalMem,
            memoryActiveBytes: mem.active,
            memoryWiredBytes: mem.wired,
            memoryCompressedBytes: mem.compressed,
            memoryFreeBytes: mem.free,
            cpuLoad1Min: loadAvg[0],
            uptimeSeconds: uptime,
            runningApps: runningApps
        )
    }

    @discardableResult
    public func quitRunningApp(pid: Int32) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        if app.terminate() { return true }
        return app.forceTerminate()
    }

    private func readMemoryBreakdown(totalMem: UInt64) -> (used: UInt64, active: UInt64, wired: UInt64, compressed: UInt64, free: UInt64) {
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &vmStats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, 0, 0, 0, totalMem) }
        let pageSize = UInt64(vm_kernel_page_size)
        let active = UInt64(vmStats.active_count) * pageSize
        let wired = UInt64(vmStats.wire_count) * pageSize
        let compressed = UInt64(vmStats.compressor_page_count) * pageSize
        let used = active + wired + compressed
        let free = totalMem > used ? totalMem - used : 0
        return (used, active, wired, compressed, free)
    }

    // MARK: - Browser & Editor Extensions

    public func scanExtensions(homeDirectory: URL? = nil) -> [BrowserExtensionItem] {
        let fm = FileManager.default
        let home = homeDirectory ?? fm.homeDirectoryForCurrentUser
        let appSupport = home.appendingPathComponent("Library/Application Support", isDirectory: true)

        var results: [BrowserExtensionItem] = []

        // Chromium-based browsers
        let chromiumHosts: [(ExtensionHost, URL)] = [
            (.chrome, appSupport.appendingPathComponent("Google/Chrome/Default/Extensions")),
            (.arc, appSupport.appendingPathComponent("Arc/User Data/Default/Extensions")),
            (.brave, appSupport.appendingPathComponent("BraveSoftware/Brave-Browser/Default/Extensions")),
            (.edge, appSupport.appendingPathComponent("Microsoft Edge/Default/Extensions"))
        ]

        for (host, extRoot) in chromiumHosts {
            guard let extIDs = try? fm.contentsOfDirectory(at: extRoot, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                continue
            }
            for extDir in extIDs {
                guard let versions = try? fm.contentsOfDirectory(at: extDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]),
                      let latestVersionDir = versions.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).first else {
                    continue
                }
                let manifestURL = latestVersionDir.appendingPathComponent("manifest.json")
                guard let data = try? Data(contentsOf: manifestURL),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    continue
                }
                let rawName = (json["name"] as? String) ?? extDir.lastPathComponent
                let displayName = rawName.hasPrefix("__MSG_") ? extDir.lastPathComponent : rawName
                let version = (json["version"] as? String) ?? latestVersionDir.lastPathComponent
                let size = sizeCalculator.directorySize(at: extDir)

                results.append(BrowserExtensionItem(
                    host: host,
                    name: displayName,
                    version: version,
                    url: extDir,
                    size: size
                ))
            }
        }

        // VS Code & Cursor extensions
        let editorHosts: [(ExtensionHost, URL)] = [
            (.vscode, home.appendingPathComponent(".vscode/extensions")),
            (.cursor, home.appendingPathComponent(".cursor/extensions"))
        ]

        for (host, extRoot) in editorHosts {
            guard let extDirs = try? fm.contentsOfDirectory(at: extRoot, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                continue
            }
            for extDir in extDirs {
                let pkgURL = extDir.appendingPathComponent("package.json")
                guard let data = try? Data(contentsOf: pkgURL),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    continue
                }
                let name = (json["displayName"] as? String) ?? (json["name"] as? String) ?? extDir.lastPathComponent
                let version = (json["version"] as? String) ?? "—"
                let size = sizeCalculator.directorySize(at: extDir)

                results.append(BrowserExtensionItem(
                    host: host,
                    name: name,
                    version: version,
                    url: extDir,
                    size: size
                ))
            }
        }

        return results.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func removeExtension(_ item: BrowserExtensionItem) -> AppUninstallResult {
        do {
            try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
            return AppUninstallResult(
                appName: item.name,
                trashedPaths: [item.url.path],
                failures: [],
                bytesFreed: item.size,
                terminatedRunningApp: false
            )
        } catch {
            return AppUninstallResult(
                appName: item.name,
                trashedPaths: [],
                failures: [(path: item.url.path, reason: error.localizedDescription)],
                bytesFreed: 0,
                terminatedRunningApp: false
            )
        }
    }

    // MARK: - macOS Maintenance Tasks

    public func runMaintenanceTask(_ task: MaintenanceTaskKind) -> (succeeded: Bool, message: String) {
        switch task {
        case .flushDNS:
            return runAdminShell("/usr/bin/dscacheutil -flushcache && /usr/bin/killall -HUP mDNSResponder")
        case .rebuildLaunchServices:
            let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
            do {
                let output = try processRunner.run(
                    executablePath: lsregister,
                    arguments: ["-kill", "-r", "-domain", "local", "-domain", "system", "-domain", "user"]
                )
                return output.succeeded
                    ? (true, "LaunchServices database rebuilt.")
                    : (false, output.stderr.isEmpty ? "lsregister failed (exit \(output.exitCode))." : output.stderr)
            } catch {
                return (false, error.localizedDescription)
            }
        case .resetIconCache:
            return runAdminShell("/bin/rm -rf /Library/Caches/com.apple.iconservices.store && /usr/bin/killall Dock Finder")
        case .reindexSpotlight:
            return runAdminShell("/usr/bin/mdutil -E /")
        }
    }

    private func runAdminShell(_ command: String) -> (succeeded: Bool, message: String) {
        let escaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with administrator privileges"
        do {
            let output = try processRunner.run(executablePath: "/usr/bin/osascript", arguments: ["-e", script])
            if output.succeeded {
                return (true, "Maintenance task completed.")
            }
            return (false, output.stderr.isEmpty ? "Administrator authorization failed or was cancelled." : output.stderr)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    // MARK: - Homebrew Formulae & Casks

    public func resolveBrewExecutable() -> String? {
        for path in ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"] {
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }

    public func scanHomebrewPackages() -> [HomebrewPackageItem] {
        guard let brew = resolveBrewExecutable() else { return [] }

        var outdatedFormulae: [String: String] = [:]
        var outdatedCasks: [String: String] = [:]
        if let outdatedOut = try? processRunner.run(executablePath: brew, arguments: ["outdated", "--json=v2"]),
           outdatedOut.succeeded,
           let data = outdatedOut.stdout.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let formulae = json["formulae"] as? [[String: Any]] {
                for item in formulae {
                    if let name = item["name"] as? String,
                       let latest = item["current_version"] as? String {
                        outdatedFormulae[name] = latest
                    }
                }
            }
            if let casks = json["casks"] as? [[String: Any]] {
                for item in casks {
                    if let name = item["name"] as? String,
                       let latest = item["current_version"] as? String {
                        outdatedCasks[name] = latest
                    }
                }
            }
        }

        var packages: [HomebrewPackageItem] = []

        if let formulaOut = try? processRunner.run(executablePath: brew, arguments: ["list", "--formula", "--versions"]),
           formulaOut.succeeded {
            for line in formulaOut.stdout.components(separatedBy: .newlines) {
                let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
                guard let nameSub = parts.first else { continue }
                let name = String(nameSub)
                let version = parts.dropFirst().last.map(String.init) ?? "—"
                let latest = outdatedFormulae[name]
                packages.append(HomebrewPackageItem(
                    name: name,
                    installedVersion: version,
                    latestVersion: latest,
                    isCask: false,
                    isOutdated: latest != nil
                ))
            }
        }

        if let caskOut = try? processRunner.run(executablePath: brew, arguments: ["list", "--cask", "--versions"]),
           caskOut.succeeded {
            for line in caskOut.stdout.components(separatedBy: .newlines) {
                let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
                guard let nameSub = parts.first else { continue }
                let name = String(nameSub)
                let version = parts.dropFirst().last.map(String.init) ?? "—"
                let latest = outdatedCasks[name]
                packages.append(HomebrewPackageItem(
                    name: name,
                    installedVersion: version,
                    latestVersion: latest,
                    isCask: true,
                    isOutdated: latest != nil
                ))
            }
        }

        return packages.sorted {
            if $0.isOutdated != $1.isOutdated { return $0.isOutdated && !$1.isOutdated }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    public func upgradeHomebrewPackage(_ package: HomebrewPackageItem) -> (succeeded: Bool, message: String) {
        guard let brew = resolveBrewExecutable() else {
            return (false, "Homebrew is not installed.")
        }
        let args = package.isCask ? ["upgrade", "--cask", package.name] : ["upgrade", package.name]
        do {
            let output = try processRunner.run(executablePath: brew, arguments: args)
            return output.succeeded
                ? (true, "Upgraded '\(package.name)'.")
                : (false, output.stderr.isEmpty ? "Upgrade failed (exit \(output.exitCode))." : output.stderr)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    public func upgradeAllOutdatedHomebrew() -> (succeeded: Bool, message: String) {
        guard let brew = resolveBrewExecutable() else {
            return (false, "Homebrew is not installed.")
        }
        do {
            let output = try processRunner.run(executablePath: brew, arguments: ["upgrade"])
            return output.succeeded
                ? (true, "Upgraded all outdated Homebrew packages.")
                : (false, output.stderr.isEmpty ? "Upgrade all failed (exit \(output.exitCode))." : output.stderr)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    public func uninstallHomebrewPackage(_ package: HomebrewPackageItem) -> (succeeded: Bool, message: String) {
        guard let brew = resolveBrewExecutable() else {
            return (false, "Homebrew is not installed.")
        }
        let args = package.isCask ? ["uninstall", "--cask", package.name] : ["uninstall", package.name]
        do {
            let output = try processRunner.run(executablePath: brew, arguments: args)
            return output.succeeded
                ? (true, "Uninstalled '\(package.name)'.")
                : (false, output.stderr.isEmpty ? "Uninstall failed (exit \(output.exitCode))." : output.stderr)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    public func runHomebrewCleanup() -> (succeeded: Bool, message: String) {
        guard let brew = resolveBrewExecutable() else {
            return (false, "Homebrew is not installed.")
        }
        do {
            let output = try processRunner.run(executablePath: brew, arguments: ["cleanup", "--prune=all"])
            return output.succeeded
                ? (true, "Homebrew cache cleanup completed.")
                : (false, output.stderr.isEmpty ? "Cleanup failed (exit \(output.exitCode))." : output.stderr)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    // MARK: - Battery Health

    public func readBatteryHealth() -> BatteryHealthInfo? {
        guard let output = try? processRunner.run(
            executablePath: "/usr/sbin/ioreg",
            arguments: ["-r", "-n", "AppleSmartBattery", "-d", "1"]
        ), output.succeeded, !output.stdout.isEmpty else {
            return nil
        }

        return parseBatteryIOReg(output.stdout)
    }

    public func parseBatteryIOReg(_ text: String) -> BatteryHealthInfo? {
        if text.contains("\"BatteryInstalled\" = No") || text.contains("\"BatteryInstalled\" = false") {
            return nil
        }

        func extractInt(_ key: String) -> Int? {
            let pattern = "\"\(key)\"\\s*=\\s*(\\d+)"
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(at: 1), in: text) else {
                return nil
            }
            return Int(text[range])
        }

        guard let cycles = extractInt("CycleCount") else { return nil }
        let rawMax = extractInt("AppleRawMaxCapacity") ?? extractInt("MaxCapacity") ?? 0
        guard rawMax > 0 else { return nil }
        let design = extractInt("DesignCapacity") ?? 100
        let maxPct: Int
        if design > 100 && rawMax > 100 {
            maxPct = min(100, max(1, Int((Double(rawMax) / Double(design)) * 100.0)))
        } else {
            maxPct = min(100, max(1, extractInt("MaxCapacity") ?? 100))
        }

        let currentCap = extractInt("CurrentCapacity") ?? 100
        let isCharging = text.contains("\"IsCharging\" = Yes") || text.contains("\"IsCharging\" = true")
        let condition = maxPct >= 80 ? "Normal" : "Service Recommended"

        return BatteryHealthInfo(
            cycleCount: cycles,
            maxCapacityPercent: maxPct,
            currentChargePercent: min(100, max(0, currentCap)),
            isCharging: isCharging,
            condition: condition
        )
    }

    // MARK: - Low Disk & Large Trash Alerts

    public func checkStorageAlerts(
        lowDiskGB: Int,
        largeTrashGB: Int,
        homeDirectory: URL? = nil
    ) -> [String] {
        var warnings: [String] = []
        let snap = captureHealthSnapshot()
        let lowBytes = Int64(max(1, lowDiskGB)) * 1_073_741_824
        if snap.diskFreeBytes > 0 && snap.diskFreeBytes < lowBytes {
            let freeText = ByteCountFormatter.string(fromByteCount: snap.diskFreeBytes, countStyle: .file)
            warnings.append("Low disk space: only \(freeText) free (below \(lowDiskGB) GB threshold).")
        }

        let home = homeDirectory ?? FileManager.default.homeDirectoryForCurrentUser
        let trashSize = sizeCalculator.directorySize(at: home.appendingPathComponent(".Trash"))
        let trashLimit = Int64(max(1, largeTrashGB)) * 1_073_741_824
        if trashSize > trashLimit {
            let trashText = ByteCountFormatter.string(fromByteCount: trashSize, countStyle: .file)
            warnings.append("Large Trash: \(trashText) in Trash (above \(largeTrashGB) GB threshold).")
        }

        return warnings
    }

    // MARK: - Diagnostic Report Export

    public func generateDiagnosticReportMarkdown(
        health: SystemHealthSnapshot,
        battery: BatteryHealthInfo?,
        installedAppsCount: Int,
        backgroundAgentsCount: Int,
        totalBytesFreed: Int64
    ) -> String {
        let fmtBytes: (Int64) -> String = { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
        let fmtMem: (UInt64) -> String = { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .memory) }
        let hrs = Int(health.uptimeSeconds) / 3600
        let mins = (Int(health.uptimeSeconds) % 3600) / 60

        var lines: [String] = [
            "# MacPulse Diagnostic Report",
            "",
            "- **Generated:** \(ISO8601DateFormatter().string(from: Date()))",
            "- **macOS Version:** \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "- **Uptime:** \(hrs)h \(mins)m",
            "- **CPU Load (1m):** \(String(format: "%.2f", health.cpuLoad1Min))",
            "",
            "## Storage & Cleanup",
            "- **Disk Free:** \(fmtBytes(health.diskFreeBytes)) / \(fmtBytes(health.diskTotalBytes))",
            "- **Lifetime Space Freed by MacHide:** \(fmtBytes(totalBytesFreed))",
            "",
            "## Memory Breakdown",
            "- **Total RAM:** \(fmtMem(health.memoryTotalBytes))",
            "- **Used:** \(fmtMem(health.memoryUsedBytes)) (Active: \(fmtMem(health.memoryActiveBytes)), Wired: \(fmtMem(health.memoryWiredBytes)), Compressed: \(fmtMem(health.memoryCompressedBytes)))",
            "- **Free / Available:** \(fmtMem(health.memoryFreeBytes))",
            ""
        ]

        if let battery {
            lines.append(contentsOf: [
                "## Battery Health",
                "- **Charge:** \(battery.currentChargePercent)% (\(battery.isCharging ? "Charging" : "On Battery"))",
                "- **Max Capacity:** \(battery.maxCapacityPercent)% (\(battery.condition))",
                "- **Cycle Count:** \(battery.cycleCount)",
                ""
            ])
        }

        lines.append(contentsOf: [
            "## System Inventory",
            "- **Discovered Apps:** \(installedAppsCount)",
            "- **Background Agents/Daemons:** \(backgroundAgentsCount)",
            "- **Active GUI Apps:** \(health.runningApps.count)"
        ])

        return lines.joined(separator: "\n")
    }

    public func postStorageNotification(title: String, body: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(identifier: "machide.storage.\(UUID().uuidString)", content: content, trigger: nil)
            center.add(request)
        }
    }
}
