import Foundation

/// User-configurable preferences for MacHide.
public struct AppSettings: Codable, Equatable, Sendable {
    public var defaultScanDirectoryPath: String
    public var confirmBeforeBulkOperations: Bool
    public var allowRecursiveOperationsByDefault: Bool
    public var followSymbolicLinksRecursively: Bool
    public var protectedDirectories: [String]
    public var autoRefreshFinderOnGlobalChange: Bool
    public var autoArrangeFinderIconsByName: Bool
    public var launchAtLogin: Bool
    public var enableGlobalHotkey: Bool
    public var maxHistoryEntries: Int
    public var autoCleanOldTrashDays: Int
    public var autoCleanOldInstallersDays: Int
    public var enableStorageAlerts: Bool
    public var lowDiskAlertThresholdGB: Int
    public var largeTrashAlertThresholdGB: Int
    public var totalBytesFreed: Int64

    public static var defaultProtectedDirectories: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "/System",
            "/Library",
            "/usr",
            "/bin",
            "/sbin",
            "/private",
            "/dev",
            "/var",
            "/cores",
            "/Applications",
            "\(home)/Library",
            "\(home)/.ssh",
            "\(home)/.gnupg"
        ]
    }

    public static var `default`: AppSettings {
        AppSettings(
            defaultScanDirectoryPath: FileManager.default.homeDirectoryForCurrentUser.path,
            confirmBeforeBulkOperations: true,
            allowRecursiveOperationsByDefault: false,
            followSymbolicLinksRecursively: false,
            protectedDirectories: defaultProtectedDirectories,
            autoRefreshFinderOnGlobalChange: true,
            autoArrangeFinderIconsByName: true,
            launchAtLogin: false,
            enableGlobalHotkey: true,
            maxHistoryEntries: 500,
            autoCleanOldTrashDays: 0,
            autoCleanOldInstallersDays: 0,
            enableStorageAlerts: true,
            lowDiskAlertThresholdGB: 10,
            largeTrashAlertThresholdGB: 5,
            totalBytesFreed: 0
        )
    }

    public init(
        defaultScanDirectoryPath: String,
        confirmBeforeBulkOperations: Bool,
        allowRecursiveOperationsByDefault: Bool,
        followSymbolicLinksRecursively: Bool,
        protectedDirectories: [String],
        autoRefreshFinderOnGlobalChange: Bool,
        autoArrangeFinderIconsByName: Bool = true,
        launchAtLogin: Bool,
        enableGlobalHotkey: Bool = true,
        maxHistoryEntries: Int,
        autoCleanOldTrashDays: Int = 0,
        autoCleanOldInstallersDays: Int = 0,
        enableStorageAlerts: Bool = true,
        lowDiskAlertThresholdGB: Int = 10,
        largeTrashAlertThresholdGB: Int = 5,
        totalBytesFreed: Int64 = 0
    ) {
        self.defaultScanDirectoryPath = defaultScanDirectoryPath
        self.confirmBeforeBulkOperations = confirmBeforeBulkOperations
        self.allowRecursiveOperationsByDefault = allowRecursiveOperationsByDefault
        self.followSymbolicLinksRecursively = followSymbolicLinksRecursively
        self.protectedDirectories = protectedDirectories
        self.autoRefreshFinderOnGlobalChange = autoRefreshFinderOnGlobalChange
        self.autoArrangeFinderIconsByName = autoArrangeFinderIconsByName
        self.launchAtLogin = launchAtLogin
        self.enableGlobalHotkey = enableGlobalHotkey
        self.maxHistoryEntries = maxHistoryEntries
        self.autoCleanOldTrashDays = autoCleanOldTrashDays
        self.autoCleanOldInstallersDays = autoCleanOldInstallersDays
        self.enableStorageAlerts = enableStorageAlerts
        self.lowDiskAlertThresholdGB = lowDiskAlertThresholdGB
        self.largeTrashAlertThresholdGB = largeTrashAlertThresholdGB
        self.totalBytesFreed = totalBytesFreed
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings.default
        defaultScanDirectoryPath = try container.decodeIfPresent(String.self, forKey: .defaultScanDirectoryPath) ?? defaults.defaultScanDirectoryPath
        confirmBeforeBulkOperations = try container.decodeIfPresent(Bool.self, forKey: .confirmBeforeBulkOperations) ?? defaults.confirmBeforeBulkOperations
        allowRecursiveOperationsByDefault = try container.decodeIfPresent(Bool.self, forKey: .allowRecursiveOperationsByDefault) ?? defaults.allowRecursiveOperationsByDefault
        followSymbolicLinksRecursively = try container.decodeIfPresent(Bool.self, forKey: .followSymbolicLinksRecursively) ?? defaults.followSymbolicLinksRecursively
        protectedDirectories = try container.decodeIfPresent([String].self, forKey: .protectedDirectories) ?? defaults.protectedDirectories
        autoRefreshFinderOnGlobalChange = try container.decodeIfPresent(Bool.self, forKey: .autoRefreshFinderOnGlobalChange) ?? defaults.autoRefreshFinderOnGlobalChange
        autoArrangeFinderIconsByName = try container.decodeIfPresent(Bool.self, forKey: .autoArrangeFinderIconsByName) ?? defaults.autoArrangeFinderIconsByName
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? defaults.launchAtLogin
        enableGlobalHotkey = try container.decodeIfPresent(Bool.self, forKey: .enableGlobalHotkey) ?? defaults.enableGlobalHotkey
        maxHistoryEntries = try container.decodeIfPresent(Int.self, forKey: .maxHistoryEntries) ?? defaults.maxHistoryEntries
        autoCleanOldTrashDays = try container.decodeIfPresent(Int.self, forKey: .autoCleanOldTrashDays) ?? defaults.autoCleanOldTrashDays
        autoCleanOldInstallersDays = try container.decodeIfPresent(Int.self, forKey: .autoCleanOldInstallersDays) ?? defaults.autoCleanOldInstallersDays
        enableStorageAlerts = try container.decodeIfPresent(Bool.self, forKey: .enableStorageAlerts) ?? defaults.enableStorageAlerts
        lowDiskAlertThresholdGB = try container.decodeIfPresent(Int.self, forKey: .lowDiskAlertThresholdGB) ?? defaults.lowDiskAlertThresholdGB
        largeTrashAlertThresholdGB = try container.decodeIfPresent(Int.self, forKey: .largeTrashAlertThresholdGB) ?? defaults.largeTrashAlertThresholdGB
        totalBytesFreed = try container.decodeIfPresent(Int64.self, forKey: .totalBytesFreed) ?? defaults.totalBytesFreed
    }
}

/// Primary sidebar navigation destinations.
public enum SidebarItem: String, CaseIterable, Identifiable, Hashable, Sendable {
    case dashboard = "Dashboard"
    case fileExplorer = "File Explorer"
    case hiddenItems = "Hidden Items"
    case bulkOperations = "Bulk Operations"
    case appUninstaller = "App Uninstaller"
    case junkCleaner = "Junk & Space"
    case backgroundAgents = "Background Agents"
    case systemTweaks = "System Tweaks & AI"
    case maintenance = "Maintenance & Tools"
    case activityHistory = "Activity History"
    case settings = "Settings"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .dashboard:
            return "square.grid.2x2.fill"
        case .fileExplorer:
            return "folder.fill"
        case .hiddenItems:
            return "eye.slash.fill"
        case .bulkOperations:
            return "slider.horizontal.3"
        case .appUninstaller:
            return "trash.slash.fill"
        case .junkCleaner:
            return "sparkles"
        case .backgroundAgents:
            return "cpu.fill"
        case .systemTweaks:
            return "brain.head.profile"
        case .maintenance:
            return "wrench.and.screwdriver.fill"
        case .activityHistory:
            return "clock.arrow.circlepath"
        case .settings:
            return "gearshape.fill"
        }
    }
}
