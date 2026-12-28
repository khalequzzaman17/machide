import Foundation

/// Represents a single reversible or logged operation performed by MacHide.
public struct ActivityRecord: Identifiable, Codable, Equatable, Sendable {
    public enum OperationType: String, Codable, CaseIterable, Sendable {
        case hideItem = "Hide Item"
        case showItem = "Show Item"
        case bulkHide = "Bulk Hide"
        case bulkShow = "Bulk Show"
        case renameToUnhide = "Rename to Unhide"
        case globalFinderShow = "Finder: Show All Hidden"
        case globalFinderHide = "Finder: Hide All Hidden"
        case uninstallApp = "Uninstall App"
        case resetApp = "Reset App"
        case cleanOrphanedLeftovers = "Clean Orphaned Leftovers"
        case toggleBackgroundAgent = "Toggle Background Agent"
        case removeBackgroundAgent = "Remove Background Agent"
        case cleanJunk = "Clean Junk"
        case removeLargeFiles = "Remove Large Files"
        case removePlugin = "Remove System Plugin"
        case cleanDuplicates = "Clean Duplicate Files"
        case removeExtension = "Remove Extension"
        case runMaintenance = "System Maintenance"
        case smartClean = "Smart Scan Clean"
        case clearQuarantine = "Clear Quarantine"
        case homebrewOperation = "Homebrew Package"
        case autoClean = "Auto-Clean Schedule"
        case shredItem = "Secure Shred"
        case lockItem = "Lock Item"
        case unlockItem = "Unlock Item"
        case backupAppSettings = "Backup App Settings"
        case exportDiagnostics = "Export Diagnostic Report"
        case systemTweak = "System Tweak"
        case purgeAIAssets = "Purge AI Assets"
        case undo = "Undo Operation"
    }

    public enum OperationOutcome: String, Codable, Sendable {
        case succeeded = "Succeeded"
        case partialFailure = "Partial Failure"
        case failed = "Failed"
    }

    /// Captures exact prior state so an operation can be cleanly undone.
    public struct UndoStep: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable {
            case setBSDHiddenFlag
            case renameItem
            case setGlobalFinderVisibility
        }

        public let kind: Kind
        public let targetPath: String
        public let previousHiddenFlag: Bool?
        public let previousName: String?
        public let newPathAfterRename: String?
        public let previousGlobalFinderShowAll: Bool?

        public init(
            kind: Kind,
            targetPath: String,
            previousHiddenFlag: Bool? = nil,
            previousName: String? = nil,
            newPathAfterRename: String? = nil,
            previousGlobalFinderShowAll: Bool? = nil
        ) {
            self.kind = kind
            self.targetPath = targetPath
            self.previousHiddenFlag = previousHiddenFlag
            self.previousName = previousName
            self.newPathAfterRename = newPathAfterRename
            self.previousGlobalFinderShowAll = previousGlobalFinderShowAll
        }
    }

    public let id: UUID
    public let timestamp: Date
    public let operationType: OperationType
    public let summary: String
    public let targetPaths: [String]
    public let outcome: OperationOutcome
    public let errorDetails: [String]
    public let undoSteps: [UndoStep]
    public var isUndone: Bool

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        operationType: OperationType,
        summary: String,
        targetPaths: [String],
        outcome: OperationOutcome,
        errorDetails: [String] = [],
        undoSteps: [UndoStep] = [],
        isUndone: Bool = false
    ) {
        self.id = id
        self.timestamp = timestamp
        self.operationType = operationType
        self.summary = summary
        self.targetPaths = targetPaths
        self.outcome = outcome
        self.errorDetails = errorDetails
        self.undoSteps = undoSteps
        self.isUndone = isUndone
    }

    public var canUndo: Bool {
        !isUndone && !undoSteps.isEmpty && outcome != .failed
    }
}
