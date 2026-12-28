import Foundation

/// Categories for system, developer, and package-manager junk caches.
public enum JunkCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case userCaches = "User Caches"
    case userLogs = "Logs & Crash Reports"
    case developerCaches = "Xcode & Dev Caches"
    case packageCaches = "Package Manager Caches"
    case trash = "Trash"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .userCaches:
            return "internaldrive.fill"
        case .userLogs:
            return "doc.text.fill"
        case .developerCaches:
            return "hammer.fill"
        case .packageCaches:
            return "shippingbox.fill"
        case .trash:
            return "trash.fill"
        }
    }
}

/// A cleanable cache, log, or temporary artifact.
public struct JunkItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let url: URL
    public let name: String
    public let category: JunkCategory
    public let size: Int64
    public var isSelected: Bool

    public init(
        id: UUID = UUID(),
        url: URL,
        name: String? = nil,
        category: JunkCategory,
        size: Int64,
        isSelected: Bool = true
    ) {
        self.id = id
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.category = category
        self.size = size
        self.isSelected = isSelected
    }
}

/// A large file or old installer archive discovered in a user directory.
public struct LargeFileItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let url: URL
    public let name: String
    public let size: Int64
    public let modificationDate: Date?
    public let isInstallerArchive: Bool
    public var isSelected: Bool

    public init(
        id: UUID = UUID(),
        url: URL,
        name: String? = nil,
        size: Int64,
        modificationDate: Date? = nil,
        isInstallerArchive: Bool,
        isSelected: Bool = false
    ) {
        self.id = id
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.size = size
        self.modificationDate = modificationDate
        self.isInstallerArchive = isInstallerArchive
        self.isSelected = isSelected
    }
}

/// Categories of macOS system/user plugins (Audio, PreferencePanes, QuickLook).
public enum SystemPluginCategory: String, CaseIterable, Identifiable, Sendable {
    case audio = "Audio Plug-Ins"
    case preferencePanes = "Preference Panes"
    case quickLook = "QuickLook Plug-Ins"

    public var id: String { rawValue }
}

/// A discovered macOS plugin bundle.
public struct SystemPluginItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let category: SystemPluginCategory
    public let size: Int64
    public let requiresElevatedPermissions: Bool

    public init(
        id: String? = nil,
        url: URL,
        name: String? = nil,
        category: SystemPluginCategory,
        size: Int64,
        requiresElevatedPermissions: Bool
    ) {
        self.id = id ?? url.standardizedFileURL.path
        self.url = url
        self.name = name ?? url.deletingPathExtension().lastPathComponent
        self.category = category
        self.size = size
        self.requiresElevatedPermissions = requiresElevatedPermissions
    }
}
