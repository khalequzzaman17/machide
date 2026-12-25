import Foundation

public struct UndoResult: Sendable {
    public let restoredCount: Int
    public let failures: [(path: String, reason: String)]

    public var succeeded: Bool {
        failures.isEmpty
    }
}

/// Persists operation history and executes reversible Undo operations.
public final class ActivityHistoryService: @unchecked Sendable {
    private let storageURL: URL
    private let itemVisibilityService: ItemVisibilityService
    private let finderVisibilityService: FinderVisibilityService

    public init(
        storageURL: URL? = nil,
        itemVisibilityService: ItemVisibilityService = ItemVisibilityService(),
        finderVisibilityService: FinderVisibilityService = FinderVisibilityService()
    ) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let dir = appSupport.appendingPathComponent("MacHide", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.storageURL = dir.appendingPathComponent("activity_history.json")
        }
        self.itemVisibilityService = itemVisibilityService
        self.finderVisibilityService = finderVisibilityService
    }

    public func loadHistory() -> [ActivityRecord] {
        guard FileManager.default.fileExists(atPath: storageURL.path),
              let data = try? Data(contentsOf: storageURL) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([ActivityRecord].self, from: data)) ?? []
    }

    public func saveHistory(_ records: [ActivityRecord], maxEntries: Int = 500) {
        let trimmed = Array(records.prefix(maxEntries))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(trimmed) {
            try? FileManager.default.createDirectory(
                at: storageURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try? data.write(to: storageURL, options: .atomic)
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: storageURL.path
            )
        }
    }

    public func clearHistory() {
        try? FileManager.default.removeItem(at: storageURL)
    }

    /// Reverses all `UndoStep`s recorded on an `ActivityRecord`.
    public func undo(
        record: ActivityRecord,
        protectedDirectories: [String],
        refreshFinderOnGlobalChange: Bool = true
    ) -> UndoResult {
        var restored = 0
        var failures: [(path: String, reason: String)] = []

        for step in record.undoSteps.reversed() {
            switch step.kind {
            case .setBSDHiddenFlag:
                guard let previousFlag = step.previousHiddenFlag else { continue }
                let url = URL(fileURLWithPath: step.targetPath)
                do {
                    try itemVisibilityService.setBSDHiddenFlag(
                        previousFlag,
                        at: url,
                        protectedDirectories: protectedDirectories,
                        allowProtectedOverride: false
                    )
                    restored += 1
                } catch {
                    failures.append((path: step.targetPath, reason: error.localizedDescription))
                }

            case .renameItem:
                guard let newPath = step.newPathAfterRename,
                      let previousName = step.previousName else { continue }
                let currentURL = URL(fileURLWithPath: newPath)
                let originalURL = currentURL.deletingLastPathComponent().appendingPathComponent(previousName)
                do {
                    guard FileManager.default.fileExists(atPath: currentURL.path) else {
                        failures.append((path: newPath, reason: "Renamed item no longer exists at '\(newPath)'."))
                        continue
                    }
                    guard !FileManager.default.fileExists(atPath: originalURL.path) else {
                        failures.append((path: originalURL.path, reason: "Original name '\(previousName)' is already taken."))
                        continue
                    }
                    try FileManager.default.moveItem(at: currentURL, to: originalURL)
                    restored += 1
                } catch {
                    failures.append((path: newPath, reason: error.localizedDescription))
                }

            case .setGlobalFinderVisibility:
                guard let previousShowAll = step.previousGlobalFinderShowAll else { continue }
                do {
                    try finderVisibilityService.setShowAllFiles(
                        previousShowAll,
                        refreshFinderIfChanged: refreshFinderOnGlobalChange
                    )
                    restored += 1
                } catch {
                    failures.append((path: "com.apple.finder AppleShowAllFiles", reason: error.localizedDescription))
                }
            }
        }

        return UndoResult(restoredCount: restored, failures: failures)
    }
}
