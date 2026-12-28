import Foundation

/// Represents a single file inside a duplicate group.
public struct DuplicateFileEntry: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let url: URL
    public let name: String
    public let size: Int64
    public let modificationDate: Date?
    public var isSelected: Bool

    public init(
        id: UUID = UUID(),
        url: URL,
        name: String? = nil,
        size: Int64,
        modificationDate: Date? = nil,
        isSelected: Bool
    ) {
        self.id = id
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.size = size
        self.modificationDate = modificationDate
        self.isSelected = isSelected
    }
}

/// Group of byte-identical files sharing the same SHA-256 digest.
public struct DuplicateGroup: Identifiable, Hashable, Sendable {
    public let id: String
    public let sha256: String
    public let fileSize: Int64
    public var files: [DuplicateFileEntry]

    public var potentialSavings: Int64 {
        files.filter(\.isSelected).reduce(0) { $0 + $1.size }
    }

    public init(sha256: String, fileSize: Int64, files: [DuplicateFileEntry]) {
        self.id = sha256
        self.sha256 = sha256
        self.fileSize = fileSize
        self.files = files
    }
}

/// Supported browser and editor hosts for extension discovery.
public enum ExtensionHost: String, CaseIterable, Identifiable, Sendable {
    case chrome = "Google Chrome"
    case arc = "Arc"
    case brave = "Brave"
    case edge = "Microsoft Edge"
    case vscode = "VS Code"
    case cursor = "Cursor"

    public var id: String { rawValue }
}

/// An installed browser or editor extension discovered on disk.
public struct BrowserExtensionItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let host: ExtensionHost
    public let name: String
    public let version: String
    public let url: URL
    public let size: Int64

    public init(
        id: String? = nil,
        host: ExtensionHost,
        name: String,
        version: String,
        url: URL,
        size: Int64
    ) {
        self.id = id ?? url.standardizedFileURL.path
        self.host = host
        self.name = name
        self.version = version
        self.url = url
        self.size = size
    }
}

/// Lightweight running application summary for Menu Bar health monitor.
public struct RunningAppProcess: Identifiable, Hashable, Sendable {
    public let id: Int32
    public let name: String
    public let bundleIdentifier: String?

    public init(pid: Int32, name: String, bundleIdentifier: String?) {
        self.id = pid
        self.name = name
        self.bundleIdentifier = bundleIdentifier
    }
}

/// Live Mac storage, memory, and running-apps snapshot.
public struct SystemHealthSnapshot: Sendable {
    public let diskFreeBytes: Int64
    public let diskTotalBytes: Int64
    public let memoryUsedBytes: UInt64
    public let memoryTotalBytes: UInt64
    public let memoryActiveBytes: UInt64
    public let memoryWiredBytes: UInt64
    public let memoryCompressedBytes: UInt64
    public let memoryFreeBytes: UInt64
    public let cpuLoad1Min: Double
    public let uptimeSeconds: TimeInterval
    public let runningApps: [RunningAppProcess]

    public init(
        diskFreeBytes: Int64,
        diskTotalBytes: Int64,
        memoryUsedBytes: UInt64,
        memoryTotalBytes: UInt64,
        memoryActiveBytes: UInt64 = 0,
        memoryWiredBytes: UInt64 = 0,
        memoryCompressedBytes: UInt64 = 0,
        memoryFreeBytes: UInt64 = 0,
        cpuLoad1Min: Double = 0,
        uptimeSeconds: TimeInterval = 0,
        runningApps: [RunningAppProcess]
    ) {
        self.diskFreeBytes = diskFreeBytes
        self.diskTotalBytes = diskTotalBytes
        self.memoryUsedBytes = memoryUsedBytes
        self.memoryTotalBytes = memoryTotalBytes
        self.memoryActiveBytes = memoryActiveBytes
        self.memoryWiredBytes = memoryWiredBytes
        self.memoryCompressedBytes = memoryCompressedBytes
        self.memoryFreeBytes = memoryFreeBytes
        self.cpuLoad1Min = cpuLoad1Min
        self.uptimeSeconds = uptimeSeconds
        self.runningApps = runningApps
    }
}

