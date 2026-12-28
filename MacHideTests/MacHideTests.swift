import Foundation
import MacHideCore

#if canImport(XCTest)
import XCTest
#endif

// MARK: - Lightweight Assertion Helpers (compatible with both XCTest and CLI runner)

enum TestFailure: Error, CustomStringConvertible {
    case assertionFailed(String, file: String, line: Int)

    var description: String {
        switch self {
        case .assertionFailed(let message, let file, let line):
            return "\(URL(fileURLWithPath: file).lastPathComponent):\(line) — \(message)"
        }
    }
}

func expectTrue(_ condition: Bool, _ message: String = "Expected true", file: String = #file, line: Int = #line) throws {
    if !condition {
        throw TestFailure.assertionFailed(message, file: file, line: line)
    }
}

func expectFalse(_ condition: Bool, _ message: String = "Expected false", file: String = #file, line: Int = #line) throws {
    if condition {
        throw TestFailure.assertionFailed(message, file: file, line: line)
    }
}

func expectEqual<T: Equatable>(_ lhs: T, _ rhs: T, _ message: String = "", file: String = #file, line: Int = #line) throws {
    if lhs != rhs {
        let detail = message.isEmpty ? "Expected \(lhs) == \(rhs)" : "\(message) (got \(lhs), expected \(rhs))"
        throw TestFailure.assertionFailed(detail, file: file, line: line)
    }
}

func expectThrows<T>(_ block: () throws -> T, _ message: String = "Expected error to be thrown", file: String = #file, line: Int = #line) throws {
    do {
        _ = try block()
        throw TestFailure.assertionFailed(message, file: file, line: line)
    } catch is TestFailure {
        throw TestFailure.assertionFailed(message, file: file, line: line)
    } catch {
        // Expected
    }
}

// MARK: - Mock Process Runner for Permission / Failure / Finder Refresh Tests

final class MockProcessRunner: ProcessRunning, @unchecked Sendable {
    var recordedCalls: [(executablePath: String, arguments: [String])] = []
    var handler: (String, [String]) throws -> ProcessOutput

    init(handler: @escaping (String, [String]) throws -> ProcessOutput) {
        self.handler = handler
    }

    func run(executablePath: String, arguments: [String]) throws -> ProcessOutput {
        recordedCalls.append((executablePath, arguments))
        return try handler(executablePath, arguments)
    }
}

// MARK: - Comprehensive MacHide Test Suite

public final class MacHideTestSuite {
    private var tempRoot: URL!
    private let itemService = ItemVisibilityService()
    private let scannerService = DirectoryScannerService()
    private let safetyGuard = SafetyGuardService()

    public init() {}

