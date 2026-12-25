import Foundation

/// Aggregated statistics for a scanned directory.
public struct ScanSummary: Equatable, Sendable {
    public let directoryURL: URL
    public let totalItems: Int
    public let hiddenFilesCount: Int
    public let hiddenFoldersCount: Int
    public let visibleFilesCount: Int
    public let visibleFoldersCount: Int
    public let dotPrefixedCount: Int
    public let bsdFlagHiddenCount: Int
    public let symlinksCount: Int
    public let scannedAt: Date

    public init(
        directoryURL: URL,
        totalItems: Int = 0,
        hiddenFilesCount: Int = 0,
        hiddenFoldersCount: Int = 0,
        visibleFilesCount: Int = 0,
        visibleFoldersCount: Int = 0,
        dotPrefixedCount: Int = 0,
        bsdFlagHiddenCount: Int = 0,
        symlinksCount: Int = 0,
        scannedAt: Date = Date()
    ) {
        self.directoryURL = directoryURL
        self.totalItems = totalItems
        self.hiddenFilesCount = hiddenFilesCount
        self.hiddenFoldersCount = hiddenFoldersCount
        self.visibleFilesCount = visibleFilesCount
        self.visibleFoldersCount = visibleFoldersCount
        self.dotPrefixedCount = dotPrefixedCount
        self.bsdFlagHiddenCount = bsdFlagHiddenCount
        self.symlinksCount = symlinksCount
        self.scannedAt = scannedAt
    }

    public static func from(items: [FileItem], directoryURL: URL) -> ScanSummary {
        var hiddenFiles = 0
        var hiddenFolders = 0
        var visibleFiles = 0
        var visibleFolders = 0
        var dotPrefixed = 0
        var bsdFlag = 0
        var symlinks = 0

        for item in items {
            if item.isSymbolicLink {
                symlinks += 1
            }
            if item.visibilityStatus.isDotPrefixed {
                dotPrefixed += 1
            }
            if item.visibilityStatus.hasBSDFlag {
                bsdFlag += 1
            }

            if item.isFolder {
                if item.isHidden {
                    hiddenFolders += 1
                } else {
                    visibleFolders += 1
                }
            } else {
                if item.isHidden {
                    hiddenFiles += 1
                } else {
                    visibleFiles += 1
                }
            }
        }

        return ScanSummary(
            directoryURL: directoryURL,
            totalItems: items.count,
            hiddenFilesCount: hiddenFiles,
            hiddenFoldersCount: hiddenFolders,
            visibleFilesCount: visibleFiles,
            visibleFoldersCount: visibleFolders,
            dotPrefixedCount: dotPrefixed,
            bsdFlagHiddenCount: bsdFlag,
            symlinksCount: symlinks,
            scannedAt: Date()
        )
    }
}