/// Supported one-click macOS maintenance tasks.
public enum MaintenanceTaskKind: String, CaseIterable, Identifiable, Sendable {
    case flushDNS = "Flush DNS Cache"
    case rebuildLaunchServices = "Rebuild LaunchServices"
    case resetIconCache = "Reset Icon Services Cache"
    case reindexSpotlight = "Reindex Spotlight"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .flushDNS:
            return "Clears macOS DNS resolver cache (dscacheutil + mDNSResponder)."
        case .rebuildLaunchServices:
            return "Fixes duplicate or stale apps in Finder's 'Open With' menu."
        case .resetIconCache:
            return "Clears corrupted Finder & Dock icon caches (requires admin)."
        case .reindexSpotlight:
            return "Rebuilds Spotlight search index on '/' (requires admin)."
        }
    }

    public var systemImage: String {
        switch self {
        case .flushDNS:
            return "network"
        case .rebuildLaunchServices:
            return "arrow.triangle.2.circlepath"
        case .resetIconCache:
            return "app.badge"
        case .reindexSpotlight:
            return "magnifyingglass.circle"
        }
    }
}

/// Top-level child item in a Space Lens directory breakdown.
public struct SpaceLensEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let size: Int64
    public let shareOfParent: Double
    public let isDirectory: Bool

    public init(url: URL, size: Int64, shareOfParent: Double, isDirectory: Bool) {
        self.id = url.standardizedFileURL.path
        self.url = url
        self.name = url.lastPathComponent
        self.size = size
        self.shareOfParent = shareOfParent
        self.isDirectory = isDirectory
    }
}

/// Unified Smart Scan report combining Junk, Orphaned Leftovers, and Old Installers.
public struct SmartScanReport: Sendable {
    public let junkItems: [JunkItem]
    public let orphanedLeftovers: [OrphanedLeftoverItem]
    public let oldInstallers: [LargeFileItem]
    public let scannedAt: Date

    public var junkBytes: Int64 {
        junkItems.filter(\.isSelected).reduce(0) { $0 + $1.size }
    }

    public var orphanedBytes: Int64 {
        orphanedLeftovers.reduce(0) { $0 + $1.size }
    }

    public var installersBytes: Int64 {
        oldInstallers.reduce(0) { $0 + $1.size }
    }

    public var totalReclaimableBytes: Int64 {
        junkBytes + orphanedBytes + installersBytes
    }

    public init(
        junkItems: [JunkItem],
        orphanedLeftovers: [OrphanedLeftoverItem],
        oldInstallers: [LargeFileItem],
        scannedAt: Date = Date()
    ) {
        self.junkItems = junkItems
        self.orphanedLeftovers = orphanedLeftovers
        self.oldInstallers = oldInstallers
        self.scannedAt = scannedAt
    }
}

/// An installed Homebrew formula or cask package.
public struct HomebrewPackageItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let installedVersion: String
    public let latestVersion: String?
    public let isCask: Bool
    public let isOutdated: Bool

    public init(
        name: String,
        installedVersion: String,
        latestVersion: String? = nil,
        isCask: Bool,
        isOutdated: Bool
    ) {
        self.id = "\(isCask ? "cask" : "formula"):\(name)"
        self.name = name
        self.installedVersion = installedVersion
        self.latestVersion = latestVersion
        self.isCask = isCask
        self.isOutdated = isOutdated
    }
}

/// Battery health snapshot from macOS IOKit (`AppleSmartBattery`).
public struct BatteryHealthInfo: Sendable {
    public let cycleCount: Int
    public let maxCapacityPercent: Int
    public let currentChargePercent: Int
    public let isCharging: Bool
    public let condition: String

    public init(
        cycleCount: Int,
        maxCapacityPercent: Int,
        currentChargePercent: Int,
        isCharging: Bool,
        condition: String
    ) {
        self.cycleCount = cycleCount
        self.maxCapacityPercent = maxCapacityPercent
        self.currentChargePercent = currentChargePercent
        self.isCharging = isCharging
        self.condition = condition
    }
}
