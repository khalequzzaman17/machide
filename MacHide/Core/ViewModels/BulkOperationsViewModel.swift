import Foundation

/// ViewModel for selective bulk visibility operations by file type, folder scope, or dropped URLs.
@MainActor
public final class BulkOperationsViewModel: ObservableObject {
    public enum TargetScope: String, CaseIterable, Identifiable, Sendable {
        case allItems = "All Items"
        case filesOnly = "Files Only"
        case foldersOnly = "Folders Only"
        case specificExtensions = "Selected File Types"

        public var id: String { rawValue }
    }

    @Published public var targetScope: TargetScope = .allItems
    @Published public var extensionFilterText: String = ""
    @Published public var recursive: Bool = false
    @Published public var customDroppedURLs: [URL] = []
    @Published public var isDropTargeted: Bool = false

    public init() {}

    public func parsedExtensions() -> Set<String> {
        let parts = extensionFilterText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ". \t\n")).lowercased() }
            .filter { !$0.isEmpty }
        return Set(parts)
    }

    public func availableExtensions(in items: [FileItem]) -> [String] {
        let exts = Set(items.compactMap { item -> String? in
            let ext = item.fileExtension
            return ext.isEmpty ? nil : ext
        })
        return exts.sorted()
    }

    public func matchingItems(in items: [FileItem]) -> [FileItem] {
        switch targetScope {
        case .allItems:
            return items
        case .filesOnly:
            return items.filter { $0.itemType == .file }
        case .foldersOnly:
            return items.filter { $0.itemType == .folder }
        case .specificExtensions:
            let exts = parsedExtensions()
            guard !exts.isEmpty else { return [] }
            return items.filter { $0.itemType == .file && exts.contains($0.fileExtension) }
        }
    }

    public func addDroppedURLs(_ urls: [URL]) {
        for url in urls {
            if !customDroppedURLs.contains(url) {
                customDroppedURLs.append(url)
            }
        }
    }

    public func clearDroppedURLs() {
        customDroppedURLs.removeAll()
    }
}
