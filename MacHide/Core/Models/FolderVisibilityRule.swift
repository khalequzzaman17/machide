import Foundation

/// A persistent visibility rule that applies to existing and future items in a folder.
public struct FolderVisibilityRule: Identifiable, Codable, Equatable, Sendable {
    public enum TargetKind: String, Codable, CaseIterable, Sendable {
        case filesOnly = "Files Only"
        case foldersOnly = "Folders Only"
        case allItems = "All Items"
    }

    public let id: UUID
    public let directoryPath: String
    public let targetKind: TargetKind
    public let hide: Bool
    public let recursive: Bool
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        directoryPath: String,
        targetKind: TargetKind,
        hide: Bool,
        recursive: Bool,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.directoryPath = directoryPath
        self.targetKind = targetKind
        self.hide = hide
        self.recursive = recursive
        self.createdAt = createdAt
    }

    public var summary: String {
        let action = hide ? "Hide" : "Show"
        let scope = recursive ? " (Recursive)" : ""
        return "\(action) \(targetKind.rawValue)\(scope)"
    }
}
