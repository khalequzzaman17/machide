import Foundation
import Darwin

public enum ItemVisibilityError: LocalizedError, Equatable {
    case itemNotFound(String)
    case permissionDenied(String, String)
    case protectedLocation(String)
    case chflagsFailed(String, String)
    case verificationFailed(path: String, expectedHidden: Bool, actualHidden: Bool)
    case renameBlocked(String)
    case renameFailed(String, String)

    public var errorDescription: String? {
        switch self {
        case .itemNotFound(let path):
            return "Item does not exist: \(path)"
        case .permissionDenied(let path, let reason):
            return "Permission denied for '\(path)': \(reason)"
        case .protectedLocation(let reason):
            return reason
        case .chflagsFailed(let path, let reason):
            return "Failed to update visibility flag for '\(path)': \(reason)"
        case .verificationFailed(let path, let expectedHidden, let actualHidden):
            return "Verification failed for '\(path)': expected hidden=\(expectedHidden), actual hidden=\(actualHidden)."
        case .renameBlocked(let reason):
            return reason
        case .renameFailed(let path, let reason):
            return "Failed to rename '\(path)': \(reason)"
        }
    }
}

public struct BulkOperationResult: Sendable {
    public let succeededPaths: [String]
    public let failures: [(path: String, reason: String)]
    public let undoSteps: [ActivityRecord.UndoStep]

    public var outcome: ActivityRecord.OperationOutcome {
        if failures.isEmpty {
            return .succeeded
        } else if succeededPaths.isEmpty {
            return .failed
        } else {
            return .partialFailure
        }
    }

    public init(
        succeededPaths: [String],
        failures: [(path: String, reason: String)],
        undoSteps: [ActivityRecord.UndoStep]
    ) {
        self.succeededPaths = succeededPaths
        self.failures = failures
        self.undoSteps = undoSteps
    }
}

/// Manages individual file/folder visibility using BSD `UF_HIDDEN` flags (`/usr/bin/chflags`)
/// and explicit, safe dot-prefix renaming.
public final class ItemVisibilityService: @unchecked Sendable {
    private let processRunner: ProcessRunning
    private let safetyGuard: SafetyGuardService
    private let chflagsExecutable = "/usr/bin/chflags"

    public init(
        processRunner: ProcessRunning = SystemProcessRunner(),
        safetyGuard: SafetyGuardService = SafetyGuardService()
    ) {
        self.processRunner = processRunner
        self.safetyGuard = safetyGuard
    }

    /// Reads whether the BSD `UF_HIDDEN` flag is set on the item itself (via `lstat`, without following symlinks).
    public func hasBSDHiddenFlag(at url: URL) throws -> Bool {
        var statInfo = stat()
        guard lstat(url.path, &statInfo) == 0 else {
            let errCode = errno
            if errCode == ENOENT {
                throw ItemVisibilityError.itemNotFound(url.path)
            }
            if errCode == EACCES || errCode == EPERM {
                throw ItemVisibilityError.permissionDenied(url.path, String(cString: strerror(errCode)))
            }
            throw ItemVisibilityError.chflagsFailed(url.path, String(cString: strerror(errCode)))
        }
        return (statInfo.st_flags & UInt32(UF_HIDDEN)) != 0
    }

    /// Reads whether the BSD `UF_IMMUTABLE` (`uchg`) lock flag is set on the item.
    public func isLocked(at url: URL) -> Bool {
        var statInfo = stat()
        guard lstat(url.path, &statInfo) == 0 else { return false }
        return (statInfo.st_flags & UInt32(UF_IMMUTABLE)) != 0
    }

