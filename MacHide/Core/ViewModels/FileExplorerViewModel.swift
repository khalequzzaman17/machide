import Foundation

/// Filter options for the File Explorer and Hidden Items views.
public enum FileFilterOption: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case files = "Files"
    case folders = "Folders"
    case hidden = "Hidden"
    case visible = "Visible"

    public var id: String { rawValue }
}

/// ViewModel for browsing, searching, filtering, and multi-selecting items in File Explorer.
@MainActor
public final class FileExplorerViewModel: ObservableObject {
    @Published public var searchText: String = ""
    @Published public var filterOption: FileFilterOption = .all
    @Published public var selectedItemIDs: Set<String> = []
    @Published public var applyRecursively: Bool = false
    @Published public var isDropTargeted: Bool = false

    public init() {}

    public func filteredItems(from items: [FileItem]) -> [FileItem] {
        items.filter { item in
            let matchesSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || item.name.localizedCaseInsensitiveContains(searchText)
                || item.parentPath.localizedCaseInsensitiveContains(searchText)

            guard matchesSearch else { return false }

            switch filterOption {
            case .all:
                return true
            case .files:
                return item.itemType == .file
            case .folders:
                return item.itemType == .folder
            case .hidden:
                return item.isHidden
            case .visible:
                return !item.isHidden
            }
        }
    }

    public func selectedItems(from items: [FileItem]) -> [FileItem] {
        items.filter { selectedItemIDs.contains($0.id) }
    }

    public func selectAll(_ items: [FileItem]) {
        selectedItemIDs = Set(items.map(\.id))
    }

    public func deselectAll() {
        selectedItemIDs.removeAll()
    }

    public func toggleSelection(for item: FileItem) {
        if selectedItemIDs.contains(item.id) {
            selectedItemIDs.remove(item.id)
        } else {
            selectedItemIDs.insert(item.id)
        }
    }

    public func selectByExtension(_ ext: String, in items: [FileItem]) {
        let normalized = ext.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased()
        guard !normalized.isEmpty else { return }
        let matching = items.filter { $0.fileExtension == normalized }
        selectedItemIDs = Set(matching.map(\.id))
    }
}
