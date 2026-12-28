import Foundation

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

        // 2. Xcode DerivedData & Archives/DeviceSupport caches
        let derivedData = userLib.appendingPathComponent("Developer/Xcode/DerivedData")
        scanChildren(of: derivedData, category: .developerCaches)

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
}
