import Foundation

public enum DirectoryScannerError: LocalizedError {
    case directoryNotFound(String)
    case unreadableDirectory(String, String)

    public var errorDescription: String? {
        switch self {
        case .directoryNotFound(let path):
            return "Directory not found: \(path)"
        case .unreadableDirectory(let path, let reason):
            return "Cannot read directory '\(path)': \(reason)"
        }
    }
}

/// Scans local directories to produce `FileItem` models with accurate visibility & safety metadata.
public final class DirectoryScannerService: @unchecked Sendable {
    private let itemVisibilityService: ItemVisibilityService
    private let safetyGuard: SafetyGuardService

    public init(
        itemVisibilityService: ItemVisibilityService = ItemVisibilityService(),
        safetyGuard: SafetyGuardService = SafetyGuardService()
    ) {
        self.itemVisibilityService = itemVisibilityService
        self.safetyGuard = safetyGuard
    }

    public func scanDirectory(
        at directoryURL: URL,
        recursive: Bool = false,
        followSymlinks: Bool = false,
        protectedDirectories: [String] = AppSettings.defaultProtectedDirectories
    ) throws -> [FileItem] {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directoryURL.path, isDirectory: &isDir), isDir.boolValue else {
            throw DirectoryScannerError.directoryNotFound(directoryURL.path)
        }

        var items: [FileItem] = []
        try collectItems(
            in: directoryURL,
            recursive: recursive,
            followSymlinks: followSymlinks,
            protectedDirectories: protectedDirectories,
            into: &items
        )

        return items.sorted { lhs, rhs in
            if lhs.isFolder != rhs.isFolder {
                return lhs.isFolder && !rhs.isFolder
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private func collectItems(
        in directoryURL: URL,
        recursive: Bool,
        followSymlinks: Bool,
        protectedDirectories: [String],
        into items: inout [FileItem]
    ) throws {
        let fm = FileManager.default
        let resourceKeys: [URLResourceKey] = [
            .nameKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .contentModificationDateKey
        ]

        let contents: [URL]
        do {
            contents = try fm.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: resourceKeys,
                options: []
            )
        } catch {
            throw DirectoryScannerError.unreadableDirectory(directoryURL.path, error.localizedDescription)
        }

        for url in contents {
            let values = try? url.resourceValues(forKeys: Set(resourceKeys))
            let isSymlink = safetyGuard.isSymbolicLink(url) || (values?.isSymbolicLink ?? false)
            let isDirectory = values?.isDirectory ?? false

            let itemType: FileItem.ItemType
            if isSymlink {
                itemType = .symlink
            } else if isDirectory {
                itemType = .folder
            } else {
                itemType = .file
            }

            let size = Int64(values?.fileSize ?? 0)
            let modDate = values?.contentModificationDate
            let status = itemVisibilityService.visibilityStatus(for: url)
            let isProtected = safetyGuard.isProtectedLocation(url, protectedDirectories: protectedDirectories)
            let isSystemManaged = safetyGuard.isSystemManagedItem(url)

            let item = FileItem(
                url: url,
                name: url.lastPathComponent,
                itemType: itemType,
                size: size,
                modificationDate: modDate,
                visibilityStatus: status,
                isSymbolicLink: isSymlink,
                isProtectedLocation: isProtected,
                isSystemManaged: isSystemManaged
            )
            items.append(item)

            if recursive && isDirectory && (!isSymlink || followSymlinks) {
                // Skip unreadable subdirectories gracefully during recursive scans
                try? collectItems(
                    in: url,
                    recursive: true,
                    followSymlinks: followSymlinks,
                    protectedDirectories: protectedDirectories,
                    into: &items
                )
            }
        }
    }
}
