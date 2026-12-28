import Foundation
import AppKit
import CoreServices
import MachO
import Security
import Darwin

/// Discovers installed macOS applications, scans their associated leftovers across Library
/// locations (inspired by CleanMyMac's UninstallerScanning architecture), terminates running
/// processes when needed, and safely moves selected artifacts to the Trash.
public final class AppUninstallerService: @unchecked Sendable {
    private let processRunner: ProcessRunning

    public init(processRunner: ProcessRunning = SystemProcessRunner()) {
        self.processRunner = processRunner
    }

    public static var defaultApplicationDirectories: [URL] {
        let homeApps = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        return [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true),
            homeApps
        ]
    }

    /// Discovers `.app` bundles in the target application directories.
    public func discoverInstalledApps(searchDirectories: [URL]? = nil) -> [InstalledAppInfo] {
        let fm = FileManager.default
        let directories = searchDirectories ?? Self.defaultApplicationDirectories
        var seenPaths = Set<String>()
        var apps: [InstalledAppInfo] = []

        for dir in directories {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            guard let contents = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for itemURL in contents where itemURL.pathExtension.lowercased() == "app" {
                let standardized = itemURL.standardizedFileURL.path
                guard !seenPaths.contains(standardized) else { continue }
                seenPaths.insert(standardized)

                if let info = buildAppInfo(at: itemURL) {
                    apps.append(info)
                }
            }
        }

        return apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Builds `InstalledAppInfo` from an `.app` bundle's `Info.plist`.
    public func buildAppInfo(at bundleURL: URL) -> InstalledAppInfo? {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: bundleURL.path, isDirectory: &isDir), isDir.boolValue else {
            return nil
        }

        let plistURL = bundleURL.appendingPathComponent("Contents/Info.plist")
        let plist = NSDictionary(contentsOf: plistURL) as? [String: Any]

        let rawDisplayName = (plist?["CFBundleDisplayName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawBundleName = (plist?["CFBundleName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackName = bundleURL.deletingPathExtension().lastPathComponent
        let name = [rawDisplayName, rawBundleName, fallbackName]
            .compactMap { $0 }
            .first { !$0.isEmpty } ?? fallbackName

        let bundleID = (plist?["CFBundleIdentifier"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = (plist?["CFBundleShortVersionString"] as? String)
            ?? (plist?["CFBundleVersion"] as? String)
            ?? "—"

        let standardized = bundleURL.standardizedFileURL.path
        let resolved = bundleURL.resolvingSymlinksInPath().standardizedFileURL.path
        let isSystem = standardized.hasPrefix("/System/")
            || resolved.hasPrefix("/System/")
            || (bundleID?.hasPrefix("com.apple.") == true && standardized.hasPrefix("/System"))

        let running = isAppRunning(bundleIdentifier: bundleID, bundleURL: bundleURL)
        let size = directorySize(at: bundleURL)
        let lastUsed = readLastUsedDate(for: bundleURL)
        let arch = detectAppArchitecture(at: bundleURL, executableName: plist?["CFBundleExecutable"] as? String)

        let bundleItem = AppAssociatedItem(
            url: bundleURL,
            name: bundleURL.lastPathComponent,
            category: .applicationBundle,
            size: size,
            isSelected: !isSystem,
            requiresElevatedPermissions: isSystem
        )

        return InstalledAppInfo(
            name: name,
            bundleIdentifier: bundleID,
            version: version,
            bundleURL: bundleURL,
            bundleSize: size,
            lastUsedDate: lastUsed,
            architecture: arch,
            isSystemApp: isSystem,
            isRunning: running,
            associatedItems: [bundleItem],
            hasScannedLeftovers: false
        )
    }

    /// Reads the Mach-O header of an app's main executable to classify Apple Silicon, Universal, or Intel.
    public func detectAppArchitecture(at bundleURL: URL, executableName: String? = nil) -> AppArchitecture {
        let exeName = executableName ?? (NSDictionary(contentsOf: bundleURL.appendingPathComponent("Contents/Info.plist"))?["CFBundleExecutable"] as? String)
        guard let exeName, !exeName.isEmpty else { return .unknown }
        let exeURL = bundleURL.appendingPathComponent("Contents/MacOS/\(exeName)")
        guard let handle = try? FileHandle(forReadingFrom: exeURL) else { return .unknown }
        defer { try? handle.close() }

        let headerData = handle.readData(ofLength: 1024)
        guard headerData.count >= 8 else { return .unknown }

        func readUInt32(_ offset: Int, bigEndian: Bool) -> UInt32 {
            let sub = headerData.subdata(in: offset..<(offset + 4))
            let raw = sub.withUnsafeBytes { $0.load(as: UInt32.self) }
            return bigEndian ? UInt32(bigEndian: raw) : UInt32(littleEndian: raw)
        }

        let magicBE = readUInt32(0, bigEndian: true)
        let magicLE = readUInt32(0, bigEndian: false)

        if magicBE == FAT_MAGIC || magicBE == FAT_MAGIC_64 {
            let nfat = Int(readUInt32(4, bigEndian: true))
            let stride = (magicBE == FAT_MAGIC_64) ? 32 : 20
            var hasArm64 = false
            var hasX86_64 = false
            for i in 0..<min(nfat, 16) {
                let offset = 8 + (i * stride)
                guard offset + 4 <= headerData.count else { break }
                let cpu = Int32(bitPattern: readUInt32(offset, bigEndian: true))
                if cpu == CPU_TYPE_ARM64 { hasArm64 = true }
                if cpu == CPU_TYPE_X86_64 { hasX86_64 = true }
            }
            if hasArm64 && hasX86_64 { return .universal }
            if hasArm64 { return .appleSilicon }
            if hasX86_64 { return .intel }
            return .unknown
        }

        if magicLE == MH_MAGIC_64 {
            let cpu = Int32(bitPattern: readUInt32(4, bigEndian: false))
            if cpu == CPU_TYPE_ARM64 { return .appleSilicon }
            if cpu == CPU_TYPE_X86_64 { return .intel }
        }

        return .unknown
    }

    /// Reads Spotlight `kMDItemLastUsedDate` (with `contentModificationDate` fallback).
    public func readLastUsedDate(for bundleURL: URL) -> Date? {
        if let mdItem = MDItemCreateWithURL(kCFAllocatorDefault, bundleURL as CFURL),
           let attr = MDItemCopyAttribute(mdItem, kMDItemLastUsedDate) as? Date {
            return attr
        }
        let values = try? bundleURL.resourceValues(forKeys: [.contentModificationDateKey])
        return values?.contentModificationDate
    }

    /// Scans all macOS leftover locations for artifacts belonging to `app`.
    public func scanAssociatedItems(
        for app: InstalledAppInfo,
        homeDirectory: URL? = nil,
        systemLibrary: URL? = nil
    ) -> [AppAssociatedItem] {
        let fm = FileManager.default
        let home = homeDirectory ?? fm.homeDirectoryForCurrentUser
        let userLib = home.appendingPathComponent("Library", isDirectory: true)
        let sysLib = systemLibrary ?? URL(fileURLWithPath: "/Library", isDirectory: true)

        var items: [AppAssociatedItem] = [
            AppAssociatedItem(
                url: app.bundleURL,
                name: app.bundleURL.lastPathComponent,
                category: .applicationBundle,
                size: app.bundleSize,
                isSelected: !app.isSystemApp,
                requiresElevatedPermissions: app.isSystemApp
            )
        ]

        var seenPaths = Set<String>([app.bundleURL.standardizedFileURL.path])
        let bundleID = app.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines)
        let appName = app.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let bundleFileBase = app.bundleURL.deletingPathExtension().lastPathComponent

        let exactNames = Set([appName, bundleFileBase].filter { $0.count >= 3 }.map { $0.lowercased() })
        let lowerBundleID = bundleID?.lowercased()

        func appendIfNew(_ url: URL, category: AppLeftoverCategory, requiresAdmin: Bool = false, defaultSelected: Bool = true) {
            let path = url.standardizedFileURL.path
            guard !seenPaths.contains(path), fm.fileExists(atPath: path) else { return }
            seenPaths.insert(path)
            let size = directorySize(at: url)
            items.append(AppAssociatedItem(
                url: url,
                category: category,
                size: size,
                isSelected: defaultSelected && !requiresAdmin,
                requiresElevatedPermissions: requiresAdmin
            ))
        }

        func matchesBundleOrName(_ candidateName: String, allowNameMatch: Bool, prefixMatchOnly: Bool = false) -> Bool {
            let lower = candidateName.lowercased()
            if let lowerBundleID, !lowerBundleID.isEmpty {
                if lower == lowerBundleID || lower.hasPrefix(lowerBundleID + ".") {
                    return true
                }
                if prefixMatchOnly, lower.contains(lowerBundleID) {
                    return true
                }
            }
            if allowNameMatch {
                if exactNames.contains(lower) {
                    return true
                }
                if prefixMatchOnly {
                    for name in exactNames where lower.hasPrefix(name + "_") || lower.hasPrefix(name + "-") || lower.hasPrefix(name + ".") {
                        return true
                    }
                }
            }
            return false
        }

        func scanDirectory(
            _ dir: URL,
            category: AppLeftoverCategory,
            allowNameMatch: Bool,
            prefixMatchOnly: Bool = false,
            requiresAdmin: Bool = false,
            defaultSelected: Bool = true
        ) {
            guard let contents = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: []) else {
                return
            }
            for child in contents {
                let name = child.lastPathComponent
                let baseName = child.deletingPathExtension().lastPathComponent
                if matchesBundleOrName(name, allowNameMatch: allowNameMatch, prefixMatchOnly: prefixMatchOnly)
                    || matchesBundleOrName(baseName, allowNameMatch: allowNameMatch, prefixMatchOnly: prefixMatchOnly) {
                    appendIfNew(child, category: category, requiresAdmin: requiresAdmin, defaultSelected: defaultSelected)
                }
            }
        }

        // 1. Application Support (User + System)
        scanDirectory(userLib.appendingPathComponent("Application Support"), category: .applicationSupport, allowNameMatch: true)
        scanDirectory(sysLib.appendingPathComponent("Application Support"), category: .applicationSupport, allowNameMatch: true, requiresAdmin: true)

        // 2. Containers & Group Containers
        scanDirectory(userLib.appendingPathComponent("Containers"), category: .containers, allowNameMatch: false)
        scanDirectory(userLib.appendingPathComponent("Group Containers"), category: .containers, allowNameMatch: false, prefixMatchOnly: true)

        // 3. Preferences & ByHost (User + System)
        scanDirectory(userLib.appendingPathComponent("Preferences"), category: .preferences, allowNameMatch: false, prefixMatchOnly: true)
        scanDirectory(userLib.appendingPathComponent("Preferences/ByHost"), category: .preferences, allowNameMatch: false, prefixMatchOnly: true)
        scanDirectory(sysLib.appendingPathComponent("Preferences"), category: .preferences, allowNameMatch: false, requiresAdmin: true)

        // 4. Caches & HTTPStorages
        scanDirectory(userLib.appendingPathComponent("Caches"), category: .caches, allowNameMatch: true)
        scanDirectory(userLib.appendingPathComponent("HTTPStorages"), category: .caches, allowNameMatch: false)
        scanDirectory(sysLib.appendingPathComponent("Caches"), category: .caches, allowNameMatch: true, requiresAdmin: true)

        // 5. Saved Application State & WebKit
        scanDirectory(userLib.appendingPathComponent("Saved Application State"), category: .savedState, allowNameMatch: false)
        scanDirectory(userLib.appendingPathComponent("WebKit"), category: .savedState, allowNameMatch: false)

        // 6. Logs & CrashReporter / DiagnosticReports
        scanDirectory(userLib.appendingPathComponent("Logs"), category: .logs, allowNameMatch: true)
        scanDirectory(userLib.appendingPathComponent("Logs/DiagnosticReports"), category: .logs, allowNameMatch: true, prefixMatchOnly: true)
        scanDirectory(userLib.appendingPathComponent("Application Support/CrashReporter"), category: .logs, allowNameMatch: true, prefixMatchOnly: true)
        scanDirectory(sysLib.appendingPathComponent("Logs"), category: .logs, allowNameMatch: true, requiresAdmin: true)

        // 7. LaunchAgents & LaunchDaemons
        scanDirectory(userLib.appendingPathComponent("LaunchAgents"), category: .launchItems, allowNameMatch: false, prefixMatchOnly: true)
        scanDirectory(sysLib.appendingPathComponent("LaunchAgents"), category: .launchItems, allowNameMatch: false, prefixMatchOnly: true, requiresAdmin: true)
        scanDirectory(sysLib.appendingPathComponent("LaunchDaemons"), category: .launchItems, allowNameMatch: false, prefixMatchOnly: true, requiresAdmin: true)

        // 8. Application Scripts & Cookies
        scanDirectory(userLib.appendingPathComponent("Application Scripts"), category: .scriptsAndCookies, allowNameMatch: false)
        scanDirectory(userLib.appendingPathComponent("Cookies"), category: .scriptsAndCookies, allowNameMatch: false, prefixMatchOnly: true)

        // 9. Installer Receipts (/var/db/receipts) & BOM payload paths
        let receiptsDir = sysLib.deletingLastPathComponent().appendingPathComponent("var/db/receipts")
        scanDirectory(receiptsDir, category: .receipts, allowNameMatch: false, prefixMatchOnly: true, requiresAdmin: true, defaultSelected: false)

        let bomItems = items.filter { $0.category == .receipts && $0.url.pathExtension.lowercased() == "bom" }
        for bomItem in bomItems {
            for payloadURL in scanBOMReceiptPaths(at: bomItem.url, appBundleURL: app.bundleURL) {
                appendIfNew(payloadURL, category: .receipts, requiresAdmin: true, defaultSelected: false)
            }
        }

        return items.sorted { lhs, rhs in
            if lhs.category == .applicationBundle && rhs.category != .applicationBundle { return true }
            if lhs.category != .applicationBundle && rhs.category == .applicationBundle { return false }
            if lhs.size != rhs.size { return lhs.size > rhs.size }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// Checks whether the application is currently running.
    public func isAppRunning(bundleIdentifier: String?, bundleURL: URL) -> Bool {
        if let bundleIdentifier, !bundleIdentifier.isEmpty {
            if !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty {
                return true
            }
        }
        let targetPath = bundleURL.standardizedFileURL.path
        return NSWorkspace.shared.runningApplications.contains {
            $0.bundleURL?.standardizedFileURL.path == targetPath
        }
    }

    /// Gracefully terminates running instances of the app, with forceTerminate fallback if needed.
    @discardableResult
    public func terminateAppIfRunning(_ app: InstalledAppInfo) -> Bool {
        var matched: [NSRunningApplication] = []
        if let bundleID = app.bundleIdentifier, !bundleID.isEmpty {
            matched.append(contentsOf: NSRunningApplication.runningApplications(withBundleIdentifier: bundleID))
        }
        let targetPath = app.bundleURL.standardizedFileURL.path
        for running in NSWorkspace.shared.runningApplications where running.bundleURL?.standardizedFileURL.path == targetPath {
            if !matched.contains(where: { $0.processIdentifier == running.processIdentifier }) {
                matched.append(running)
            }
        }
        guard !matched.isEmpty else { return false }

        for instance in matched {
            _ = instance.terminate()
        }

        let deadline = Date().addingTimeInterval(1.5)
        while Date() < deadline && matched.contains(where: { !$0.isTerminated }) {
            Thread.sleep(forTimeInterval: 0.1)
        }

        for instance in matched where !instance.isTerminated {
            _ = instance.forceTerminate()
        }
        return true
    }

    /// Parses a `.bom` receipt using `/usr/bin/lsbom` and returns safe app-specific installed files
    /// outside the `.app` bundle itself (e.g., CLI tools or helper binaries).
    public func scanBOMReceiptPaths(at bomURL: URL, appBundleURL: URL) -> [URL] {
        guard let output = try? processRunner.run(
            executablePath: "/usr/bin/lsbom",
            arguments: ["-f", "-s", bomURL.path]
        ), output.succeeded else {
            return []
        }

        let fm = FileManager.default
        let appBundlePath = appBundleURL.standardizedFileURL.path
        let protectedRoots: Set<String> = [
            "/", "/Applications", "/Library", "/System", "/usr", "/usr/local",
            "/usr/local/bin", "/usr/local/lib", "/usr/local/share", "/opt"
        ]

        var results: [URL] = []
        for rawLine in output.stdout.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed != "." else { continue }
            let cleanRelative = trimmed.hasPrefix("./") ? String(trimmed.dropFirst(1)) : (trimmed.hasPrefix("/") ? trimmed : "/\(trimmed)")
            let url = URL(fileURLWithPath: cleanRelative).standardizedFileURL
            let path = url.path

            if protectedRoots.contains(path) || path.hasPrefix("/System/") { continue }
            if path == appBundlePath || path.hasPrefix(appBundlePath + "/") { continue }
            if fm.fileExists(atPath: path) {
                results.append(url)
            }
        }
        return results
    }

    /// Scans user Library directories for orphaned leftovers belonging to apps that are no longer installed.
    public func scanOrphanedLeftovers(
        installedApps: [InstalledAppInfo],
        homeDirectory: URL? = nil
    ) -> [OrphanedLeftoverItem] {
        let fm = FileManager.default
        let home = homeDirectory ?? fm.homeDirectoryForCurrentUser
        let userLib = home.appendingPathComponent("Library", isDirectory: true)

        let installedBundleIDs = Set(
            installedApps.compactMap { $0.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        )
        let installedNames = Set(
            installedApps.flatMap { [$0.name.lowercased(), $0.bundleURL.deletingPathExtension().lastPathComponent.lowercased()] }
        )

        let candidateDirs: [(URL, AppLeftoverCategory)] = [
            (userLib.appendingPathComponent("Application Support"), .applicationSupport),
            (userLib.appendingPathComponent("Caches"), .caches),
            (userLib.appendingPathComponent("Containers"), .containers),
            (userLib.appendingPathComponent("Preferences"), .preferences),
            (userLib.appendingPathComponent("Saved Application State"), .savedState),
            (userLib.appendingPathComponent("Logs"), .logs)
        ]

        let reverseDNSPrefixes = ["com.", "org.", "io.", "net.", "app.", "dev.", "ai.", "co."]
        var orphaned: [OrphanedLeftoverItem] = []
        var seenPaths = Set<String>()

        for (dir, category) in candidateDirs {
            guard let contents = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                continue
            }

            for child in contents {
                let path = child.standardizedFileURL.path
                guard !seenPaths.contains(path) else { continue }

                var candidateID = child.lastPathComponent
                if candidateID.hasSuffix(".savedState") {
                    candidateID = String(candidateID.dropLast(".savedState".count))
                } else if candidateID.hasSuffix(".plist") {
                    candidateID = String(candidateID.dropLast(".plist".count))
                }
                let lowerID = candidateID.lowercased()

                // Only inspect reverse-DNS identifiers so we never flag generic folders like "Adobe" or "Google"
                guard reverseDNSPrefixes.contains(where: { lowerID.hasPrefix($0) }),
                      lowerID.filter({ $0 == "." }).count >= 2 else {
                    continue
                }
                if lowerID.hasPrefix("com.apple.") || lowerID.hasPrefix("group.com.apple.") {
                    continue
                }

                let matchesInstalled = installedBundleIDs.contains { id in
                    lowerID == id || lowerID.hasPrefix(id + ".") || id.hasPrefix(lowerID + ".")
                } || installedNames.contains { name in
                    name.count >= 4 && lowerID.contains("." + name)
                }

                guard !matchesInstalled else { continue }

                seenPaths.insert(path)
                let size = directorySize(at: child)
                orphaned.append(OrphanedLeftoverItem(
                    url: child,
                    inferredBundleID: candidateID,
                    category: category,
                    size: size
                ))
            }
        }

        return orphaned.sorted { $0.size > $1.size }
    }

    /// Moves selected orphaned leftovers to the Trash.
    public func cleanOrphanedLeftovers(_ items: [OrphanedLeftoverItem]) -> AppUninstallResult {
        var trashed: [String] = []
        var failures: [(path: String, reason: String)] = []
        var bytesFreed: Int64 = 0

        for item in items {
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                trashed.append(item.url.path)
                bytesFreed += item.size
            } catch {
                failures.append((path: item.url.path, reason: error.localizedDescription))
            }
        }

        return AppUninstallResult(
            appName: "Orphaned Leftovers",
            trashedPaths: trashed,
            failures: failures,
            bytesFreed: bytesFreed,
            terminatedRunningApp: false
        )
    }

    /// Moves selected items (including `.app` bundle if selected) to the Trash.
    /// Unloads LaunchAgents before trashing them, and optionally elevates via macOS admin prompt
    /// for system-wide `/Library` items.
    public func uninstallApp(
        _ app: InstalledAppInfo,
        selectedItemIDs: Set<UUID>,
        terminateIfRunning: Bool = true,
        allowAdminElevation: Bool = true
    ) -> AppUninstallResult {
        guard !app.isSystemApp else {
            return AppUninstallResult(
                appName: app.name,
                trashedPaths: [],
                failures: [(path: app.bundleURL.path, reason: "macOS system applications cannot be uninstalled.")],
                bytesFreed: 0,
                terminatedRunningApp: false
            )
        }

        let didTerminate = terminateIfRunning ? terminateAppIfRunning(app) : false
        let targets = app.associatedItems.filter { selectedItemIDs.contains($0.id) }

        var trashedPaths: [String] = []
        var failures: [(path: String, reason: String)] = []
        var bytesFreed: Int64 = 0
        var elevatedTargets: [AppAssociatedItem] = []

        for item in targets {
            if item.requiresElevatedPermissions {
                elevatedTargets.append(item)
                continue
            }

            if item.category == .launchItems && item.url.pathExtension == "plist" {
                _ = try? processRunner.run(
                    executablePath: "/bin/launchctl",
                    arguments: ["unload", item.url.path]
                )
            }

            if item.category == .applicationBundle,
               let caskName = app.homebrewCaskName,
               let brew = SystemToolkitService(processRunner: processRunner).resolveBrewExecutable() {
                _ = try? processRunner.run(
                    executablePath: brew,
                    arguments: ["uninstall", "--cask", caskName]
                )
                if !FileManager.default.fileExists(atPath: item.url.path) {
                    trashedPaths.append(item.url.path)
                    bytesFreed += item.size
                    continue
                }
            }

            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                trashedPaths.append(item.url.path)
                bytesFreed += item.size
            } catch {
                if allowAdminElevation {
                    elevatedTargets.append(item)
                } else {
                    failures.append((path: item.url.path, reason: error.localizedDescription))
                }
            }
        }

        if !elevatedTargets.isEmpty {
            if allowAdminElevation {
                let adminResult = trashItemsWithAdminPrivileges(elevatedTargets)
                trashedPaths.append(contentsOf: adminResult.trashedPaths)
                failures.append(contentsOf: adminResult.failures)
                bytesFreed += adminResult.bytesFreed
            } else {
                for item in elevatedTargets {
                    failures.append((path: item.url.path, reason: "Administrator privileges required."))
                }
            }
        }

        return AppUninstallResult(
            appName: app.name,
            trashedPaths: trashedPaths,
            failures: failures,
            bytesFreed: bytesFreed,
            terminatedRunningApp: didTerminate
        )
    }

    private func trashItemsWithAdminPrivileges(_ items: [AppAssociatedItem]) -> (trashedPaths: [String], failures: [(path: String, reason: String)], bytesFreed: Int64) {
        let userTrashPath = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash").path
        var commands: [String] = []

        for item in items {
            let escaped = shellSingleQuote(item.url.path)
            if item.category == .launchItems && item.url.pathExtension == "plist" {
                commands.append("/bin/launchctl unload \(escaped) 2>/dev/null || true")
            }
            let destName = "\(UUID().uuidString.prefix(8))-\(item.url.lastPathComponent)"
            let destEscaped = shellSingleQuote("\(userTrashPath)/\(destName)")
            commands.append("/bin/mv \(escaped) \(destEscaped)")
        }

        let shellCmd = commands.joined(separator: " && ")
        let appleScriptEscaped = shellCmd
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(appleScriptEscaped)\" with administrator privileges"

        do {
            let output = try processRunner.run(executablePath: "/usr/bin/osascript", arguments: ["-e", script])
            if output.succeeded {
                return (
                    trashedPaths: items.map(\.url.path),
                    failures: [],
                    bytesFreed: items.reduce(0) { $0 + $1.size }
                )
            } else {
                let err = output.stderr.isEmpty ? "Administrator authorization failed or was cancelled." : output.stderr
                return ([], items.map { ($0.url.path, err) }, 0)
            }
        } catch {
            return ([], items.map { ($0.url.path, error.localizedDescription) }, 0)
        }
    }

    private func shellSingleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    // MARK: - System Plugins (Audio, PreferencePanes, QuickLook)

    /// Discovers installed Audio Plug-Ins, Preference Panes, and QuickLook Plug-Ins.
    public func scanSystemPlugins(
        homeDirectory: URL? = nil,
        systemLibrary: URL? = nil
    ) -> [SystemPluginItem] {
        let fm = FileManager.default
        let home = homeDirectory ?? fm.homeDirectoryForCurrentUser
        let userLib = home.appendingPathComponent("Library", isDirectory: true)
        let sysLib = systemLibrary ?? URL(fileURLWithPath: "/Library", isDirectory: true)

        let locations: [(URL, SystemPluginCategory, Bool)] = [
            (userLib.appendingPathComponent("Audio/Plug-Ins/Components"), .audio, false),
            (userLib.appendingPathComponent("Audio/Plug-Ins/VST"), .audio, false),
            (userLib.appendingPathComponent("Audio/Plug-Ins/VST3"), .audio, false),
            (sysLib.appendingPathComponent("Audio/Plug-Ins/Components"), .audio, true),
            (sysLib.appendingPathComponent("Audio/Plug-Ins/VST"), .audio, true),
            (sysLib.appendingPathComponent("Audio/Plug-Ins/VST3"), .audio, true),
            (sysLib.appendingPathComponent("Audio/Plug-Ins/HAL"), .audio, true),
            (userLib.appendingPathComponent("PreferencePanes"), .preferencePanes, false),
            (sysLib.appendingPathComponent("PreferencePanes"), .preferencePanes, true),
            (userLib.appendingPathComponent("QuickLook"), .quickLook, false),
            (sysLib.appendingPathComponent("QuickLook"), .quickLook, true)
        ]

        var plugins: [SystemPluginItem] = []
        var seen = Set<String>()

        for (dir, category, requiresAdmin) in locations {
            guard let contents = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                continue
            }
            for child in contents {
                let path = child.standardizedFileURL.path
                guard !seen.contains(path) else { continue }
                seen.insert(path)
                let size = directorySize(at: child)
                plugins.append(SystemPluginItem(
                    url: child,
                    category: category,
                    size: size,
                    requiresElevatedPermissions: requiresAdmin
                ))
            }
        }

        return plugins.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Removes a system/user plugin by moving it to Trash (with admin elevation if needed).
    public func removeSystemPlugin(_ plugin: SystemPluginItem) -> AppUninstallResult {
        let item = AppAssociatedItem(
            url: plugin.url,
            name: plugin.name,
            category: .applicationSupport,
            size: plugin.size,
            isSelected: true,
            requiresElevatedPermissions: plugin.requiresElevatedPermissions
        )
        if plugin.requiresElevatedPermissions {
            let res = trashItemsWithAdminPrivileges([item])
            return AppUninstallResult(
                appName: plugin.name,
                trashedPaths: res.trashedPaths,
                failures: res.failures,
                bytesFreed: res.bytesFreed,
                terminatedRunningApp: false
            )
        }
        do {
            try FileManager.default.trashItem(at: plugin.url, resultingItemURL: nil)
            return AppUninstallResult(
                appName: plugin.name,
                trashedPaths: [plugin.url.path],
                failures: [],
                bytesFreed: plugin.size,
                terminatedRunningApp: false
            )
        } catch {
            return AppUninstallResult(
                appName: plugin.name,
                trashedPaths: [],
                failures: [(path: plugin.url.path, reason: error.localizedDescription)],
                bytesFreed: 0,
                terminatedRunningApp: false
            )
        }
    }

    // MARK: - Code Signature & Gatekeeper Quarantine

    /// Inspects an `.app` bundle's code signature using macOS `Security.framework`.
    public func inspectCodeSignature(at bundleURL: URL) -> (status: AppSigningStatus, authority: String?) {
        var staticCode: SecStaticCode?
        let createStatus = SecStaticCodeCreateWithPath(bundleURL as CFURL, SecCSFlags(), &staticCode)
        guard createStatus == errSecSuccess, let code = staticCode else {
            return (.unsigned, nil)
        }

        var infoCF: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        let copyStatus = SecCodeCopySigningInformation(code, flags, &infoCF)
        guard copyStatus == errSecSuccess, let info = infoCF as? [String: Any] else {
            return (.unsigned, nil)
        }

        let certs = info[kSecCodeInfoCertificates as String] as? [SecCertificate] ?? []
        let authority = certs.first.flatMap { SecCertificateCopySubjectSummary($0) as String? }
        let codeFlags = info[kSecCodeInfoFlags as String] as? UInt32 ?? 0
        let isAdHoc = (codeFlags & 0x0002) != 0

        if isAdHoc || certs.isEmpty {
            return (.adHoc, authority)
        }
        if let authority {
            if authority.contains("Developer ID") {
                return (.developerID, authority)
            }
            if authority.contains("Apple Mac OS Application Signing") || authority.contains("Mac App Store") {
                return (.appStore, authority)
            }
            if authority.contains("Apple") || authority.contains("Software Signing") {
                return (.appleSystem, authority)
            }
        }
        return (.developerID, authority)
    }

    /// Checks whether `com.apple.quarantine` extended attribute is present on the bundle.
    public func hasQuarantineAttribute(at bundleURL: URL) -> Bool {
        getxattr(bundleURL.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW) >= 0
    }

    /// Recursively removes `com.apple.quarantine` extended attribute from the bundle.
    public func clearQuarantineAttribute(at bundleURL: URL) throws {
        let output = try processRunner.run(
            executablePath: "/usr/bin/xattr",
            arguments: ["-dr", "com.apple.quarantine", bundleURL.standardizedFileURL.path]
        )
        if !output.succeeded {
            throw ItemVisibilityError.chflagsFailed(
                bundleURL.path,
                output.stderr.isEmpty ? "xattr failed (exit \(output.exitCode))." : output.stderr
            )
        }
    }

    /// Resets an app by trashing its caches, preferences, containers, and logs while keeping the `.app` bundle.
    public func resetApp(_ app: InstalledAppInfo) -> AppUninstallResult {
        let resettableIDs = Set(
            app.associatedItems
                .filter { $0.category != .applicationBundle && $0.category != .receipts && !$0.requiresElevatedPermissions }
                .map(\.id)
        )
        return uninstallApp(app, selectedItemIDs: resettableIDs, terminateIfRunning: true)
    }

    /// Computes recursive file/directory size (returns 0 for symlinks or unreadable entries).
    public func directorySize(at url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }

        if !isDir.boolValue {
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        }

        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey],
            options: [],
            errorHandler: { _, _ in true }
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true { continue }
            if values?.isRegularFile == true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }

    // MARK: - Homebrew Cask Sync

    /// Checks Homebrew Caskroom directories to see if an `.app` was installed via a Homebrew Cask.
    public func detectHomebrewCask(
        for appName: String,
        bundleURL: URL,
        caskroomPaths: [String] = ["/opt/homebrew/Caskroom", "/usr/local/Caskroom"]
    ) -> String? {
        let fm = FileManager.default
        let targetAppName = bundleURL.lastPathComponent.lowercased()
        let normalizedName = appName.lowercased().replacingOccurrences(of: " ", with: "-")

        for root in caskroomPaths {
            guard let tokens = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for token in tokens {
                let lowerToken = token.lowercased()
                if lowerToken == normalizedName || lowerToken == bundleURL.deletingPathExtension().lastPathComponent.lowercased() {
                    return token
                }
            }
            for token in tokens {
                let tokenDir = URL(fileURLWithPath: root).appendingPathComponent(token)
                guard let versions = try? fm.contentsOfDirectory(at: tokenDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                    continue
                }
                for verDir in versions {
                    if let entries = try? fm.contentsOfDirectory(at: verDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]),
                       entries.contains(where: { $0.lastPathComponent.lowercased() == targetAppName }) {
                        return token
                    }
                }
            }
        }
        return nil
    }

    // MARK: - App Settings Backup (.zip)

    /// Exports an app's Preferences & Application Support items into a `.zip` archive at `destinationURL`.
    @discardableResult
    public func backupAppSettings(for app: InstalledAppInfo, destinationURL: URL) throws -> URL {
        let fm = FileManager.default
        let backupItems = app.associatedItems.filter {
            ($0.category == .preferences || $0.category == .applicationSupport) && fm.fileExists(atPath: $0.url.path)
        }
        guard !backupItems.isEmpty else {
            throw ItemVisibilityError.itemNotFound("No Preferences or Application Support files found to back up for \(app.name).")
        }

        let stagingDir = fm.temporaryDirectory.appendingPathComponent("MacHideBackup-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        for item in backupItems {
            let catFolder = stagingDir.appendingPathComponent(item.category.rawValue, isDirectory: true)
            try fm.createDirectory(at: catFolder, withIntermediateDirectories: true)
            let dest = catFolder.appendingPathComponent(item.url.lastPathComponent)
            try? fm.copyItem(at: item.url, to: dest)
        }

        let output = try processRunner.run(
            executablePath: "/usr/bin/ditto",
            arguments: ["-c", "-k", "--sequesterRsrc", "--keepParent", stagingDir.path, destinationURL.path]
        )
        guard output.succeeded else {
            throw ItemVisibilityError.chflagsFailed(
                destinationURL.path,
                output.stderr.isEmpty ? "ditto failed (exit \(output.exitCode))." : output.stderr
            )
        }
        return destinationURL
    }
}