    /// Sets or clears the BSD `UF_IMMUTABLE` (`uchg` / `nouchg`) lock flag on an item.
    public func setLocked(
        _ lock: Bool,
        at url: URL,
        protectedDirectories: [String] = AppSettings.defaultProtectedDirectories
    ) throws {
        let decision = safetyGuard.evaluateVisibilityChange(
            for: url,
            protectedDirectories: protectedDirectories,
            allowProtectedOverride: false
        )
        if case .blocked(let reason) = decision {
            throw ItemVisibilityError.protectedLocation(reason)
        }

        let flagArg = lock ? "uchg" : "nouchg"
        let output = try processRunner.run(
            executablePath: chflagsExecutable,
            arguments: ["-h", flagArg, url.standardizedFileURL.path]
        )
        if !output.succeeded {
            let errText = output.stderr.isEmpty ? "exit code \(output.exitCode)" : output.stderr
            throw ItemVisibilityError.chflagsFailed(url.path, errText)
        }
    }

    /// Determines the full `VisibilityStatus` by checking both BSD `UF_HIDDEN` flag and leading dot.
    public func visibilityStatus(for url: URL) -> VisibilityStatus {
        let hasFlag = (try? hasBSDHiddenFlag(at: url)) ?? false
        let isDot = url.lastPathComponent.hasPrefix(".") && url.lastPathComponent != "." && url.lastPathComponent != ".."

        switch (hasFlag, isDot) {
        case (true, true):
            return .hiddenByBoth
        case (true, false):
            return .hiddenByFlag
        case (false, true):
            return .hiddenByDotPrefix
        case (false, false):
            return .visible
        }
    }

    /// Sets or clears the BSD `UF_HIDDEN` flag on a single item using `/usr/bin/chflags`,
    /// then verifies the resulting flag state.
    @discardableResult
    public func setBSDHiddenFlag(
        _ hide: Bool,
        at url: URL,
        protectedDirectories: [String] = AppSettings.defaultProtectedDirectories,
        allowProtectedOverride: Bool = false
    ) throws -> ActivityRecord.UndoStep {
        let decision = safetyGuard.evaluateVisibilityChange(
            for: url,
            protectedDirectories: protectedDirectories,
            allowProtectedOverride: allowProtectedOverride
        )
        if case .blocked(let reason) = decision {
            throw ItemVisibilityError.protectedLocation(reason)
        }

        let previousFlag = try hasBSDHiddenFlag(at: url)

        // Check for immutable flags (uchg / schg) so we can provide an actionable error.
        var statInfo = stat()
        if lstat(url.path, &statInfo) == 0 {
            let immutableMask = UInt32(UF_IMMUTABLE | SF_IMMUTABLE)
            if (statInfo.st_flags & immutableMask) != 0 {
                throw ItemVisibilityError.permissionDenied(
                    url.path,
                    "Item is locked (BSD immutable flag is set). Unlock it in Finder Get Info before changing visibility."
                )
            }
        }

        let flagArg = hide ? "hidden" : "nohidden"

        // Always pass `-h` so chflags operates on the path entry itself and never follows symlinks (TOCTOU safe).
        // `url.standardizedFileURL.path` always begins with `/`, avoiding any leading-dash ambiguity.
        let args = ["-h", flagArg, url.standardizedFileURL.path]

        let output = try processRunner.run(executablePath: chflagsExecutable, arguments: args)
        if !output.succeeded {
            let errText = output.stderr.isEmpty ? "exit code \(output.exitCode)" : output.stderr
            let lowered = errText.lowercased()
            if lowered.contains("permission denied") || lowered.contains("operation not permitted") {
                throw ItemVisibilityError.permissionDenied(url.path, errText)
            }
            throw ItemVisibilityError.chflagsFailed(url.path, errText)
        }

        let actualFlag = try hasBSDHiddenFlag(at: url)
        guard actualFlag == hide else {
            throw ItemVisibilityError.verificationFailed(
                path: url.path,
                expectedHidden: hide,
                actualHidden: actualFlag
            )
        }

        return ActivityRecord.UndoStep(
            kind: .setBSDHiddenFlag,
            targetPath: url.path,
            previousHiddenFlag: previousFlag
        )
    }

