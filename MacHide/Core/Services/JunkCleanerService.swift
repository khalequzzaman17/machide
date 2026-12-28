import Foundation
import CryptoKit

/// Scans and safely cleans user/developer junk caches, logs, Trash, and large/old files.
public final class JunkCleanerService: @unchecked Sendable {
    public static let installerExtensions: Set<String> = ["dmg", "pkg", "iso", "xip"]

    private let sizeCalculator: AppUninstallerService

    public init(sizeCalculator: AppUninstallerService = AppUninstallerService()) {
        self.sizeCalculator = sizeCalculator
    }

    /// Scans safe user caches, logs, Xcode DerivedData, package-manager caches, and Trash.
    public func scanJunk(homeDirectory: URL? = nil, includeTrash: Bool = true) -> [JunkItem] {
        let fm = FileManager.default
        let home = homeDirectory ?? fm.homeDirectoryForCurrentUser
        let userLib = home.appendingPathComponent("Library", isDirectory: true)

        var items: [JunkItem] = []

        func scanChildren(of dir: URL, category: JunkCategory, defaultSelected: Bool = true) {
            guard let contents = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                return
            }
            for child in contents {
                let size = sizeCalculator.directorySize(at: child)
                if size > 0 {
                    items.append(JunkItem(
                        url: child,
                        category: category,
                        size: size,
                        isSelected: defaultSelected
                    ))
                }
            }
        }

        // 1. User Caches & Logs
        scanChildren(of: userLib.appendingPathComponent("Caches"), category: .userCaches)
        scanChildren(of: userLib.appendingPathComponent("Logs"), category: .userLogs)
        scanChildren(of: userLib.appendingPathComponent("Logs/DiagnosticReports"), category: .userLogs)

        // 2. Xcode DerivedData, DeviceSupport & CoreSimulator Caches
        let derivedData = userLib.appendingPathComponent("Developer/Xcode/DerivedData")
        scanChildren(of: derivedData, category: .developerCaches)
        scanChildren(of: userLib.appendingPathComponent("Developer/Xcode/iOS DeviceSupport"), category: .developerCaches)
        scanChildren(of: userLib.appendingPathComponent("Developer/Xcode/watchOS DeviceSupport"), category: .developerCaches)
        let simCaches = userLib.appendingPathComponent("Developer/CoreSimulator/Caches")
        if fm.fileExists(atPath: simCaches.path) {
            let size = sizeCalculator.directorySize(at: simCaches)
            if size > 0 {
                items.append(JunkItem(url: simCaches, name: "CoreSimulator Caches", category: .developerCaches, size: size, isSelected: true))
            }
        }

        // 3. Package Manager Caches (SwiftPM, Homebrew, npm, Composer)
        let pkgDirs: [(URL, String)] = [
            (userLib.appendingPathComponent("Caches/org.swift.swiftpm"), "SwiftPM Cache"),
            (userLib.appendingPathComponent("Caches/Homebrew"), "Homebrew Cache"),
            (home.appendingPathComponent(".npm/_cacache"), "npm Cache"),
            (home.appendingPathComponent(".composer/cache"), "Composer Cache")
        ]
        for (url, label) in pkgDirs where fm.fileExists(atPath: url.path) {
            let size = sizeCalculator.directorySize(at: url)
            if size > 0 {
                items.append(JunkItem(url: url, name: label, category: .packageCaches, size: size, isSelected: true))
            }
        }

        // 4. Trash
        if includeTrash {
            let trashDir = home.appendingPathComponent(".Trash")
            if let contents = try? fm.contentsOfDirectory(at: trashDir, includingPropertiesForKeys: nil, options: []) {
                for child in contents where child.lastPathComponent != ".DS_Store" {
                    let size = sizeCalculator.directorySize(at: child)
                    items.append(JunkItem(url: child, category: .trash, size: size, isSelected: false))
                }
            }
        }

