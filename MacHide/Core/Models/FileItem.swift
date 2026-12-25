import Foundation

/// Represents a scanned file, folder, or symbolic link in MacHide.
public struct FileItem: Identifiable, Hashable, Sendable {
    public enum ItemType: String, Codable, CaseIterable, Hashable, Sendable {
        case file = "File"
        case folder = "Folder"
        case symlink = "Symbolic Link"
    }

    public var id: String { url.path }
    public let url: URL
    public let name: String
    public let itemType: ItemType
    public let size: Int64
    public let modificationDate: Date?
    public let visibilityStatus: VisibilityStatus
    public let isSymbolicLink: Bool
    public let isProtectedLocation: Bool
    public let isSystemManaged: Bool

    public init(
        url: URL,
        name: String? = nil,
        itemType: ItemType,
        size: Int64,
        modificationDate: Date?,
        visibilityStatus: VisibilityStatus,
        isSymbolicLink: Bool = false,
        isProtectedLocation: Bool = false,
        isSystemManaged: Bool = false
    ) {
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.itemType = itemType
        self.size = size
        self.modificationDate = modificationDate
        self.visibilityStatus = visibilityStatus
        self.isSymbolicLink = isSymbolicLink
        self.isProtectedLocation = isProtectedLocation
        self.isSystemManaged = isSystemManaged
    }

    public var parentPath: String {
        url.deletingLastPathComponent().path
    }

    public var fileExtension: String {
        guard itemType == .file else { return "" }
        return url.pathExtension.lowercased()
    }

    public var isHidden: Bool {
        visibilityStatus.isHidden
    }

    public var isFolder: Bool {
        itemType == .folder
    }

    public var formattedSize: String {
        if itemType == .folder {
            return "—"
        }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    public var formattedDate: String {
        guard let modificationDate else { return "—" }
        return Self.dateFormatter.string(from: modificationDate)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()
}