    /// Applies BSD hidden flag changes to multiple items, optionally recursing into directories.
    /// Symbolic links are NEVER followed during recursive traversal unless `followSymlinks` is explicitly true.
    public func applyVisibility(
        to urls: [URL],
        hide: Bool,
        recursive: Bool,
        followSymlinks: Bool = false,
        protectedDirectories: [String] = AppSettings.defaultProtectedDirectories,
        allowProtectedOverride: Bool = false
    ) -> BulkOperationResult {
        var targets: [URL] = []
        var seenPaths = Set<String>()
        var failures: [(path: String, reason: String)] = []

        func enqueue(_ url: URL) {
            let path = url.path
            if !seenPaths.contains(path) {
                seenPaths.insert(path)
                targets.append(url)
            }
        }

        for url in urls {
            enqueue(url)
            if recursive {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                    if safetyGuard.isSymbolicLink(url) && !followSymlinks {
                        continue
                    }
                    collectDescendants(
                        of: url,
                        followSymlinks: followSymlinks,
                        enqueue: enqueue,
                        onError: { failedURL, reason in
                            failures.append((path: failedURL.path, reason: reason))
                        }
                    )
                }
            }
        }

        var succeededPaths: [String] = []
        var undoSteps: [ActivityRecord.UndoStep] = []

        for target in targets {
            do {
                let undoStep = try setBSDHiddenFlag(
                    hide,
                    at: target,
                    protectedDirectories: protectedDirectories,
                    allowProtectedOverride: allowProtectedOverride
                )
                succeededPaths.append(target.path)
                undoSteps.append(undoStep)
            } catch {
                failures.append((path: target.path, reason: error.localizedDescription))
            }
        }

        return BulkOperationResult(
            succeededPaths: succeededPaths,
            failures: failures,
            undoSteps: undoSteps
        )
    }

    /// Explicitly renames a dot-prefixed item to remove its leading dot(s), after safety validation.
    @discardableResult
    public func renameToUnhide(
        url: URL,
        protectedDirectories: [String] = AppSettings.defaultProtectedDirectories
    ) throws -> (newURL: URL, undoStep: ActivityRecord.UndoStep) {
        let decision = safetyGuard.evaluateRenameToUnhide(
            for: url,
            protectedDirectories: protectedDirectories
        )
        if case .blocked(let reason) = decision {
            throw ItemVisibilityError.renameBlocked(reason)
        }

        let oldName = url.lastPathComponent
        guard let newName = safetyGuard.proposedVisibleName(for: oldName) else {
            throw ItemVisibilityError.renameBlocked("Cannot determine a valid visible name for '\(oldName)'.")
        }

        let destinationURL = url.deletingLastPathComponent().appendingPathComponent(newName)
        do {
            try FileManager.default.moveItem(at: url, to: destinationURL)
        } catch {
            throw ItemVisibilityError.renameFailed(url.path, error.localizedDescription)
        }

        guard FileManager.default.fileExists(atPath: destinationURL.path) else {
            throw ItemVisibilityError.renameFailed(url.path, "Renamed item was not found at destination.")
        }

        let undoStep = ActivityRecord.UndoStep(
            kind: .renameItem,
            targetPath: url.path,
            previousName: oldName,
            newPathAfterRename: destinationURL.path
        )

        return (newURL: destinationURL, undoStep: undoStep)
    }

    private func collectDescendants(
        of directoryURL: URL,
        followSymlinks: Bool,
        enqueue: (URL) -> Void,
        onError: (URL, String) -> Void
    ) {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]

        let contents: [URL]
        do {
            contents = try fm.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: keys,
                options: []
            )
        } catch {
            onError(directoryURL, error.localizedDescription)
            return
        }

        for child in contents {
            let isSymlink = safetyGuard.isSymbolicLink(child)
            if isSymlink && !followSymlinks {
                // Record the symlink itself if needed, or skip traversing into it; never follow into symlinked dirs.
                enqueue(child)
                continue
            }

            enqueue(child)

            var isDir: ObjCBool = false
            if fm.fileExists(atPath: child.path, isDirectory: &isDir), isDir.boolValue {
                collectDescendants(
                    of: child,
                    followSymlinks: followSymlinks,
                    enqueue: enqueue,
                    onError: onError
                )
            }
        }
    }
}