    private func setUpTempDir() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacHideTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempRoot = dir
    }

    private func tearDownTempDir() {
        if let tempRoot {
            // Ensure no hidden flags or locked permissions block cleanup
            _ = try? FileManager.default.removeItem(at: tempRoot)
        }
        tempRoot = nil
    }

    private func makeFile(_ relativePath: String, contents: String = "hello") throws -> URL {
        let url = tempRoot.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func makeFolder(_ relativePath: String) throws -> URL {
        let url = tempRoot.appendingPathComponent(relativePath, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // 1. Global Finder visibility preference (isolated temporary domain + refresh-on-change mock)
    func testGlobalFinderVisibilityPreference() throws {
        let testDomain = "com.machide.tests.\(UUID().uuidString)"
        let finder = FinderVisibilityService(domain: testDomain)
        defer {
            _ = try? SystemProcessRunner().run(executablePath: "/usr/bin/defaults", arguments: ["delete", testDomain])
        }

        // Initially unset -> false
        let initial = try finder.readShowAllFiles()
        try expectFalse(initial, "Unset AppleShowAllFiles should read as false")

        // Enable -> true
        let setTrueResult = try finder.setShowAllFiles(true, refreshFinderIfChanged: false)
        try expectTrue(setTrueResult.changed)
        try expectTrue(try finder.readShowAllFiles())

        // Setting same value again should report changed = false (avoid unnecessary Finder restart)
        let repeatResult = try finder.setShowAllFiles(true, refreshFinderIfChanged: true)
        try expectFalse(repeatResult.changed)
        try expectFalse(repeatResult.refreshedFinder)

        // Disable -> false
        let setFalseResult = try finder.setShowAllFiles(false, refreshFinderIfChanged: false)
        try expectTrue(setFalseResult.changed)
        try expectFalse(try finder.readShowAllFiles())

        // Verify refresh behavior with mock runner for default domain
        var currentVal = "0"
        let mockRunner = MockProcessRunner { exe, args in
            if exe == "/usr/bin/defaults", args.first == "read" {
                return ProcessOutput(exitCode: 0, stdout: currentVal, stderr: "")
            }
            if exe == "/usr/bin/defaults", args.first == "write" {
                currentVal = args.last == "YES" ? "1" : "0"
                return ProcessOutput(exitCode: 0, stdout: "", stderr: "")
            }
            if exe == "/usr/bin/killall" {
                return ProcessOutput(exitCode: 0, stdout: "", stderr: "")
            }
            return ProcessOutput(exitCode: 1, stdout: "", stderr: "unexpected")
        }
        let mockedFinder = FinderVisibilityService(domain: FinderVisibilityService.defaultDomain, processRunner: mockRunner)
        let res1 = try mockedFinder.setShowAllFiles(true, refreshFinderIfChanged: true)
        try expectTrue(res1.changed && res1.refreshedFinder)
        let globalWriteRecorded = mockRunner.recordedCalls.contains {
            $0.executablePath == "/usr/bin/defaults" && $0.arguments == ["write", "NSGlobalDomain", "AppleShowAllFiles", "-bool", "YES"]
        }
        try expectTrue(globalWriteRecorded, "Should also override NSGlobalDomain AppleShowAllFiles")
        let res2 = try mockedFinder.setShowAllFiles(true, refreshFinderIfChanged: true)
        try expectFalse(res2.changed || res2.refreshedFinder, "Should not restart Finder when already at target state")
    }

    // 2. Individual file hiding
    func testIndividualFileHiding() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let file = try makeFile("document.txt")
        try expectEqual(itemService.visibilityStatus(for: file), .visible)

        let undoStep = try itemService.setBSDHiddenFlag(true, at: file, protectedDirectories: [])
        try expectEqual(itemService.visibilityStatus(for: file), .hiddenByFlag)
        try expectTrue(try itemService.hasBSDHiddenFlag(at: file))
        try expectEqual(undoStep.previousHiddenFlag, false)
    }

    // 3. Individual folder hiding
    func testIndividualFolderHiding() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let folder = try makeFolder("SecretFolder")
        try expectEqual(itemService.visibilityStatus(for: folder), .visible)

        _ = try itemService.setBSDHiddenFlag(true, at: folder, protectedDirectories: [])
        try expectEqual(itemService.visibilityStatus(for: folder), .hiddenByFlag)
        try expectTrue(try itemService.hasBSDHiddenFlag(at: folder))
    }

    // 4. File unhide
    func testFileUnhide() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let file = try makeFile("report.pdf")
        _ = try itemService.setBSDHiddenFlag(true, at: file, protectedDirectories: [])
        try expectEqual(itemService.visibilityStatus(for: file), .hiddenByFlag)

        _ = try itemService.setBSDHiddenFlag(false, at: file, protectedDirectories: [])
        try expectEqual(itemService.visibilityStatus(for: file), .visible)
        try expectFalse(try itemService.hasBSDHiddenFlag(at: file))
    }

    // 5. Folder unhide
    func testFolderUnhide() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let folder = try makeFolder("Projects")
        _ = try itemService.setBSDHiddenFlag(true, at: folder, protectedDirectories: [])
        try expectEqual(itemService.visibilityStatus(for: folder), .hiddenByFlag)

        _ = try itemService.setBSDHiddenFlag(false, at: folder, protectedDirectories: [])
        try expectEqual(itemService.visibilityStatus(for: folder), .visible)
    }

    // 6. Dot-prefixed filename detection & explicit rename-to-unhide
    func testDotPrefixedDetectionAndExplicitRename() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let envFile = try makeFile(".env", contents: "API_KEY=demo")
        let gitFolder = try makeFolder(".git")
        let dsStore = try makeFile(".DS_Store")

        // Dot-prefixed detected separately from BSD flag
        try expectEqual(itemService.visibilityStatus(for: envFile), .hiddenByDotPrefix)
        try expectEqual(itemService.visibilityStatus(for: gitFolder), .hiddenByDotPrefix)
        try expectFalse(try itemService.hasBSDHiddenFlag(at: envFile))

        // Applying BSD flag to dot-prefixed file results in hiddenByBoth without renaming
        _ = try itemService.setBSDHiddenFlag(true, at: envFile, protectedDirectories: [])
        try expectEqual(itemService.visibilityStatus(for: envFile), .hiddenByBoth)
        try expectTrue(FileManager.default.fileExists(atPath: envFile.path), "Original dot-prefixed filename must be preserved")

        // Clearing BSD flag preserves dot-prefix status
        _ = try itemService.setBSDHiddenFlag(false, at: envFile, protectedDirectories: [])
        try expectEqual(itemService.visibilityStatus(for: envFile), .hiddenByDotPrefix)

        // System-managed dot-file (.DS_Store) and critical security dirs (.ssh) must be blocked from renameToUnhide
        let dsDecision = safetyGuard.evaluateRenameToUnhide(for: dsStore, protectedDirectories: [])
        try expectTrue(dsDecision.isBlocked, ".DS_Store should be blocked from rename-to-unhide")
        let sshDir = try makeFolder(".ssh")
        let sshDecision = safetyGuard.evaluateRenameToUnhide(for: sshDir, protectedDirectories: [])
        try expectTrue(sshDecision.isBlocked, ".ssh should be blocked from rename-to-unhide")

        // Explicit renameToUnhide works on user dot-prefixed file
        let renameResult = try itemService.renameToUnhide(url: envFile, protectedDirectories: [])
        try expectEqual(renameResult.newURL.lastPathComponent, "env")
        try expectTrue(FileManager.default.fileExists(atPath: renameResult.newURL.path))
        try expectFalse(FileManager.default.fileExists(atPath: envFile.path))
    }

    // 7. Permission-denied handling & protected location blocking
    func testPermissionDeniedAndProtectedLocationHandling() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let file = try makeFile("locked.txt")

        // Protected directory must be blocked
        try expectThrows {
            try self.itemService.setBSDHiddenFlag(true, at: URL(fileURLWithPath: "/System/Library"), protectedDirectories: AppSettings.defaultProtectedDirectories)
        }

        // Symlinked parent pointing to protected directory must also be blocked
        let sysLink = tempRoot.appendingPathComponent("sys_link")
        try FileManager.default.createSymbolicLink(at: sysLink, withDestinationURL: URL(fileURLWithPath: "/System"))
        let bypassedURL = sysLink.appendingPathComponent("Library")
        try expectTrue(
            safetyGuard.isProtectedLocation(bypassedURL, protectedDirectories: ["/System"]),
            "Symlinked parent path into /System must be detected as protected"
        )

        // Mock permission denied from chflags must throw permissionDenied (never silently succeed)
        let deniedRunner = MockProcessRunner { _, _ in
            ProcessOutput(exitCode: 1, stdout: "", stderr: "chflags: \(file.path): Operation not permitted")
        }
        let deniedService = ItemVisibilityService(processRunner: deniedRunner)
        do {
            _ = try deniedService.setBSDHiddenFlag(true, at: file, protectedDirectories: [])
            throw TestFailure.assertionFailed("Expected permissionDenied error", file: #file, line: #line)
        } catch let error as ItemVisibilityError {
            if case .permissionDenied = error {
                // Expected
            } else {
                throw TestFailure.assertionFailed("Expected permissionDenied, got \(error)", file: #file, line: #line)
            }
        }
    }

    // 8. Recursive operation safety & unselected isolation
    func testRecursiveOperationSafety() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let parent = try makeFolder("Parent")
        let childFile = try makeFile("Parent/child.txt")
        let nestedFile = try makeFile("Parent/Sub/nested.txt")
        let unselectedFile = try makeFile("Unselected.txt")

        // Non-recursive hide on folder should NOT hide children
        let shallowResult = itemService.applyVisibility(
            to: [parent],
            hide: true,
            recursive: false,
            protectedDirectories: []
        )
        try expectEqual(shallowResult.outcome, .succeeded)
        try expectTrue(try itemService.hasBSDHiddenFlag(at: parent))
        try expectFalse(try itemService.hasBSDHiddenFlag(at: childFile))
        try expectFalse(try itemService.hasBSDHiddenFlag(at: nestedFile))
        try expectFalse(try itemService.hasBSDHiddenFlag(at: unselectedFile))

        // Recursive hide on folder hides descendants, still never touches unselectedFile
        let recursiveResult = itemService.applyVisibility(
            to: [parent],
            hide: true,
            recursive: true,
            protectedDirectories: []
        )
        try expectEqual(recursiveResult.outcome, .succeeded)
        try expectTrue(try itemService.hasBSDHiddenFlag(at: childFile))
        try expectTrue(try itemService.hasBSDHiddenFlag(at: nestedFile))
        try expectFalse(try itemService.hasBSDHiddenFlag(at: unselectedFile))
    }

    // 9. Symbolic link handling (must not follow symlinks during recursive operations)
    func testSymbolicLinkHandling() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let targetDir = try makeFolder("ExternalTarget")
        let externalFile = try makeFile("ExternalTarget/external.txt")
        let workDir = try makeFolder("WorkDir")
        let symlinkURL = workDir.appendingPathComponent("link_to_external")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: targetDir)

        try expectTrue(safetyGuard.isSymbolicLink(symlinkURL))

        let result = itemService.applyVisibility(
            to: [workDir],
            hide: true,
            recursive: true,
            followSymlinks: false,
            protectedDirectories: []
        )
        try expectEqual(result.outcome, .succeeded)
        // External target & its file must remain untouched!
        try expectFalse(try itemService.hasBSDHiddenFlag(at: targetDir))
        try expectFalse(try itemService.hasBSDHiddenFlag(at: externalFile))
    }

    // 10. Paths containing spaces and special characters
    func testPathsWithSpacesAndSpecialCharacters() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let specialDir = try makeFolder("My Folder (2026) & [Docs]")
        let spacedFile = try makeFile("My Folder (2026) & [Docs]/file with 'quotes' & spaces!.txt")
        let dashFile = try makeFile("-leading-dash-name.txt")

        _ = try itemService.setBSDHiddenFlag(true, at: specialDir, protectedDirectories: [])
        _ = try itemService.setBSDHiddenFlag(true, at: spacedFile, protectedDirectories: [])
        _ = try itemService.setBSDHiddenFlag(true, at: dashFile, protectedDirectories: [])

        try expectTrue(try itemService.hasBSDHiddenFlag(at: specialDir))
        try expectTrue(try itemService.hasBSDHiddenFlag(at: spacedFile))
        try expectTrue(try itemService.hasBSDHiddenFlag(at: dashFile))

        _ = try itemService.setBSDHiddenFlag(false, at: spacedFile, protectedDirectories: [])
        try expectFalse(try itemService.hasBSDHiddenFlag(at: spacedFile))
    }

    // 11. Bulk operations (files only, folders only, extension filter)
    @MainActor
    func testBulkOperations() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let log1 = try makeFile("app.log")
        let log2 = try makeFile("error.log")
        let txt = try makeFile("notes.txt")
        let folder = try makeFolder("Assets")

        let items = try scannerService.scanDirectory(at: tempRoot, protectedDirectories: [])
        let bulkVM = BulkOperationsViewModel()
        bulkVM.targetScope = .specificExtensions
        bulkVM.extensionFilterText = "log"

        let matched = bulkVM.matchingItems(in: items)
        try expectEqual(
            Set(matched.map { $0.url.resolvingSymlinksInPath() }),
            Set([log1.resolvingSymlinksInPath(), log2.resolvingSymlinksInPath()])
        )

        let result = itemService.applyVisibility(
            to: matched.map(\.url),
            hide: true,
            recursive: false,
            protectedDirectories: []
        )
        try expectEqual(result.succeededPaths.count, 2)
        try expectTrue(try itemService.hasBSDHiddenFlag(at: log1))
        try expectTrue(try itemService.hasBSDHiddenFlag(at: log2))
        try expectFalse(try itemService.hasBSDHiddenFlag(at: txt))
        try expectFalse(try itemService.hasBSDHiddenFlag(at: folder))
    }

    // 12. Undo functionality (BSD flags + Rename to Unhide)
    func testUndoFunctionality() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let historyURL = tempRoot.appendingPathComponent("history.json")
        let historyService = ActivityHistoryService(storageURL: historyURL, itemVisibilityService: itemService)

        let fileA = try makeFile("a.txt")
        let fileB = try makeFile("b.txt")
        // Pre-hide fileB so its prior state is true
        _ = try itemService.setBSDHiddenFlag(true, at: fileB, protectedDirectories: [])

        let bulkResult = itemService.applyVisibility(
            to: [fileA, fileB],
            hide: true,
            recursive: false,
            protectedDirectories: []
        )

        let record = ActivityRecord(
            operationType: .bulkHide,
            summary: "Bulk hide a.txt & b.txt",
            targetPaths: [fileA.path, fileB.path],
            outcome: bulkResult.outcome,
            undoSteps: bulkResult.undoSteps
        )
        historyService.saveHistory([record])
        let loaded = historyService.loadHistory()
        try expectEqual(loaded.count, 1)

        let undoResult = historyService.undo(record: loaded[0], protectedDirectories: [])
        try expectTrue(undoResult.succeeded)
        try expectEqual(undoResult.restoredCount, 2)
        // fileA restored to visible, fileB restored to hidden!
        try expectFalse(try itemService.hasBSDHiddenFlag(at: fileA))
        try expectTrue(try itemService.hasBSDHiddenFlag(at: fileB))

        // Test undo of renameToUnhide
        let dotFile = try makeFile(".config_test")
        let renameRes = try itemService.renameToUnhide(url: dotFile, protectedDirectories: [])
        let renameRecord = ActivityRecord(
            operationType: .renameToUnhide,
            summary: "Rename .config_test",
            targetPaths: [dotFile.path, renameRes.newURL.path],
            outcome: .succeeded,
            undoSteps: [renameRes.undoStep]
        )
        let renameUndo = historyService.undo(record: renameRecord, protectedDirectories: [])
        try expectTrue(renameUndo.succeeded)
        try expectTrue(FileManager.default.fileExists(atPath: dotFile.path))
    }

    // 13. Failure recovery (partial failure preserves succeeded undo steps and reports failures)
    func testFailureRecovery() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let validFile = try makeFile("valid.txt")
        let missingFile = tempRoot.appendingPathComponent("does_not_exist.txt")

        let result = itemService.applyVisibility(
            to: [validFile, missingFile],
            hide: true,
            recursive: false,
            protectedDirectories: []
        )

        try expectEqual(result.outcome, .partialFailure)
        try expectEqual(result.succeededPaths, [validFile.path])
        try expectEqual(result.failures.count, 1)
        try expectEqual(result.undoSteps.count, 1)
        try expectTrue(try itemService.hasBSDHiddenFlag(at: validFile))

        // Recover by undoing the partial operation
        let historyService = ActivityHistoryService(
            storageURL: tempRoot.appendingPathComponent("recovery_history.json"),
            itemVisibilityService: itemService
        )
        let record = ActivityRecord(
            operationType: .bulkHide,
            summary: "Partial bulk hide",
            targetPaths: [validFile.path, missingFile.path],
            outcome: result.outcome,
            errorDetails: result.failures.map { "\($0.path): \($0.reason)" },
            undoSteps: result.undoSteps
        )
        let undoResult = historyService.undo(record: record, protectedDirectories: [])
        try expectTrue(undoResult.succeeded)
        try expectFalse(try itemService.hasBSDHiddenFlag(at: validFile))
    }

    @MainActor
    func testRestartPersistenceAndFallback() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let suiteName = "com.machide.tests.settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settingsStore = SettingsStore(userDefaults: defaults)
        var saved = AppSettings.default
        saved.defaultScanDirectoryPath = "/tmp/nonexistent-machide-dir-\(UUID().uuidString)"
        saved.confirmBeforeBulkOperations = false
        saved.protectedDirectories = []
        settingsStore.save(saved)

        let historyURL = tempRoot.appendingPathComponent("restart_history.json")
        let historyService = ActivityHistoryService(storageURL: historyURL, itemVisibilityService: itemService)
        let targetFile = try makeFile("persist.txt")
        let step = try itemService.setBSDHiddenFlag(true, at: targetFile, protectedDirectories: [])
        historyService.saveHistory([
            ActivityRecord(
                operationType: .hideItem,
                summary: "Hide persist.txt",
                targetPaths: [targetFile.path],
                outcome: .succeeded,
                undoSteps: [step]
            )
        ])

        // Simulate fresh app launch after restart
        let relaunchedVM = AppViewModel(
            itemService: itemService,
            scannerService: scannerService,
            historyService: historyService,
            safetyGuard: safetyGuard,
            settingsStore: settingsStore
        )

        // Missing default directory should fall back safely to home directory
        try expectEqual(
            relaunchedVM.currentDirectoryURL.path,
            FileManager.default.homeDirectoryForCurrentUser.path
        )
        try expectFalse(relaunchedVM.settings.confirmBeforeBulkOperations)
        try expectEqual(relaunchedVM.activityHistory.count, 1)

        // Undo from persisted history should still work after restart
        relaunchedVM.undoRecord(relaunchedVM.activityHistory[0])
        try expectFalse(try itemService.hasBSDHiddenFlag(at: targetFile))
    }

    // 15. Folder watcher rules persist, apply recursively, and auto-apply to future files
    func testFolderWatcherAppliesToExistingAndFutureFiles() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let watchedDir = try makeFolder("Watched")
        let existingNested = try makeFile("Watched/Sub/existing.txt")
        let rulesURL = tempRoot.appendingPathComponent("folder_rules.json")

        let watcher = FolderWatcherService(storageURL: rulesURL, itemVisibilityService: itemService, safetyGuard: safetyGuard)
        let rule = FolderVisibilityRule(
            directoryPath: watchedDir.path,
            targetKind: .filesOnly,
            hide: true,
            recursive: true
        )
        watcher.saveRules([rule])
        let loaded = watcher.loadRules()
        try expectEqual(loaded.count, 1)

        // Apply recursively to existing items
        let applyRes = watcher.applyRule(rule, protectedDirectories: [])
        try expectEqual(applyRes.succeededPaths.count, 1)
        try expectTrue(try itemService.hasBSDHiddenFlag(at: existingNested))

        // Start watcher and create a future file
        let sem = DispatchSemaphore(value: 0)
        watcher.startWatching(rules: [rule], protectedDirectories: []) { _, count in
            if count > 0 { sem.signal() }
        }
        defer { watcher.stopAll() }

        let futureFile = try makeFile("Watched/Sub/Nested/future.txt")
        _ = sem.wait(timeout: .now() + 4.0)
        try expectTrue(try itemService.hasBSDHiddenFlag(at: futureFile), "Future file in nested subfolder should automatically be hidden by FSEvents")
    }

    // 16. Profile & Activity Log Export/Import
    func testExportImportProfileAndHistoryCSV() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let service = ExportImportService()
        let profileURL = tempRoot.appendingPathComponent("profile.json")
        let csvURL = tempRoot.appendingPathComponent("history.csv")

        var settings = AppSettings.default
        settings.enableGlobalHotkey = false
        settings.protectedDirectories = ["/System"]
        let safeRule = FolderVisibilityRule(directoryPath: tempRoot.path, targetKind: .filesOnly, hide: true, recursive: true)
        let unsafeRule = FolderVisibilityRule(directoryPath: "/System/Library", targetKind: .allItems, hide: true, recursive: true)
        let profile = MacHideProfile(settings: settings, folderRules: [safeRule, unsafeRule])

        try service.exportProfile(profile, to: profileURL)
        let imported = try service.importProfile(from: profileURL)
        try expectEqual(imported.settings.enableGlobalHotkey, false)
        // Unsafe rule pointing to /System/Library must be stripped on import
        try expectEqual(imported.folderRules.count, 1)
        try expectEqual(imported.folderRules.first?.directoryPath, tempRoot.standardizedFileURL.path)

        let record = ActivityRecord(
            operationType: .hideItem,
            summary: "Hid \"secret\".txt",
            targetPaths: ["/tmp/secret.txt"],
            outcome: .succeeded
        )
        try service.exportActivityHistoryAsCSV([record], to: csvURL)
        let csvText = try String(contentsOf: csvURL, encoding: .utf8)
        try expectTrue(csvText.contains("Timestamp,Operation,Outcome,Summary,Targets,Errors,Undone"))
        try expectTrue(csvText.contains("\"Hid \"\"secret\"\".txt\""))
    }

    // 17. Home directory & standard macOS user root folder protections
    func testHomeDirectoryAndUserRootFolderProtections() throws {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let protectedDirs = AppSettings.defaultProtectedDirectories

        // Home directory itself and standard macOS user root folders must be protected
        try expectTrue(safetyGuard.isProtectedLocation(home, protectedDirectories: protectedDirs))
        for name in ["Desktop", "Documents", "Downloads", "Applications", "Library", "Movies", "Music", "Pictures", "Public", ".Trash", ".ssh", ".gnupg"] {
            let folderURL = home.appendingPathComponent(name)
            try expectTrue(
                safetyGuard.isProtectedLocation(folderURL, protectedDirectories: protectedDirs),
                "Expected ~/\(name) to be protected"
            )
        }

        // Normal user files/folders inside ~/Desktop or ~/Documents should still be allowed
        try expectFalse(
            safetyGuard.isProtectedLocation(home.appendingPathComponent("Desktop/SecretNote.txt"), protectedDirectories: protectedDirs),
            "Items inside ~/Desktop should remain manageable"
        )
        try expectFalse(
            safetyGuard.isProtectedLocation(home.appendingPathComponent("Documents/PrivateProject"), protectedDirectories: protectedDirs),
            "Items inside ~/Documents should remain manageable"
        )

        // Subtrees under ~/.ssh, ~/.gnupg, and ~/Library must remain protected
        try expectTrue(
            safetyGuard.isProtectedLocation(home.appendingPathComponent(".ssh/id_ed25519"), protectedDirectories: protectedDirs),
            "Files inside ~/.ssh must be protected"
        )
        try expectTrue(
            safetyGuard.isProtectedLocation(home.appendingPathComponent("Library/Preferences"), protectedDirectories: protectedDirs),
            "Subfolders inside ~/Library must be protected"
        )
    }

    // 18. Finder icon arrangement via osascript
    func testArrangeOpenFinderWindowsByName() throws {
        let mockRunner = MockProcessRunner { _, _ in
            ProcessOutput(exitCode: 0, stdout: "", stderr: "")
        }
        let finder = FinderVisibilityService(domain: FinderVisibilityService.defaultDomain, processRunner: mockRunner)
        finder.arrangeOpenFinderWindowsByName()
        finder.arrangeFinderFolderByName(at: URL(fileURLWithPath: "/tmp/MyFolder"))

        try expectEqual(mockRunner.recordedCalls.count, 2)
        try expectEqual(mockRunner.recordedCalls[0].executablePath, "/usr/bin/osascript")
        try expectTrue(mockRunner.recordedCalls[0].arguments.last?.contains("arranged by name") == true)
        try expectEqual(mockRunner.recordedCalls[1].executablePath, "/usr/bin/osascript")
        try expectTrue(mockRunner.recordedCalls[1].arguments.last?.contains("/tmp/MyFolder") == true)
    }

    // 19. App Uninstaller discovery, leftover scan, reset, and safe uninstall
    func testAppUninstallerDiscoveryLeftoversResetAndUninstall() throws {
        try setUpTempDir(); defer { tearDownTempDir() }

        let appsDir = try makeFolder("Apps")
        let fakeHome = try makeFolder("FakeHome")
        let sysLib = try makeFolder("FakeSysLib")

        // Create a synthetic .app bundle
        let appURL = appsDir.appendingPathComponent("DemoApp.app", isDirectory: true)
        let contentsDir = appURL.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contentsDir, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleDisplayName": "DemoApp",
            "CFBundleIdentifier": "com.example.demoapp",
            "CFBundleShortVersionString": "2.1.0"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contentsDir.appendingPathComponent("Info.plist"))
        _ = try makeFile("Apps/DemoApp.app/Contents/MacOS/DemoApp", contents: "binary-payload")

        // Create synthetic leftovers across Library categories
        _ = try makeFile("FakeHome/Library/Application Support/DemoApp/data.db", contents: "123456")
        _ = try makeFile("FakeHome/Library/Caches/com.example.demoapp/cache.bin", contents: "abcdef")
        _ = try makeFile("FakeHome/Library/Preferences/com.example.demoapp.plist", contents: "plist")
        _ = try makeFile("FakeHome/Library/Containers/com.example.demoapp/Data/file.txt", contents: "sandbox")
        _ = try makeFile("FakeHome/Library/Saved Application State/com.example.demoapp.savedState/window.plist", contents: "state")
        _ = try makeFile("FakeHome/Library/Logs/DemoApp/app.log", contents: "log")
        _ = try makeFile("FakeHome/Library/LaunchAgents/com.example.demoapp.agent.plist", contents: "agent")

        let mockRunner = MockProcessRunner { _, _ in
            ProcessOutput(exitCode: 0, stdout: "", stderr: "")
        }
        let uninstaller = AppUninstallerService(processRunner: mockRunner)

        // Discover
        let discovered = uninstaller.discoverInstalledApps(searchDirectories: [appsDir])
        try expectEqual(discovered.count, 1)
        var app = discovered[0]
        try expectEqual(app.name, "DemoApp")
        try expectEqual(app.bundleIdentifier, "com.example.demoapp")
        try expectEqual(app.version, "2.1.0")
        try expectFalse(app.isSystemApp)

        // Scan leftovers
        let associated = uninstaller.scanAssociatedItems(for: app, homeDirectory: fakeHome, systemLibrary: sysLib)
        app.associatedItems = associated
        let categories = Set(associated.map(\.category))
        try expectTrue(categories.contains(.applicationBundle))
        try expectTrue(categories.contains(.applicationSupport))
        try expectTrue(categories.contains(.caches))
        try expectTrue(categories.contains(.preferences))
        try expectTrue(categories.contains(.containers))
        try expectTrue(categories.contains(.savedState))
        try expectTrue(categories.contains(.logs))
        try expectTrue(categories.contains(.launchItems))

        // Reset keeps .app bundle and trashes leftovers
        let resetResult = uninstaller.resetApp(app)
        try expectEqual(resetResult.outcome, .succeeded)
        try expectTrue(FileManager.default.fileExists(atPath: appURL.path), "Reset must keep .app bundle")
        try expectFalse(FileManager.default.fileExists(atPath: fakeHome.appendingPathComponent("Library/Caches/com.example.demoapp").path))
        let launchctlCalled = mockRunner.recordedCalls.contains { $0.executablePath == "/bin/launchctl" }
        try expectTrue(launchctlCalled, "LaunchAgent should be unloaded before trashing")

        // Full uninstall trashes the .app bundle too
        let bundleOnly = associated.filter { $0.category == .applicationBundle }
        app.associatedItems = bundleOnly
        let uninstallResult = uninstaller.uninstallApp(app, selectedItemIDs: Set(bundleOnly.map(\.id)), terminateIfRunning: false)
        try expectEqual(uninstallResult.outcome, .succeeded)
        try expectFalse(FileManager.default.fileExists(atPath: appURL.path), "Uninstall must move .app bundle to Trash")
    }

    // 20. ScanSummary BSD-flagged counts exclude dot-prefixed and protected items
    func testScanSummaryBSDHiddenCounts() throws {
        let items = [
            FileItem(url: URL(fileURLWithPath: "/tmp/visible.txt"), name: "visible.txt", itemType: .file, size: 0, modificationDate: nil, visibilityStatus: .visible),
            FileItem(url: URL(fileURLWithPath: "/tmp/.env"), name: ".env", itemType: .file, size: 0, modificationDate: nil, visibilityStatus: .hiddenByDotPrefix),
            FileItem(url: URL(fileURLWithPath: "/tmp/secret.txt"), name: "secret.txt", itemType: .file, size: 0, modificationDate: nil, visibilityStatus: .hiddenByFlag),
            FileItem(url: URL(fileURLWithPath: "/tmp/HiddenDir"), name: "HiddenDir", itemType: .folder, size: 0, modificationDate: nil, visibilityStatus: .hiddenByFlag),
            FileItem(url: URL(fileURLWithPath: "/tmp/.git"), name: ".git", itemType: .folder, size: 0, modificationDate: nil, visibilityStatus: .hiddenByDotPrefix),
            FileItem(url: URL(fileURLWithPath: "/Users/test/Desktop"), name: "Desktop", itemType: .folder, size: 0, modificationDate: nil, visibilityStatus: .hiddenByFlag, isProtectedLocation: true)
        ]
        let summary = ScanSummary.from(items: items, directoryURL: URL(fileURLWithPath: "/tmp"))
        try expectEqual(summary.hiddenFilesCount, 2)
        try expectEqual(summary.hiddenFoldersCount, 3)
        try expectEqual(summary.bsdHiddenFilesCount, 1)
        try expectEqual(summary.bsdHiddenFoldersCount, 1)
    }

    // 21. BOM receipt parsing & Orphaned Leftovers scanner
    func testBOMReceiptAndOrphanedLeftoversScanner() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let fakeHome = try makeFolder("Home")
        let cliTool = try makeFile("FakeCLI/mytool", contents: "cli")
        let appURL = try makeFolder("Apps/InstalledApp.app")

        // Installed app data (must NOT be flagged as orphaned)
        _ = try makeFile("Home/Library/Application Support/com.example.installed/data.db", contents: "keep")
        // Apple item (must NOT be flagged as orphaned)
        _ = try makeFile("Home/Library/Preferences/com.apple.finder.plist", contents: "apple")
        // Orphaned app data (MUST be flagged)
        _ = try makeFile("Home/Library/Application Support/com.vendor.deletedapp/cache.db", contents: "orphan")
        _ = try makeFile("Home/Library/Saved Application State/io.old.removedapp.savedState/data.plist", contents: "orphan2")

        let mockRunner = MockProcessRunner { exe, _ in
            if exe == "/usr/bin/lsbom" {
                return ProcessOutput(exitCode: 0, stdout: ".\n./usr\n./usr/local/bin\n.\(cliTool.path)\n", stderr: "")
            }
            return ProcessOutput(exitCode: 0, stdout: "", stderr: "")
        }
        let service = AppUninstallerService(processRunner: mockRunner)

        let bomPaths = service.scanBOMReceiptPaths(at: tempRoot.appendingPathComponent("demo.bom"), appBundleURL: appURL)
        try expectEqual(bomPaths.count, 1)
        try expectEqual(bomPaths.first?.standardizedFileURL.path, cliTool.standardizedFileURL.path)

        let installed = [
            InstalledAppInfo(
                name: "InstalledApp",
                bundleIdentifier: "com.example.installed",
                version: "1.0",
                bundleURL: appURL,
                bundleSize: 100,
                isSystemApp: false,
                isRunning: false
            )
        ]
        let orphans = service.scanOrphanedLeftovers(installedApps: installed, homeDirectory: fakeHome)
        try expectEqual(orphans.count, 2)
        let orphanIDs = Set(orphans.map(\.inferredBundleID))
        try expectTrue(orphanIDs.contains("com.vendor.deletedapp"))
        try expectTrue(orphanIDs.contains("io.old.removedapp"))
    }

    // 22. BackgroundAgentsService discovery & plist parsing
    func testBackgroundAgentsDiscovery() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let agentsDir = try makeFolder("LaunchAgents")
        let plistURL = agentsDir.appendingPathComponent("com.example.helper.plist")
        let plist: [String: Any] = [
            "Label": "com.example.helper",
            "ProgramArguments": ["/usr/local/bin/helper", "--daemon"],
            "RunAtLoad": true
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: plistURL)

        let mockRunner = MockProcessRunner { exe, args in
            if exe == "/bin/launchctl" && args == ["list"] {
                return ProcessOutput(exitCode: 0, stdout: "PID\tStatus\tLabel\n123\t0\tcom.example.helper\n", stderr: "")
            }
            return ProcessOutput(exitCode: 0, stdout: "", stderr: "")
        }
        let service = BackgroundAgentsService(processRunner: mockRunner)
        let agents = service.discoverAgents(locations: [(agentsDir, .userAgent)])
        try expectEqual(agents.count, 1)
        try expectEqual(agents[0].label, "com.example.helper")
        try expectEqual(agents[0].programPath, "/usr/local/bin/helper")
        try expectTrue(agents[0].runAtLoad)
        try expectTrue(agents[0].isLoaded)
    }

    // 23. JunkCleanerService junk & large files / installer detection
    func testJunkCleanerAndLargeFilesScanner() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let fakeHome = try makeFolder("JunkHome")
        let downloads = try makeFolder("Downloads")

        _ = try makeFile("JunkHome/Library/Caches/com.test.app/cache.dat", contents: "cache-bytes")
        _ = try makeFile("JunkHome/Library/Logs/test.log", contents: "log-bytes")
        _ = try makeFile("JunkHome/Library/Developer/Xcode/DerivedData/MyApp-abc/Build.dat", contents: "derived")
        _ = try makeFile("Downloads/AppInstaller.dmg", contents: "dmg-payload")
        _ = try makeFile("Downloads/SmallNote.txt", contents: "tiny")

        let cleaner = JunkCleanerService()
        let junk = cleaner.scanJunk(homeDirectory: fakeHome, includeTrash: false)
        let junkCategories = Set(junk.map(\.category))
        try expectTrue(junkCategories.contains(.userCaches))
        try expectTrue(junkCategories.contains(.userLogs))
        try expectTrue(junkCategories.contains(.developerCaches))

        let largeAndInstallers = cleaner.scanLargeFiles(in: downloads, minimumBytes: 1024 * 1024, includeInstallers: true)
        try expectEqual(largeAndInstallers.count, 1)
        try expectEqual(largeAndInstallers[0].name, "AppInstaller.dmg")
        try expectTrue(largeAndInstallers[0].isInstallerArchive)
    }

    // 24. System plugins discovery
    func testSystemPluginsDiscovery() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let fakeHome = try makeFolder("PluginHome")
        let fakeSysLib = try makeFolder("PluginSysLib")

        _ = try makeFile("PluginHome/Library/Audio/Plug-Ins/VST3/MySynth.vst3/Contents/Info.plist", contents: "vst")
        _ = try makeFile("PluginSysLib/PreferencePanes/MyPane.prefPane/Contents/Info.plist", contents: "pane")

        let uninstaller = AppUninstallerService()
        let plugins = uninstaller.scanSystemPlugins(homeDirectory: fakeHome, systemLibrary: fakeSysLib)
        try expectEqual(plugins.count, 2)
        try expectTrue(plugins.contains { $0.name == "MySynth" && $0.category == .audio && !$0.requiresElevatedPermissions })
        try expectTrue(plugins.contains { $0.name == "MyPane" && $0.category == .preferencePanes && $0.requiresElevatedPermissions })
    }

    // 25. Mach-O architecture detection on Universal binary
    func testMachOArchitectureDetection() throws {
        let uninstaller = AppUninstallerService()
        let selfApp = URL(fileURLWithPath: "/Applications/MacHide.app")
        if FileManager.default.fileExists(atPath: selfApp.path) {
            try expectEqual(uninstaller.detectAppArchitecture(at: selfApp), .universal)
        }
    }

    // 26. Duplicate Files SHA-256 scanner
    func testDuplicateFilesScanner() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let dupDir = try makeFolder("Duplicates")
        let payload = String(repeating: "A", count: 2048)
        _ = try makeFile("Duplicates/copy1.bin", contents: payload)
        _ = try makeFile("Duplicates/copy2.bin", contents: payload)
        _ = try makeFile("Duplicates/unique.bin", contents: String(repeating: "B", count: 2048))

        let cleaner = JunkCleanerService()
        let groups = cleaner.scanDuplicates(in: dupDir, minimumBytes: 1024)
        try expectEqual(groups.count, 1)
        try expectEqual(groups[0].files.count, 2)
        try expectEqual(groups[0].potentialSavings, 2048)
    }

    // 27. Browser/IDE Extensions & System Health Snapshot
    func testExtensionsAndHealthSnapshot() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let fakeHome = try makeFolder("ExtHome")

        _ = try makeFile(
            "ExtHome/Library/Application Support/Google/Chrome/Default/Extensions/abcdefg/1.2.0/manifest.json",
            contents: "{\"name\":\"Demo Chrome Ext\",\"version\":\"1.2.0\"}"
        )
        _ = try makeFile(
            "ExtHome/.vscode/extensions/demo.theme-1.0.0/package.json",
            contents: "{\"displayName\":\"Demo VSCode Theme\",\"version\":\"1.0.0\"}"
        )

        let toolkit = SystemToolkitService()
        let extensions = toolkit.scanExtensions(homeDirectory: fakeHome)
        try expectEqual(extensions.count, 2)
        try expectTrue(extensions.contains { $0.host == .chrome && $0.name == "Demo Chrome Ext" })
        try expectTrue(extensions.contains { $0.host == .vscode && $0.name == "Demo VSCode Theme" })

        let health = toolkit.captureHealthSnapshot()
        try expectTrue(health.memoryTotalBytes > 0)
        try expectTrue(health.diskTotalBytes > 0)
    }

    // 28. Space Lens & Smart Scan
    func testSpaceLensAndSmartScan() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let root = try makeFolder("SpaceRoot")
        _ = try makeFile("SpaceRoot/BigFolder/data.bin", contents: String(repeating: "X", count: 3000))
        _ = try makeFile("SpaceRoot/SmallFile.txt", contents: String(repeating: "Y", count: 1000))

        let cleaner = JunkCleanerService()
        let entries = cleaner.scanSpaceLens(in: root)
        try expectEqual(entries.count, 2)
        try expectEqual(entries[0].name, "BigFolder")
        try expectTrue(entries[0].isDirectory)
        try expectTrue(entries[0].shareOfParent > 0.7)

        let fakeHome = try makeFolder("SmartHome")
        _ = try makeFile("SmartHome/Library/Caches/com.demo.cache/item.dat", contents: "cache")
        _ = try makeFile("SmartHome/Downloads/Installer.dmg", contents: "dmg")
        let report = cleaner.runSmartScan(uninstallerService: AppUninstallerService(), homeDirectory: fakeHome)
        try expectTrue(report.junkBytes > 0)
        try expectTrue(report.installersBytes > 0)
    }

    // 29. Code Signature & Gatekeeper Quarantine inspection
    func testCodeSignatureAndQuarantineInspection() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let dummyApp = try makeFolder("Unsigned.app")
        let uninstaller = AppUninstallerService()
        let sig = uninstaller.inspectCodeSignature(at: dummyApp)
        try expectEqual(sig.status, .unsigned)
        try expectFalse(uninstaller.hasQuarantineAttribute(at: dummyApp))
    }

    // 30. Battery health parser, Homebrew discovery, and Auto-Clean older-than
    func testBatteryHealthHomebrewAndAutoClean() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let toolkit = SystemToolkitService()
        let sampleIOReg = """
        "CycleCount" = 42
        "AppleRawMaxCapacity" = 4500
        "DesignCapacity" = 5000
        "CurrentCapacity" = 88
        "IsCharging" = Yes
        """
        let batt = toolkit.parseBatteryIOReg(sampleIOReg)
        try expectEqual(batt?.cycleCount, 42)
        try expectEqual(batt?.maxCapacityPercent, 90)
        try expectEqual(batt?.currentChargePercent, 88)
        try expectTrue(batt?.isCharging == true)
        try expectEqual(batt?.condition, "Normal")

        let desktopIOReg = """
        "BatteryInstalled" = No
        "MaxCapacity" = 0
        "CycleCount" = 0
        """
        try expectTrue(toolkit.parseBatteryIOReg(desktopIOReg) == nil)

        let cleanDir = try makeFolder("OldClean")
        let oldFile = try makeFile("OldClean/old.dmg", contents: "old")
        let newFile = try makeFile("OldClean/new.dmg", contents: "new")
        let oldDate = Date().addingTimeInterval(-40 * 24 * 60 * 60)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: oldFile.path)

        let cleaner = JunkCleanerService()
        let res = cleaner.cleanItemsOlderThan(days: 30, in: cleanDir, extensions: ["dmg"], permanentlyDelete: true)
        try expectEqual(res.trashedPaths.count, 1)
        try expectFalse(FileManager.default.fileExists(atPath: oldFile.path))
        try expectTrue(FileManager.default.fileExists(atPath: newFile.path))
    }

    // 31. Secure File Shredder, Homebrew Cask detection, and Storage Alerts
    func testShredderCaskDetectionAndStorageAlerts() throws {
        try setUpTempDir(); defer { tearDownTempDir() }

        let secretFile = try makeFile("secret.env", contents: "SECRET_TOKEN=12345")
        let cleaner = JunkCleanerService()
        let shredRes = cleaner.shredItems(urls: [secretFile], protectedDirectories: [])
        try expectEqual(shredRes.succeededPaths.count, 1)
        try expectFalse(FileManager.default.fileExists(atPath: secretFile.path))

        // Protected path must be refused
        let protectedRes = cleaner.shredItems(
            urls: [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")],
            protectedDirectories: AppSettings.defaultProtectedDirectories
        )
        try expectEqual(protectedRes.failures.count, 1)

        // Homebrew Caskroom detection
        let caskroom = try makeFolder("Caskroom")
        _ = try makeFolder("Caskroom/visual-studio-code/1.95.0/Visual Studio Code.app")
        let uninstaller = AppUninstallerService()
        let detected = uninstaller.detectHomebrewCask(
            for: "Visual Studio Code",
            bundleURL: URL(fileURLWithPath: "/Applications/Visual Studio Code.app"),
            caskroomPaths: [caskroom.path]
        )
        try expectEqual(detected, "visual-studio-code")

        // Storage alerts check (should not crash and returns array)
        let alerts = SystemToolkitService().checkStorageAlerts(lowDiskGB: 1, largeTrashGB: 1000, homeDirectory: tempRoot)
        try expectTrue(alerts.isEmpty)
    }

    // 32. File Lock (uchg), App Settings Backup (.zip), and CPU/Uptime health
    func testFileLockAppBackupAndCPULoad() throws {
        try setUpTempDir(); defer { tearDownTempDir() }

        let lockFile = try makeFile("config.env", contents: "KEY=VAL")
        try itemService.setLocked(true, at: lockFile, protectedDirectories: [])
        try expectTrue(itemService.isLocked(at: lockFile))
        try itemService.setLocked(false, at: lockFile, protectedDirectories: [])
        try expectFalse(itemService.isLocked(at: lockFile))

        let prefFile = try makeFile("FakePrefs/com.example.demo.plist", contents: "plist")
        let zipURL = tempRoot.appendingPathComponent("DemoBackup.zip")
        let app = InstalledAppInfo(
            name: "Demo",
            bundleIdentifier: "com.example.demo",
            version: "1.0",
            bundleURL: tempRoot.appendingPathComponent("Demo.app"),
            bundleSize: 100,
            isSystemApp: false,
            isRunning: false,
            associatedItems: [
                AppAssociatedItem(url: prefFile, category: .preferences, size: 5)
            ]
        )
        let uninstaller = AppUninstallerService()
        let saved = try uninstaller.backupAppSettings(for: app, destinationURL: zipURL)
        try expectTrue(FileManager.default.fileExists(atPath: saved.path))

        let snap = SystemToolkitService().captureHealthSnapshot()
        try expectTrue(snap.uptimeSeconds > 0)
    }

    // 33. Total Space Freed persistence in SettingsStore
    func testTotalBytesFreedPersistence() throws {
        let suiteName = "com.machide.tests.freed.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(userDefaults: defaults)
        var settings = store.load()
        try expectEqual(settings.totalBytesFreed, 0)
        settings.totalBytesFreed += 1_048_576
        store.save(settings)

        let reloaded = store.load()
        try expectEqual(reloaded.totalBytesFreed, 1_048_576)
    }

    // 34. Memory Breakdown & Diagnostic Report Markdown generation
    func testMemoryBreakdownAndDiagnosticReport() throws {
        let toolkit = SystemToolkitService()
        let health = toolkit.captureHealthSnapshot()
        try expectTrue(health.memoryActiveBytes > 0)
        try expectTrue(health.memoryWiredBytes > 0)

        let report = toolkit.generateDiagnosticReportMarkdown(
            health: health,
            battery: nil,
            installedAppsCount: 12,
            backgroundAgentsCount: 4,
            totalBytesFreed: 2_097_152
        )
        try expectTrue(report.contains("# MacPulse Diagnostic Report"))
        try expectTrue(report.contains("Memory Breakdown"))
        try expectTrue(report.contains("Discovered Apps:** 12"))
    }

    // 35. RemoveMacAI-inspired System Tweaks, AI Assets, and Time Machine Snapshot parsing
    func testSystemTweaksAIAssetsAndSnapshots() throws {
        try setUpTempDir(); defer { tearDownTempDir() }
        let fakeHome = try makeFolder("AIHome")
        let fakeSysLib = try makeFolder("AISysLib")

        _ = try makeFile("AIHome/Library/Caches/com.apple.generativeexperiences/model.bin", contents: "weights")
        _ = try makeFile("AISysLib/AssetsV2/com_apple_MobileAsset_UAF_FM_GenerativeModels/asset.dat", contents: "fm")

        let tweaksService = SystemTweaksService()
        let assets = tweaksService.scanAIAssets(homeDirectory: fakeHome, systemLibrary: fakeSysLib)
        try expectEqual(assets.count, 2)
        try expectTrue(assets.contains { !$0.requiresAdmin && $0.name == "Generative Experiences Cache" })
        try expectTrue(assets.contains { $0.requiresAdmin })

        let profileXML = tweaksService.generateAppleIntelligenceBlockProfile()
        try expectTrue(profileXML.contains("allowWritingTools"))
        try expectTrue(profileXML.contains("com.macpulse.profile.disable-ai"))

        let sampleTM = """
        Snapshots for disk /:
        com.apple.TimeMachine.2026-12-27-101500.local
        com.apple.TimeMachine.2026-12-28-041200.local
        """
        let snaps = tweaksService.parseTimeMachineSnapshots(sampleTM)
        try expectEqual(snaps.count, 2)
        try expectEqual(snaps[0].dateLabel, "2026-12-27-101500")
    }

    @MainActor
    public func runAll() -> (passed: Int, failed: [(String, String)]) {
        let tests: [(String, () throws -> Void)] = [
            ("testGlobalFinderVisibilityPreference", testGlobalFinderVisibilityPreference),
            ("testIndividualFileHiding", testIndividualFileHiding),
            ("testIndividualFolderHiding", testIndividualFolderHiding),
            ("testFileUnhide", testFileUnhide),
            ("testFolderUnhide", testFolderUnhide),
            ("testDotPrefixedDetectionAndExplicitRename", testDotPrefixedDetectionAndExplicitRename),
            ("testPermissionDeniedAndProtectedLocationHandling", testPermissionDeniedAndProtectedLocationHandling),
            ("testRecursiveOperationSafety", testRecursiveOperationSafety),
            ("testSymbolicLinkHandling", testSymbolicLinkHandling),
            ("testPathsWithSpacesAndSpecialCharacters", testPathsWithSpacesAndSpecialCharacters),
            ("testBulkOperations", testBulkOperations),
            ("testUndoFunctionality", testUndoFunctionality),
            ("testFailureRecovery", testFailureRecovery),
            ("testRestartPersistenceAndFallback", testRestartPersistenceAndFallback),
            ("testFolderWatcherAppliesToExistingAndFutureFiles", testFolderWatcherAppliesToExistingAndFutureFiles),
            ("testExportImportProfileAndHistoryCSV", testExportImportProfileAndHistoryCSV),
            ("testHomeDirectoryAndUserRootFolderProtections", testHomeDirectoryAndUserRootFolderProtections),
            ("testArrangeOpenFinderWindowsByName", testArrangeOpenFinderWindowsByName),
            ("testAppUninstallerDiscoveryLeftoversResetAndUninstall", testAppUninstallerDiscoveryLeftoversResetAndUninstall),
            ("testScanSummaryBSDHiddenCounts", testScanSummaryBSDHiddenCounts),
            ("testBOMReceiptAndOrphanedLeftoversScanner", testBOMReceiptAndOrphanedLeftoversScanner),
            ("testBackgroundAgentsDiscovery", testBackgroundAgentsDiscovery),
            ("testJunkCleanerAndLargeFilesScanner", testJunkCleanerAndLargeFilesScanner),
            ("testSystemPluginsDiscovery", testSystemPluginsDiscovery),
            ("testMachOArchitectureDetection", testMachOArchitectureDetection),
            ("testDuplicateFilesScanner", testDuplicateFilesScanner),
            ("testExtensionsAndHealthSnapshot", testExtensionsAndHealthSnapshot),
            ("testSpaceLensAndSmartScan", testSpaceLensAndSmartScan),
            ("testCodeSignatureAndQuarantineInspection", testCodeSignatureAndQuarantineInspection),
            ("testBatteryHealthHomebrewAndAutoClean", testBatteryHealthHomebrewAndAutoClean),
            ("testShredderCaskDetectionAndStorageAlerts", testShredderCaskDetectionAndStorageAlerts),
            ("testFileLockAppBackupAndCPULoad", testFileLockAppBackupAndCPULoad),
            ("testTotalBytesFreedPersistence", testTotalBytesFreedPersistence),
            ("testMemoryBreakdownAndDiagnosticReport", testMemoryBreakdownAndDiagnosticReport),
            ("testSystemTweaksAIAssetsAndSnapshots", testSystemTweaksAIAssetsAndSnapshots)
        ]

        var passed = 0
        var failed: [(String, String)] = []

        for (name, test) in tests {
            do {
                try test()
                passed += 1
                print("PASS: \(name)")
            } catch {
                failed.append((name, "\(error)"))
                print("FAIL: \(name) -> \(error)")
            }
        }
        return (passed, failed)
    }
}

#if canImport(XCTest)
final class MacHideXCTests: XCTestCase {
    @MainActor
    func testAllMacHideSuites() {
        let suite = MacHideTestSuite()
        let result = suite.runAll()
        XCTAssertTrue(result.failed.isEmpty, "Failed tests: \(result.failed)")
    }
}
#endif
