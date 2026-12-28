import Foundation

/// Categories of macOS application artifacts discovered during uninstallation scanning.
public enum AppLeftoverCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case applicationBundle = "Application"
    case applicationSupport = "Application Support"
    case containers = "Containers & Sandboxes"
    case preferences = "Preferences"
    case caches = "Caches & Storage"
    case savedState = "Saved State & WebKit"
    case logs = "Logs & Crash Reports"
    case launchItems = "Launch Agents & Daemons"
    case scriptsAndCookies = "Scripts & Cookies"
    case receipts = "Installer Receipts"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .applicationBundle:
            return "app.fill"
        case .applicationSupport:
            return "folder.fill.badge.gearshape"
        case .containers:
            return "shippingbox.fill"
        case .preferences:
            return "slider.horizontal.3"
        case .caches:
            return "internaldrive.fill"
        case .savedState:
            return "clock.arrow.2.circlepath"
        case .logs:
            return "doc.text.fill"
        case .launchItems:
            return "bolt.circle.fill"
        case .scriptsAndCookies:
            return "curlybraces"
        case .receipts:
            return "doc.badge.gearshape.fill"
        }
    }
}

/// A single file or directory associated with an installed macOS application.
public struct AppAssociatedItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let url: URL
    public let name: String
    public let category: AppLeftoverCategory
    public let size: Int64
    public var isSelected: Bool
    public let requiresElevatedPermissions: Bool

    public init(
        id: UUID = UUID(),
        url: URL,
        name: String? = nil,
        category: AppLeftoverCategory,
        size: Int64,
        isSelected: Bool = true,
        requiresElevatedPermissions: Bool = false
    ) {
        self.id = id
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.category = category
        self.size = size
        self.isSelected = isSelected
        self.requiresElevatedPermissions = requiresElevatedPermissions
    }
}

/// Mach-O CPU architecture classification for an installed macOS app.
public enum AppArchitecture: String, Codable, Sendable {
    case appleSilicon = "Apple Silicon"
    case universal = "Universal"
    case intel = "Intel (Rosetta)"
    case unknown = "Unknown"
}

/// Code-signing classification for an installed macOS app.
public enum AppSigningStatus: String, Codable, Sendable {
    case appleSystem = "Apple System"
    case appStore = "App Store"
    case developerID = "Developer ID"
    case adHoc = "Ad-hoc Signed"
    case unsigned = "Unsigned"
    case unknown = "Unknown"
}

/// Metadata and discovered leftovers for an installed macOS `.app` bundle.
public struct InstalledAppInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let bundleIdentifier: String?
    public let version: String
    public let bundleURL: URL
    public let bundleSize: Int64
    public let lastUsedDate: Date?
    public let architecture: AppArchitecture
    public var signingStatus: AppSigningStatus
    public var signingAuthority: String?
    public var hasQuarantineAttribute: Bool
    public var homebrewCaskName: String?
    public let isSystemApp: Bool
    public var isRunning: Bool
    public var associatedItems: [AppAssociatedItem]
    public var hasScannedLeftovers: Bool

    public var isUnused90Days: Bool {
        guard let lastUsedDate else { return false }
        return Date().timeIntervalSince(lastUsedDate) > (90 * 24 * 60 * 60)
    }

    public var totalLeftoversSize: Int64 {
        associatedItems
            .filter { $0.category != .applicationBundle }
            .reduce(0) { $0 + $1.size }
    }

    public var totalSize: Int64 {
        let hasBundleInList = associatedItems.contains { $0.category == .applicationBundle }
        return hasBundleInList
            ? associatedItems.reduce(0) { $0 + $1.size }
            : bundleSize + totalLeftoversSize
    }

    public var selectedRemovalSize: Int64 {
        associatedItems
            .filter(\.isSelected)
            .reduce(0) { $0 + $1.size }
    }

    public init(
        id: String? = nil,
        name: String,
        bundleIdentifier: String?,
        version: String,
        bundleURL: URL,
        bundleSize: Int64,
        lastUsedDate: Date? = nil,
        architecture: AppArchitecture = .unknown,
        signingStatus: AppSigningStatus = .unknown,
        signingAuthority: String? = nil,
        hasQuarantineAttribute: Bool = false,
        homebrewCaskName: String? = nil,
        isSystemApp: Bool,
        isRunning: Bool,
        associatedItems: [AppAssociatedItem] = [],
        hasScannedLeftovers: Bool = false
    ) {
        self.id = id ?? bundleURL.standardizedFileURL.path
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.bundleURL = bundleURL
        self.bundleSize = bundleSize
        self.lastUsedDate = lastUsedDate
        self.architecture = architecture
        self.signingStatus = signingStatus
        self.signingAuthority = signingAuthority
        self.hasQuarantineAttribute = hasQuarantineAttribute
        self.homebrewCaskName = homebrewCaskName
        self.isSystemApp = isSystemApp
        self.isRunning = isRunning
        self.associatedItems = associatedItems
        self.hasScannedLeftovers = hasScannedLeftovers
    }
}

/// Sort order for installed applications in App Uninstaller.
public enum AppSortOrder: String, CaseIterable, Identifiable, Sendable {
    case name = "Name"
    case size = "Largest Size"
    case lastUsed = "Last Used"

    public var id: String { rawValue }
}

/// Filter mode for installed applications in App Uninstaller.
public enum AppFilterMode: String, CaseIterable, Identifiable, Sendable {
    case all = "All Apps"
    case running = "Running"
    case large = "Large (500 MB+)"
    case unused = "Unused (90d+)"
    case intelOnly = "Intel / Rosetta"

    public var id: String { rawValue }
}

/// Orphaned leftover file/folder belonging to an app that is no longer installed.
public struct OrphanedLeftoverItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let url: URL
    public let name: String
    public let inferredBundleID: String
    public let category: AppLeftoverCategory
    public let size: Int64
    public var isSelected: Bool

    public init(
        id: UUID = UUID(),
        url: URL,
        name: String? = nil,
        inferredBundleID: String,
        category: AppLeftoverCategory,
        size: Int64,
        isSelected: Bool = true
    ) {
        self.id = id
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.inferredBundleID = inferredBundleID
        self.category = category
        self.size = size
        self.isSelected = isSelected
    }
}

/// Summary of an uninstall or reset operation.
public struct AppUninstallResult: Sendable {
    public let appName: String
    public let trashedPaths: [String]
    public let failures: [(path: String, reason: String)]
    public let bytesFreed: Int64
    public let terminatedRunningApp: Bool

    public var outcome: ActivityRecord.OperationOutcome {
        if failures.isEmpty {
            return .succeeded
        } else if trashedPaths.isEmpty {
            return .failed
        } else {
            return .partialFailure
        }
    }

    public init(
        appName: String,
        trashedPaths: [String],
        failures: [(path: String, reason: String)],
        bytesFreed: Int64,
        terminatedRunningApp: Bool
    ) {
        self.appName = appName
        self.trashedPaths = trashedPaths
        self.failures = failures
        self.bytesFreed = bytesFreed
        self.terminatedRunningApp = terminatedRunningApp
    }
}
