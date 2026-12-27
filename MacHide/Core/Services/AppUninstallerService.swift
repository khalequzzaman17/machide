import Foundation
import AppKit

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
            isSystemApp: isSystem,
            isRunning: running,
            associatedItems: [bundleItem],
            hasScannedLeftovers: false
        )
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

        // 9. Installer Receipts (/var/db/receipts)
        let receiptsDir = sysLib.deletingLastPathComponent().appendingPathComponent("var/db/receipts")
        scanDirectory(receiptsDir, category: .receipts, allowNameMatch: false, prefixMatchOnly: true, requiresAdmin: true, defaultSelected: false)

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

    /// Moves selected items (including `.app` bundle if selected) to the Trash.
    /// Unloads user LaunchAgents before trashing them.
    public func uninstallApp(
        _ app: InstalledAppInfo,
        selectedItemIDs: Set<UUID>,
        terminateIfRunning: Bool = true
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

        for item in targets {
            if item.category == .launchItems && item.url.pathExtension == "plist" {
                _ = try? processRunner.run(
                    executablePath: "/bin/launchctl",
                    arguments: ["unload", item.url.path]
                )
            }

            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                trashedPaths.append(item.url.path)
                bytesFreed += item.size
            } catch {
                failures.append((path: item.url.path, reason: error.localizedDescription))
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
}