        return items.sorted { $0.size > $1.size }
    }

    /// Cleans selected junk items (regular items are moved to Trash; items already in `.Trash` are permanently removed).
    public func cleanJunk(_ items: [JunkItem]) -> AppUninstallResult {
        let fm = FileManager.default
        var cleaned: [String] = []
        var failures: [(path: String, reason: String)] = []
        var bytesFreed: Int64 = 0

        for item in items {
            do {
                if item.category == .trash {
                    try fm.removeItem(at: item.url)
                } else {
                    try fm.trashItem(at: item.url, resultingItemURL: nil)
                }
                cleaned.append(item.url.path)
                bytesFreed += item.size
            } catch {
                failures.append((path: item.url.path, reason: error.localizedDescription))
            }
        }

        return AppUninstallResult(
            appName: "Junk Cleaner",
            trashedPaths: cleaned,
            failures: failures,
            bytesFreed: bytesFreed,
            terminatedRunningApp: false
        )
    }

    /// Scans a directory recursively for large files (>= `minimumBytes`) or installer archives (`.dmg`, `.pkg`, `.iso`, `.xip`).
    public func scanLargeFiles(
        in directoryURL: URL,
        minimumBytes: Int64 = 100 * 1024 * 1024,
        includeInstallers: Bool = true
    ) -> [LargeFileItem] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .isSymbolicLinkKey, .isPackageKey],
            options: [.skipsHiddenFiles],
            errorHandler: { _, _ in true }
        ) else {
            return []
        }

        var results: [LargeFileItem] = []
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .isSymbolicLinkKey, .isPackageKey])
            if values?.isSymbolicLink == true { continue }
            if values?.isPackage == true {
                enumerator.skipDescendants()
                continue
            }
            guard values?.isRegularFile == true else { continue }

            let size = Int64(values?.fileSize ?? 0)
            let ext = fileURL.pathExtension.lowercased()
            let isInstaller = Self.installerExtensions.contains(ext)

            if size >= minimumBytes || (includeInstallers && isInstaller && size > 0) {
                results.append(LargeFileItem(
                    url: fileURL,
                    size: size,
                    modificationDate: values?.contentModificationDate,
                    isInstallerArchive: isInstaller,
                    isSelected: false
                ))
            }
        }

        return results.sorted { $0.size > $1.size }
    }

    /// Moves selected large files / installers to Trash.
    public func removeLargeFiles(_ items: [LargeFileItem]) -> AppUninstallResult {
        let fm = FileManager.default
        var trashed: [String] = []
        var failures: [(path: String, reason: String)] = []
        var bytesFreed: Int64 = 0

        for item in items {
            do {
                try fm.trashItem(at: item.url, resultingItemURL: nil)
                trashed.append(item.url.path)
                bytesFreed += item.size
            } catch {
                failures.append((path: item.url.path, reason: error.localizedDescription))
            }
        }

        return AppUninstallResult(
            appName: "Large Files",
            trashedPaths: trashed,
            failures: failures,
            bytesFreed: bytesFreed,
            terminatedRunningApp: false
        )
    }

    // MARK: - Duplicate Files (Size + SHA-256)

    /// Finds byte-identical duplicate files in `directoryURL` using two-phase size grouping + SHA-256 hashing.
    public func scanDuplicates(in directoryURL: URL, minimumBytes: Int64 = 1024) -> [DuplicateGroup] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .isSymbolicLinkKey, .isPackageKey],
            options: [.skipsHiddenFiles],
            errorHandler: { _, _ in true }
        ) else {
            return []
        }

        var bySize: [Int64: [(URL, Date?)]] = [:]
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .isSymbolicLinkKey, .isPackageKey])
            if values?.isSymbolicLink == true { continue }
            if values?.isPackage == true {
                enumerator.skipDescendants()
                continue
            }
            guard values?.isRegularFile == true else { continue }
            let size = Int64(values?.fileSize ?? 0)
            guard size >= minimumBytes else { continue }
            bySize[size, default: []].append((fileURL, values?.contentModificationDate))
        }

        var groups: [DuplicateGroup] = []
        for (size, candidates) in bySize where candidates.count >= 2 {
            var byHash: [String: [(URL, Date?)]] = [:]
            for (url, modDate) in candidates {
                if let digest = sha256Hex(of: url) {
                    byHash[digest, default: []].append((url, modDate))
                }
            }

            for (digest, matched) in byHash where matched.count >= 2 {
                // Keep the newest file unselected by default; pre-select older duplicates for cleanup.
                let sorted = matched.sorted { ($0.1 ?? .distantPast) > ($1.1 ?? .distantPast) }
                let entries = sorted.enumerated().map { index, pair in
                    DuplicateFileEntry(
                        url: pair.0,
                        size: size,
                        modificationDate: pair.1,
                        isSelected: index > 0
                    )
                }
                groups.append(DuplicateGroup(sha256: digest, fileSize: size, files: entries))
            }
        }

        return groups.sorted { $0.potentialSavings > $1.potentialSavings }
    }

    /// Moves selected duplicate file entries to Trash.
    public func removeDuplicates(_ entries: [DuplicateFileEntry]) -> AppUninstallResult {
        let fm = FileManager.default
        var trashed: [String] = []
        var failures: [(path: String, reason: String)] = []
        var bytesFreed: Int64 = 0

        for entry in entries {
            do {
                try fm.trashItem(at: entry.url, resultingItemURL: nil)
                trashed.append(entry.url.path)
                bytesFreed += entry.size
            } catch {
                failures.append((path: entry.url.path, reason: error.localizedDescription))
            }
        }

        return AppUninstallResult(
            appName: "Duplicate Files",
            trashedPaths: trashed,
            failures: failures,
            bytesFreed: bytesFreed,
            terminatedRunningApp: false
        )
    }

    private func sha256Hex(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 64 * 1024)
            if chunk.isEmpty { return false }
            hasher.update(data: chunk)
            return true
        }) {}

        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Space Lens & Smart Scan

    /// Scans top-level items inside `directoryURL`, computes each item's recursive size and share of total space.
    public func scanSpaceLens(in directoryURL: URL) -> [SpaceLensEntry] {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: []
        ) else {
            return []
        }

        var rawEntries: [(URL, Int64, Bool)] = []
        var totalBytes: Int64 = 0

        for child in contents {
            let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true { continue }
            let isDir = values?.isDirectory ?? false
            let size = sizeCalculator.directorySize(at: child)
            totalBytes += size
            rawEntries.append((child, size, isDir))
        }

        return rawEntries
            .map { url, size, isDir in
                let share = totalBytes > 0 ? Double(size) / Double(totalBytes) : 0
                return SpaceLensEntry(url: url, size: size, shareOfParent: share, isDirectory: isDir)
            }
            .sorted { $0.size > $1.size }
    }

    /// Runs a unified Smart Scan across User/Dev Junk, Orphaned Leftovers, and Downloads Installers.
    public func runSmartScan(
        uninstallerService: AppUninstallerService,
        homeDirectory: URL? = nil
    ) -> SmartScanReport {
        let home = homeDirectory ?? FileManager.default.homeDirectoryForCurrentUser
        let junk = scanJunk(homeDirectory: home, includeTrash: false)
        let installed = uninstallerService.discoverInstalledApps()
        let orphans = uninstallerService.scanOrphanedLeftovers(installedApps: installed, homeDirectory: home)
        let downloads = home.appendingPathComponent("Downloads", isDirectory: true)
        let installers = scanLargeFiles(in: downloads, minimumBytes: Int64.max, includeInstallers: true)
            .filter(\.isInstallerArchive)

        return SmartScanReport(
            junkItems: junk,
            orphanedLeftovers: orphans,
            oldInstallers: installers
        )
    }

    /// Cleans items inside `directoryURL` whose modification date is older than `days`.
    public func cleanItemsOlderThan(
        days: Int,
        in directoryURL: URL,
        extensions: Set<String>? = nil,
        permanentlyDelete: Bool = false
    ) -> AppUninstallResult {
        guard days > 0 else {
            return AppUninstallResult(appName: "Auto-Clean", trashedPaths: [], failures: [], bytesFreed: 0, terminatedRunningApp: false)
        }
        let fm = FileManager.default
        let cutoff = Date().addingTimeInterval(-Double(days) * 24 * 60 * 60)
        guard let contents = try? fm.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: []
        ) else {
            return AppUninstallResult(appName: "Auto-Clean", trashedPaths: [], failures: [], bytesFreed: 0, terminatedRunningApp: false)
        }

        var cleaned: [String] = []
        var failures: [(path: String, reason: String)] = []
        var bytesFreed: Int64 = 0

        for child in contents where child.lastPathComponent != ".DS_Store" {
            if let extensions {
                let ext = child.pathExtension.lowercased()
                guard extensions.contains(ext) else { continue }
            }
            let values = try? child.resourceValues(forKeys: [.contentModificationDateKey])
            guard let modDate = values?.contentModificationDate, modDate < cutoff else {
                continue
            }
            let size = sizeCalculator.directorySize(at: child)
            do {
                if permanentlyDelete {
                    try fm.removeItem(at: child)
                } else {
                    try fm.trashItem(at: child, resultingItemURL: nil)
                }
                cleaned.append(child.path)
                bytesFreed += size
            } catch {
                failures.append((path: child.path, reason: error.localizedDescription))
            }
        }

        return AppUninstallResult(
            appName: "Auto-Clean",
            trashedPaths: cleaned,
            failures: failures,
            bytesFreed: bytesFreed,
            terminatedRunningApp: false
        )
    }

    // MARK: - Secure File Shredder

    /// Securely overwrites regular files with zero bytes before permanently removing them.
    /// Enforces `SafetyGuardService` so protected directories and system-managed items are never shredded.
    public func shredItems(
        urls: [URL],
        protectedDirectories: [String] = AppSettings.defaultProtectedDirectories,
        safetyGuard: SafetyGuardService = SafetyGuardService()
    ) -> BulkOperationResult {
        let fm = FileManager.default
        var succeeded: [String] = []
        var failures: [(path: String, reason: String)] = []

        for url in urls {
            if safetyGuard.isProtectedLocation(url, protectedDirectories: protectedDirectories) {
                failures.append((path: url.path, reason: "Refusing to shred protected location."))
                continue
            }
            if safetyGuard.isSymbolicLink(url) {
                failures.append((path: url.path, reason: "Refusing to shred symbolic link target."))
                continue
            }

            do {
                try shredRecursively(at: url, fileManager: fm, safetyGuard: safetyGuard)
                succeeded.append(url.path)
            } catch {
                failures.append((path: url.path, reason: error.localizedDescription))
            }
        }

        return BulkOperationResult(succeededPaths: succeeded, failures: failures, undoSteps: [])
    }

    private func shredRecursively(at url: URL, fileManager: FileManager, safetyGuard: SafetyGuardService) throws {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDir) else { return }

        if isDir.boolValue {
            let children = try fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [])
            for child in children where !safetyGuard.isSymbolicLink(child) {
                try shredRecursively(at: child, fileManager: fileManager, safetyGuard: safetyGuard)
            }
            try fileManager.removeItem(at: url)
        } else {
            let attrs = try? fileManager.attributesOfItem(atPath: url.path)
            let size = (attrs?[.size] as? Int64) ?? 0
            if size > 0, let handle = try? FileHandle(forWritingTo: url) {
                let zeroChunk = Data(count: 65536)
                var remaining = size
                try? handle.seek(toOffset: 0)
                while remaining > 0 {
                    let toWrite = Int(min(Int64(zeroChunk.count), remaining))
                    handle.write(toWrite == zeroChunk.count ? zeroChunk : zeroChunk.prefix(toWrite))
                    remaining -= Int64(toWrite)
                }
                handle.synchronizeFile()
                try? handle.close()
            }
            try fileManager.removeItem(at: url)
        }
    }
}
