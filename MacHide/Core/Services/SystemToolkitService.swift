import Foundation
import AppKit
import Darwin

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
        let usedMem = readUsedMemoryBytes()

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
            memoryUsedBytes: usedMem,
            memoryTotalBytes: totalMem,
            runningApps: runningApps
        )
    }

    @discardableResult
    public func quitRunningApp(pid: Int32) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        if app.terminate() { return true }
        return app.forceTerminate()
    }

    private func readUsedMemoryBytes() -> UInt64 {
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &vmStats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let pageSize = UInt64(vm_kernel_page_size)
        let active = UInt64(vmStats.active_count) * pageSize
        let wired = UInt64(vmStats.wire_count) * pageSize
        let compressed = UInt64(vmStats.compressor_page_count) * pageSize
        return active + wired + compressed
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
}
