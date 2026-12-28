import Foundation
import Combine

/// Confirmation request presented before potentially impactful or recursive operations.
public struct PendingOperationConfirmation: Identifiable, Sendable {
    public let id = UUID()
    public let title: String
    public let message: String
    public let confirmButtonTitle: String
    public let isDestructiveStyle: Bool
    public let onConfirm: @MainActor @Sendable () -> Void

    private var smartScanTask: Task<Void, Never>?
    private var spaceLensTask: Task<Void, Never>?
    private var bannerDismissTask: Task<Void, Never>?

    public init(
        title: String,
        message: String,
        confirmButtonTitle: String,
        isDestructiveStyle: Bool = false,
        onConfirm: @escaping @MainActor @Sendable () -> Void
    ) {
        self.title = title
        self.message = message
        self.confirmButtonTitle = confirmButtonTitle
        self.isDestructiveStyle = isDestructiveStyle
        self.onConfirm = onConfirm
    }
}

/// Root MVVM ViewModel coordinating MacHide's visibility engines, scanning, history, and settings.
@MainActor
public final class AppViewModel: ObservableObject {
    @Published public var selectedSidebarItem: SidebarItem = .dashboard
    @Published public var settings: AppSettings
    @Published public var currentDirectoryURL: URL
    @Published public var scannedItems: [FileItem] = []
    @Published public var scanSummary: ScanSummary
    @Published public var finderShowAllFiles: Bool = false
    @Published public var activityHistory: [ActivityRecord] = []
    @Published public var folderRules: [FolderVisibilityRule] = []
    @Published public var installedApps: [InstalledAppInfo] = []
    @Published public var orphanedLeftovers: [OrphanedLeftoverItem] = []
    @Published public var backgroundAgents: [BackgroundAgentItem] = []
    @Published public var junkItems: [JunkItem] = []
    @Published public var largeFiles: [LargeFileItem] = []
    @Published public var duplicateGroups: [DuplicateGroup] = []
    @Published public var systemPlugins: [SystemPluginItem] = []
    @Published public var browserExtensions: [BrowserExtensionItem] = []
    @Published public var spaceLensEntries: [SpaceLensEntry] = []
    @Published public var smartScanReport: SmartScanReport?
    @Published public var homebrewPackages: [HomebrewPackageItem] = []
    @Published public var systemTweaks: [SystemTweakItem] = []
    @Published public var aiAssets: [AIAssetItem] = []
    @Published public var timeMachineSnapshots: [TimeMachineSnapshotItem] = []
    @Published public var healthSnapshot: SystemHealthSnapshot?
    @Published public var batteryHealth: BatteryHealthInfo?
    @Published public var largeFilesScanURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    @Published public var duplicatesScanURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    @Published public var spaceLensURL: URL = FileManager.default.homeDirectoryForCurrentUser
    @Published public var isScanning: Bool = false
    @Published public var isScanningApps: Bool = false
    @Published public var isScanningOrphans: Bool = false
    @Published public var isScanningAgents: Bool = false
    @Published public var isScanningJunk: Bool = false
    @Published public var isScanningLargeFiles: Bool = false
    @Published public var isScanningDuplicates: Bool = false
    @Published public var isScanningPlugins: Bool = false
    @Published public var isScanningExtensions: Bool = false
    @Published public var isScanningSpaceLens: Bool = false
    @Published public var isRunningSmartScan: Bool = false
    @Published public var isScanningBrew: Bool = false
    @Published public var isScanningTweaks: Bool = false
    @Published public var isScanningAIAssets: Bool = false
    @Published public var isScanningSnapshots: Bool = false
    @Published public var isPerformingOperation: Bool = false
    @Published public var operationProgressText: String?
    @Published public var statusBannerMessage: String?
    @Published public var statusBannerIsError: Bool = false
    @Published public var pendingConfirmation: PendingOperationConfirmation?
    @Published public var showCommandPalette: Bool = false

    public let finderService: FinderVisibilityService
    public let itemService: ItemVisibilityService
    public let scannerService: DirectoryScannerService
    public let historyService: ActivityHistoryService
    public let safetyGuard: SafetyGuardService
    public let settingsStore: SettingsStore
    public let launchAtLoginService: LaunchAtLoginService
    public let folderWatcherService: FolderWatcherService
    public let hotkeyService: GlobalHotkeyService
    public let exportImportService: ExportImportService
    public let uninstallerService: AppUninstallerService
    public let backgroundAgentsService: BackgroundAgentsService
    public let junkCleanerService: JunkCleanerService
    public let systemToolkitService: SystemToolkitService
    public let systemTweaksService: SystemTweaksService

    private var smartScanTask: Task<Void, Never>?
    private var spaceLensTask: Task<Void, Never>?
    private var bannerDismissTask: Task<Void, Never>?

    public init(
        finderService: FinderVisibilityService = FinderVisibilityService(),
        itemService: ItemVisibilityService = ItemVisibilityService(),
        scannerService: DirectoryScannerService = DirectoryScannerService(),
        historyService: ActivityHistoryService = ActivityHistoryService(),
        safetyGuard: SafetyGuardService = SafetyGuardService(),
        settingsStore: SettingsStore = SettingsStore(),
        launchAtLoginService: LaunchAtLoginService = LaunchAtLoginService(),
        folderWatcherService: FolderWatcherService = FolderWatcherService(),
        hotkeyService: GlobalHotkeyService = GlobalHotkeyService(),
        exportImportService: ExportImportService = ExportImportService(),
        uninstallerService: AppUninstallerService = AppUninstallerService(),
        backgroundAgentsService: BackgroundAgentsService = BackgroundAgentsService(),
        junkCleanerService: JunkCleanerService = JunkCleanerService(),
        systemToolkitService: SystemToolkitService = SystemToolkitService(),
        systemTweaksService: SystemTweaksService = SystemTweaksService()
    ) {
        self.finderService = finderService
        self.itemService = itemService
        self.scannerService = scannerService
        self.historyService = historyService
        self.safetyGuard = safetyGuard
        self.settingsStore = settingsStore
        self.launchAtLoginService = launchAtLoginService
        self.folderWatcherService = folderWatcherService
        self.hotkeyService = hotkeyService
        self.exportImportService = exportImportService
        self.uninstallerService = uninstallerService
        self.backgroundAgentsService = backgroundAgentsService
        self.junkCleanerService = junkCleanerService
        self.systemToolkitService = systemToolkitService
        self.systemTweaksService = systemTweaksService

        var loadedSettings = settingsStore.load()
        var initialURL = URL(fileURLWithPath: loadedSettings.defaultScanDirectoryPath)
        var isDir: ObjCBool = false
        if !FileManager.default.fileExists(atPath: initialURL.path, isDirectory: &isDir) || !isDir.boolValue {
            initialURL = FileManager.default.homeDirectoryForCurrentUser
            loadedSettings.defaultScanDirectoryPath = initialURL.path
        }

        self.settings = loadedSettings
        self.currentDirectoryURL = initialURL
        self.scanSummary = ScanSummary(directoryURL: initialURL)
        self.activityHistory = historyService.loadHistory()
        self.folderRules = folderWatcherService.loadRules()
    }

    public func bootstrap() {
        if launchAtLoginService.isAvailableInCurrentContext {
            settings.launchAtLogin = launchAtLoginService.isEnabled()
        }
        refreshFinderStatus()
        scanCurrentDirectory()
        startFolderWatchers()
        syncGlobalHotkey()
        refreshHealthSnapshot()
        runAutoCleanIfEnabled()
        checkStorageAlertsIfEnabled()
    }

    public func syncGlobalHotkey() {
        if settings.enableGlobalHotkey {
            hotkeyService.registerToggleShortcut { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.setGlobalFinderVisibility(!self.finderShowAllFiles)
                }
            }
        } else {
            hotkeyService.unregister()
        }
    }

    // MARK: - Export & Import

    public func exportProfile(to url: URL) {
        do {
            let profile = MacHideProfile(settings: settings, folderRules: folderRules)
            try exportImportService.exportProfile(profile, to: url)
            showBanner("Exported MacHide profile to '\(url.lastPathComponent)'.", isError: false)
        } catch {
            showBanner("Failed to export profile: \(error.localizedDescription)", isError: true)
        }
    }

    public func importProfile(from url: URL) {
        do {
            let profile = try exportImportService.importProfile(from: url)
            settings = profile.settings
            folderRules = profile.folderRules
            saveSettings()
            folderWatcherService.saveRules(folderRules)
            startFolderWatchers()
            syncGlobalHotkey()
            scanCurrentDirectory()
            showBanner("Imported profile (\(folderRules.count) folder rule(s)).", isError: false)
        } catch {
            showBanner("Failed to import profile: \(error.localizedDescription)", isError: true)
        }
    }

    public func exportHistoryJSON(to url: URL) {
        do {
            try exportImportService.exportActivityHistoryAsJSON(activityHistory, to: url)
            showBanner("Exported activity history JSON.", isError: false)
        } catch {
            showBanner("Export failed: \(error.localizedDescription)", isError: true)
        }
    }

    public func exportHistoryCSV(to url: URL) {
        do {
            try exportImportService.exportActivityHistoryAsCSV(activityHistory, to: url)
            showBanner("Exported activity history CSV.", isError: false)
        } catch {
            showBanner("Export failed: \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Folder Rules & Background Watching

    public func startFolderWatchers() {
        folderWatcherService.startWatching(
            rules: folderRules,
            protectedDirectories: settings.protectedDirectories
        ) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.scanCurrentDirectory()
            }
        }
    }

    public func addOrUpdateFolderRule(
        directoryURL: URL,
        targetKind: FolderVisibilityRule.TargetKind,
        hide: Bool,
        recursive: Bool
    ) {
        let cleanPath = directoryURL.standardizedFileURL.path
        folderRules.removeAll { $0.directoryPath == cleanPath && $0.targetKind == targetKind }
        let rule = FolderVisibilityRule(
            directoryPath: cleanPath,
            targetKind: targetKind,
            hide: hide,
            recursive: recursive
        )
        folderRules.insert(rule, at: 0)
        folderWatcherService.saveRules(folderRules)
        startFolderWatchers()
    }

    public func removeFolderRule(_ rule: FolderVisibilityRule) {
        folderRules.removeAll { $0.id == rule.id }
        folderWatcherService.saveRules(folderRules)
        startFolderWatchers()
        showBanner("Removed auto-apply rule for '\(URL(fileURLWithPath: rule.directoryPath).lastPathComponent)'.", isError: false)
    }

    // MARK: - Scanning & Navigation

    public func navigateTo(_ url: URL) {
        currentDirectoryURL = url
        scanCurrentDirectory()
    }

    public func navigateUp() {
        let parent = currentDirectoryURL.deletingLastPathComponent()
        if parent.path != currentDirectoryURL.path {
            navigateTo(parent)
        }
    }

    public func scanCurrentDirectory(recursive: Bool = false) {
        let targetURL = currentDirectoryURL
        let followSymlinks = settings.followSymbolicLinksRecursively
        let protectedDirs = settings.protectedDirectories
        let scanner = scannerService

        isScanning = true
        operationProgressText = "Scanning \(targetURL.lastPathComponent)..."

        Task { [weak self] in
            let result: Result<[FileItem], Error> = await Task.detached(priority: .userInitiated) {
                Result {
                    try scanner.scanDirectory(
                        at: targetURL,
                        recursive: recursive,
                        followSymlinks: followSymlinks,
                        protectedDirectories: protectedDirs
                    )
                }
            }.value

            guard let self else { return }
            self.isScanning = false
            self.operationProgressText = nil

            switch result {
            case .success(let items):
                // Only apply if user hasn't navigated away while scanning
                if self.currentDirectoryURL == targetURL {
                    self.scannedItems = items
                    self.scanSummary = ScanSummary.from(items: items, directoryURL: targetURL)
                }
            case .failure(let error):
                self.showBanner(error.localizedDescription, isError: true)
            }
        }
    }

    // MARK: - Global Finder Visibility

    public func refreshFinderStatus() {
        do {
            finderShowAllFiles = try finderService.readShowAllFiles()
        } catch {
            showBanner(error.localizedDescription, isError: true)
        }
    }

    public func setGlobalFinderVisibility(_ showAll: Bool) {
        isPerformingOperation = true
        defer { isPerformingOperation = false }

        do {
            let previousState = try finderService.readShowAllFiles()
            let result = try finderService.setShowAllFiles(
                showAll,
                refreshFinderIfChanged: settings.autoRefreshFinderOnGlobalChange
            )
            finderShowAllFiles = showAll

            if result.changed {
                let record = ActivityRecord(
                    operationType: showAll ? .globalFinderShow : .globalFinderHide,
                    summary: showAll
                        ? "Enabled global Finder hidden items visibility (AppleShowAllFiles = YES)"
                        : "Disabled global Finder hidden items visibility (AppleShowAllFiles = NO)",
                    targetPaths: ["com.apple.finder AppleShowAllFiles"],
                    outcome: .succeeded,
                    undoSteps: [
                        ActivityRecord.UndoStep(
                            kind: .setGlobalFinderVisibility,
                            targetPath: "com.apple.finder AppleShowAllFiles",
                            previousGlobalFinderShowAll: previousState
                        )
                    ]
                )
                recordActivity(record)
                if settings.autoArrangeFinderIconsByName {
                    let finder = finderService
                    Task.detached(priority: .utility) {
                        try? await Task.sleep(nanoseconds: 450_000_000)
                        finder.arrangeOpenFinderWindowsByName()
                    }
                }
                let refreshNote = result.refreshedFinder ? " Finder refreshed." : ""
                showBanner("Global Finder visibility updated.\(refreshNote)", isError: false)
            } else {
                showBanner("Finder visibility is already \(showAll ? "showing" : "hiding") hidden items.", isError: false)
            }
        } catch {
            let record = ActivityRecord(
                operationType: showAll ? .globalFinderShow : .globalFinderHide,
                summary: "Failed to update global Finder visibility",
                targetPaths: ["com.apple.finder AppleShowAllFiles"],
                outcome: .failed,
                errorDetails: [error.localizedDescription]
            )
            recordActivity(record)
            showBanner(error.localizedDescription, isError: true)
        }
    }

    public func refreshFinderManually() {
        do {
            try finderService.refreshFinder()
            if settings.autoArrangeFinderIconsByName {
                let finder = finderService
                Task.detached(priority: .utility) {
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    finder.arrangeOpenFinderWindowsByName()
                }
            }
            showBanner("Finder refreshed.", isError: false)
        } catch {
            showBanner(error.localizedDescription, isError: true)
        }
    }

    public func arrangeFinderIconsManually() {
        let finder = finderService
        Task.detached(priority: .userInitiated) {
            finder.arrangeOpenFinderWindowsByName()
        }
        showBanner("Arranged open Finder icon views serially by name.", isError: false)
    }

    // MARK: - Dashboard File/Folder Quick Actions

    public func setVisibilityForScannedItems(
        hide: Bool,
        filesOnly: Bool = false,
        foldersOnly: Bool = false,
        recursive: Bool = false,
        watchFutureItems: Bool = false
    ) {
        let targetKind: FolderVisibilityRule.TargetKind = filesOnly ? .filesOnly : (foldersOnly ? .foldersOnly : .allItems)
        let dirURL = currentDirectoryURL

        if recursive {
            let noun = filesOnly ? "files" : (foldersOnly ? "folders" : "items")
            let actionWord = hide ? "Hide" : "Show"
            let executeRecursive: @MainActor @Sendable () -> Void = { [weak self] in
                guard let self else { return }
                if watchFutureItems {
                    self.addOrUpdateFolderRule(
                        directoryURL: dirURL,
                        targetKind: targetKind,
                        hide: hide,
                        recursive: true
                    )
                }
                let rule = FolderVisibilityRule(
                    directoryPath: dirURL.standardizedFileURL.path,
                    targetKind: targetKind,
                    hide: hide,
                    recursive: true
                )
                let protectedDirs = self.settings.protectedDirectories
                let watcher = self.folderWatcherService
                self.isPerformingOperation = true
                self.operationProgressText = "\(actionWord) \(noun) across entire directory..."

                Task { [weak self] in
                    let result = await Task.detached(priority: .userInitiated) {
                        watcher.applyRule(rule, protectedDirectories: protectedDirs)
                    }.value
                    guard let self else { return }
                    self.isPerformingOperation = false
                    self.operationProgressText = nil

                    let summary = "\(actionWord) \(noun) recursively in \(dirURL.lastPathComponent) (\(result.succeededPaths.count) updated, \(result.failures.count) failed)"
                    self.recordActivity(ActivityRecord(
                        operationType: hide ? .bulkHide : .bulkShow,
                        summary: summary,
                        targetPaths: [dirURL.path],
                        outcome: result.outcome,
                        errorDetails: result.failures.map { "\($0.path): \($0.reason)" },
                        undoSteps: result.undoSteps
                    ))
                    self.scanCurrentDirectory()
                    self.showBanner(summary, isError: !result.failures.isEmpty)
                }
            }

            pendingConfirmation = PendingOperationConfirmation(
                title: "\(actionWord) All \(noun.capitalized) Recursively?",
                message: "This will \(hide ? "hide" : "show") all matching \(noun) in '\(dirURL.lastPathComponent)' and every subfolder\(watchFutureItems ? ", and keep watching for future \(noun)" : "").",
                confirmButtonTitle: "\(actionWord) Entirely",
                isDestructiveStyle: true,
                onConfirm: executeRecursive
            )
            return
        }

        let targets = scannedItems.filter { item in
            if item.isProtectedLocation || item.isSystemManaged { return false }
            if filesOnly && item.itemType != .file { return false }
            if foldersOnly && item.itemType != .folder { return false }
            // Dot-prefixed items are already hidden by macOS; avoid adding redundant BSD hidden flags in bulk hide.
            if hide && item.visibilityStatus.isDotPrefixed { return false }
            // Only act on items whose BSD flag needs changing
            return item.visibilityStatus.hasBSDFlag != hide
        }

        guard !targets.isEmpty else {
            if watchFutureItems {
                addOrUpdateFolderRule(directoryURL: dirURL, targetKind: targetKind, hide: hide, recursive: false)
            }
            if !hide {
                let dotPrefixed = scannedItems.filter { item in
                    if filesOnly && item.itemType != .file { return false }
                    if foldersOnly && item.itemType != .folder { return false }
                    return item.visibilityStatus.isDotPrefixed
                }
                if !dotPrefixed.isEmpty && !finderShowAllFiles {
                    pendingConfirmation = PendingOperationConfirmation(
                        title: "Dot-Prefixed Items Detected",
                        message: "\(dotPrefixed.count) item(s) (such as .env or .htaccess) are hidden by their leading dot (.). Clearing BSD flags does not reveal dot-prefixed items in Finder. Enable Global Finder Visibility (Show All Hidden Items) to view them in Finder without renaming?",
                        confirmButtonTitle: "Show All in Finder",
                        onConfirm: { [weak self] in
                            self?.setGlobalFinderVisibility(true)
                        }
                    )
                    return
                }
            }
            showBanner(watchFutureItems ? "Watcher rule saved for future items in '\(dirURL.lastPathComponent)'." : "No matching items in '\(dirURL.lastPathComponent)' need to be updated.", isError: false)
            return
        }

        let noun = filesOnly ? "files" : (foldersOnly ? "folders" : "items")
        let actionWord = hide ? "Hide" : "Show"

        let execute: @MainActor @Sendable () -> Void = { [weak self] in
            guard let self else { return }
            if watchFutureItems {
                self.addOrUpdateFolderRule(directoryURL: dirURL, targetKind: targetKind, hide: hide, recursive: false)
            }
            self.executeVisibilityChange(
                urls: targets.map(\.url),
                hide: hide,
                recursive: false,
                operationType: hide ? .bulkHide : .bulkShow,
                summaryPrefix: "\(actionWord) \(noun) in \(dirURL.lastPathComponent)"
            )
        }

        let isHomeDirectory = dirURL.standardizedFileURL.path == FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if settings.confirmBeforeBulkOperations || (isHomeDirectory && hide) {
            let homeWarning = (isHomeDirectory && hide)
                ? " Warning: You are modifying your Home directory directly; protected system/user folders are skipped."
                : ""
            pendingConfirmation = PendingOperationConfirmation(
                title: "\(actionWord) \(targets.count) \(noun)?",
                message: "This will update the BSD hidden flag (chflags \(hide ? "hidden" : "nohidden")) on \(targets.count) \(noun) in '\(currentDirectoryURL.lastPathComponent)'. Filenames will not be modified.\(homeWarning)",
                confirmButtonTitle: "\(actionWord) \(targets.count) \(noun)",
                isDestructiveStyle: isHomeDirectory && hide,
                onConfirm: execute
            )
        } else {
            execute()
        }
    }

    // MARK: - Individual & Bulk Visibility Execution

    public func executeVisibilityChange(
        urls: [URL],
        hide: Bool,
        recursive: Bool,
        operationType: ActivityRecord.OperationType? = nil,
        summaryPrefix: String? = nil
    ) {
        guard !urls.isEmpty else { return }

        let runOperation: @MainActor @Sendable () -> Void = { [weak self] in
            guard let self else { return }
            let followSymlinks = self.settings.followSymbolicLinksRecursively
            let protectedDirs = self.settings.protectedDirectories
            let service = self.itemService

            self.isPerformingOperation = true
            self.operationProgressText = "\(hide ? "Hiding" : "Showing") \(urls.count) item(s)\(recursive ? " recursively" : "")..."

            Task { [weak self] in
                let result = await Task.detached(priority: .userInitiated) {
                    service.applyVisibility(
                        to: urls,
                        hide: hide,
                        recursive: recursive,
                        followSymlinks: followSymlinks,
                        protectedDirectories: protectedDirs
                    )
                }.value

                guard let self else { return }
                self.isPerformingOperation = false
                self.operationProgressText = nil

                let opType: ActivityRecord.OperationType = operationType ?? (
                    urls.count == 1 && !recursive
                        ? (hide ? .hideItem : .showItem)
                        : (hide ? .bulkHide : .bulkShow)
                )

                let actionLabel = hide ? "Hid" : "Unhid"
                let prefix = summaryPrefix ?? "\(actionLabel) \(result.succeededPaths.count) item(s)"
                let summary = result.failures.isEmpty
                    ? "\(prefix) (\(result.succeededPaths.count) succeeded)"
                    : "\(prefix) (\(result.succeededPaths.count) succeeded, \(result.failures.count) failed)"

                let record = ActivityRecord(
                    operationType: opType,
                    summary: summary,
                    targetPaths: urls.map(\.path),
                    outcome: result.outcome,
                    errorDetails: result.failures.map { "\($0.path): \($0.reason)" },
                    undoSteps: result.undoSteps
                )
                self.recordActivity(record)
                self.scanCurrentDirectory()

                if self.settings.autoArrangeFinderIconsByName && !result.succeededPaths.isEmpty {
                    let finder = self.finderService
                    let parentDirs = Set(urls.map { $0.deletingLastPathComponent() })
                    Task.detached(priority: .utility) {
                        for dir in parentDirs {
                            finder.arrangeFinderFolderByName(at: dir)
                        }
                        finder.arrangeOpenFinderWindowsByName()
                    }
                }

                if result.failures.isEmpty {
                    let hasDotPrefixed = !hide && urls.contains { $0.lastPathComponent.hasPrefix(".") }
                    if hasDotPrefixed && !self.finderShowAllFiles {
                        self.showBanner("\(summary). Note: dot-prefixed items (.env, .htaccess) also require 'Show All Hidden Items' in Dashboard or 'Rename to Unhide' to appear in Finder.", isError: false)
                    } else {
                        self.showBanner(summary, isError: false)
                    }
                } else {
                    self.showBanner("\(summary). Check Activity History for details.", isError: true)
                }
            }
        }

        if recursive {
            pendingConfirmation = PendingOperationConfirmation(
                title: "Confirm Recursive Operation",
                message: "You are about to recursively \(hide ? "hide" : "show") \(urls.count) selected item(s) and all nested contents. Symbolic links will \(settings.followSymbolicLinksRecursively ? "be followed" : "NOT be followed").",
                confirmButtonTitle: "Apply Recursively",
                isDestructiveStyle: true,
                onConfirm: runOperation
            )
        } else {
            runOperation()
        }
    }

    public func requestRenameToUnhide(item: FileItem) {
        let decision = safetyGuard.evaluateRenameToUnhide(
            for: item.url,
            protectedDirectories: settings.protectedDirectories
        )
        if case .blocked(let reason) = decision {
            showBanner(reason, isError: true)
            return
        }

        guard let proposed = safetyGuard.proposedVisibleName(for: item.name) else {
            showBanner("Cannot determine a valid visible name for '\(item.name)'.", isError: true)
            return
        }

        pendingConfirmation = PendingOperationConfirmation(
            title: "Rename Dot-Prefixed Item?",
            message: "Dot-prefixed files are hidden by macOS filename convention, not BSD flags. Renaming '\(item.name)' to '\(proposed)' will make it visible in Finder and Terminal. Tools that expect '\(item.name)' (like .env or .git) may stop finding it.",
            confirmButtonTitle: "Rename to '\(proposed)'",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                self?.performRenameToUnhide(item: item)
            }
        )
    }

    private func performRenameToUnhide(item: FileItem) {
        isPerformingOperation = true
        defer { isPerformingOperation = false }

        do {
            let result = try itemService.renameToUnhide(
                url: item.url,
                protectedDirectories: settings.protectedDirectories
            )
            let record = ActivityRecord(
                operationType: .renameToUnhide,
                summary: "Renamed '\(item.name)' to '\(result.newURL.lastPathComponent)'",
                targetPaths: [item.url.path, result.newURL.path],
                outcome: .succeeded,
                undoSteps: [result.undoStep]
            )
            recordActivity(record)
            scanCurrentDirectory()
            showBanner("Renamed '\(item.name)' to '\(result.newURL.lastPathComponent)'.", isError: false)
        } catch {
            let record = ActivityRecord(
                operationType: .renameToUnhide,
                summary: "Failed to rename '\(item.name)'",
                targetPaths: [item.url.path],
                outcome: .failed,
                errorDetails: [error.localizedDescription]
            )
            recordActivity(record)
            showBanner(error.localizedDescription, isError: true)
        }
    }

    // MARK: - Activity History & Undo

    public func undoRecord(_ record: ActivityRecord) {
        guard record.canUndo else { return }
        isPerformingOperation = true
        defer { isPerformingOperation = false }

        let result = historyService.undo(
            record: record,
            protectedDirectories: settings.protectedDirectories,
            refreshFinderOnGlobalChange: settings.autoRefreshFinderOnGlobalChange
        )

        if let idx = activityHistory.firstIndex(where: { $0.id == record.id }) {
            activityHistory[idx].isUndone = result.succeeded
        }

        let undoLog = ActivityRecord(
            operationType: .undo,
            summary: "Undid '\(record.summary)' (\(result.restoredCount) restored, \(result.failures.count) failed)",
            targetPaths: record.targetPaths,
            outcome: result.failures.isEmpty ? .succeeded : (result.restoredCount > 0 ? .partialFailure : .failed),
            errorDetails: result.failures.map { "\($0.path): \($0.reason)" }
        )
        recordActivity(undoLog)
        refreshFinderStatus()
        scanCurrentDirectory()

        if result.succeeded {
            showBanner("Undid operation successfully.", isError: false)
        } else {
            showBanner("Undo completed with \(result.failures.count) failure(s).", isError: true)
        }
    }

    public func clearActivityHistory() {
        activityHistory = []
        historyService.clearHistory()
        showBanner("Activity history cleared.", isError: false)
    }

    private func recordActivity(_ record: ActivityRecord) {
        activityHistory.insert(record, at: 0)
        if activityHistory.count > settings.maxHistoryEntries {
            activityHistory = Array(activityHistory.prefix(settings.maxHistoryEntries))
        }
        historyService.saveHistory(activityHistory, maxEntries: settings.maxHistoryEntries)
    }

    // MARK: - Settings

    public func saveSettings() {
        settingsStore.save(settings)
        syncGlobalHotkey()
        do {
            try launchAtLoginService.setEnabled(settings.launchAtLogin)
        } catch {
            showBanner("Saved settings, but Launch at Login failed: \(error.localizedDescription)", isError: true)
        }
    }

    public func addProtectedDirectory(_ path: String) {
        let clean = URL(fileURLWithPath: path).standardizedFileURL.path
        guard !clean.isEmpty, !settings.protectedDirectories.contains(clean) else { return }
        settings.protectedDirectories.append(clean)
        saveSettings()
        scanCurrentDirectory()
    }

    public func removeProtectedDirectory(_ path: String) {
        settings.protectedDirectories.removeAll { $0 == path }
        saveSettings()
        scanCurrentDirectory()
    }

    public func resetProtectedDirectories() {
        settings.protectedDirectories = AppSettings.defaultProtectedDirectories
        saveSettings()
        scanCurrentDirectory()
    }

    public func showBanner(_ message: String, isError: Bool) {
        statusBannerMessage = message
        statusBannerIsError = isError
        bannerDismissTask?.cancel()
        bannerDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard let self, !Task.isCancelled else { return }
            if self.statusBannerMessage == message {
                self.statusBannerMessage = nil
            }
        }
    }

    public func dismissBanner() {
        bannerDismissTask?.cancel()
        bannerDismissTask = nil
        statusBannerMessage = nil
    }

    // MARK: - App Uninstaller

    public func scanInstalledApps() {
        guard !isScanningApps else { return }
        isScanningApps = true
        let service = uninstallerService
        Task { [weak self] in
            let apps = await Task.detached(priority: .userInitiated) {
                service.discoverInstalledApps()
            }.value
            guard let self else { return }
            self.installedApps = apps
            self.isScanningApps = false
        }
    }

    public func scanLeftovers(for appID: String) {
        guard let idx = installedApps.firstIndex(where: { $0.id == appID }) else { return }
        let app = installedApps[idx]
        let service = uninstallerService
        Task { [weak self] in
            let (items, sig, quarantined, cask) = await Task.detached(priority: .userInitiated) {
                (
                    service.scanAssociatedItems(for: app),
                    service.inspectCodeSignature(at: app.bundleURL),
                    service.hasQuarantineAttribute(at: app.bundleURL),
                    service.detectHomebrewCask(for: app.name, bundleURL: app.bundleURL)
                )
            }.value
            guard let self, let currentIdx = self.installedApps.firstIndex(where: { $0.id == appID }) else { return }
            self.installedApps[currentIdx].associatedItems = items
            self.installedApps[currentIdx].signingStatus = sig.status
            self.installedApps[currentIdx].signingAuthority = sig.authority
            self.installedApps[currentIdx].hasQuarantineAttribute = quarantined
            self.installedApps[currentIdx].homebrewCaskName = cask
            self.installedApps[currentIdx].hasScannedLeftovers = true
            self.installedApps[currentIdx].isRunning = service.isAppRunning(
                bundleIdentifier: app.bundleIdentifier,
                bundleURL: app.bundleURL
            )
        }
    }

    public func toggleAssociatedItem(appID: String, itemID: UUID) {
        guard let appIdx = installedApps.firstIndex(where: { $0.id == appID }),
              let itemIdx = installedApps[appIdx].associatedItems.firstIndex(where: { $0.id == itemID }) else { return }
        installedApps[appIdx].associatedItems[itemIdx].isSelected.toggle()
    }

    public func setAllAssociatedItemsSelected(appID: String, selected: Bool) {
        guard let appIdx = installedApps.firstIndex(where: { $0.id == appID }) else { return }
        for itemIdx in installedApps[appIdx].associatedItems.indices {
            if !selected || !installedApps[appIdx].associatedItems[itemIdx].requiresElevatedPermissions {
                installedApps[appIdx].associatedItems[itemIdx].isSelected = selected
            }
        }
    }

    public func requestUninstallApp(_ app: InstalledAppInfo) {
        let selected = app.associatedItems.filter(\.isSelected)
        guard !selected.isEmpty else {
            showBanner("Select at least one item to uninstall.", isError: true)
            return
        }
        let sizeText = ByteCountFormatter.string(fromByteCount: app.selectedRemovalSize, countStyle: .file)
        let runningNote = app.isRunning ? " '\(app.name)' is currently running and will be quit first." : ""
        let adminNote = selected.contains(where: \.requiresElevatedPermissions)
            ? " Administrator authorization will be requested for system-level files."
            : ""
        pendingConfirmation = PendingOperationConfirmation(
            title: "Uninstall \(app.name)?",
            message: "This will move \(selected.count) selected item(s) (\(sizeText)) to the Trash.\(runningNote)\(adminNote) You can still recover items from the Trash if needed.",
            confirmButtonTitle: app.isRunning ? "Quit & Move to Trash" : "Move to Trash",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                self?.performUninstallApp(app, selectedIDs: Set(selected.map(\.id)), isReset: false)
            }
        )
    }

    public func requestResetApp(_ app: InstalledAppInfo) {
        let resettable = app.associatedItems.filter {
            $0.category != .applicationBundle && $0.category != .receipts && !$0.requiresElevatedPermissions
        }
        guard !resettable.isEmpty else {
            showBanner("No resettable user data or caches found for '\(app.name)'.", isError: false)
            return
        }
        let bytes = resettable.reduce(0) { $0 + $1.size }
        let sizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        let runningNote = app.isRunning ? " '\(app.name)' will be quit first." : ""
        pendingConfirmation = PendingOperationConfirmation(
            title: "Reset \(app.name)?",
            message: "This keeps '\(app.name).app' installed and moves \(resettable.count) preference/cache/container item(s) (\(sizeText)) to the Trash.\(runningNote)",
            confirmButtonTitle: "Reset App Data",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                self?.performUninstallApp(app, selectedIDs: Set(resettable.map(\.id)), isReset: true)
            }
        )
    }

    private func performUninstallApp(_ app: InstalledAppInfo, selectedIDs: Set<UUID>, isReset: Bool) {
        let service = uninstallerService
        isPerformingOperation = true
        operationProgressText = "\(isReset ? "Resetting" : "Uninstalling") \(app.name)..."

        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                service.uninstallApp(app, selectedItemIDs: selectedIDs, terminateIfRunning: true)
            }.value

            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil

            let sizeText = ByteCountFormatter.string(fromByteCount: result.bytesFreed, countStyle: .file)
            self.addBytesFreed(result.bytesFreed)
            let verb = isReset ? "Reset" : "Uninstalled"
            let summary = result.failures.isEmpty
                ? "\(verb) \(app.name) (\(result.trashedPaths.count) item(s) moved to Trash, \(sizeText) freed)"
                : "\(verb) \(app.name) (\(result.trashedPaths.count) trashed, \(result.failures.count) failed)"

            self.recordActivity(ActivityRecord(
                operationType: isReset ? .resetApp : .uninstallApp,
                summary: summary,
                targetPaths: result.trashedPaths.isEmpty ? [app.bundleURL.path] : result.trashedPaths,
                outcome: result.outcome,
                errorDetails: result.failures.map { "\($0.path): \($0.reason)" }
            ))

            if isReset {
                self.scanLeftovers(for: app.id)
            } else {
                let appStillExists = FileManager.default.fileExists(atPath: app.bundleURL.path)
                if !appStillExists {
                    self.installedApps.removeAll { $0.id == app.id }
                } else {
                    self.scanLeftovers(for: app.id)
                }
            }

            self.showBanner(summary, isError: !result.failures.isEmpty)
        }
    }

    // MARK: - Orphaned Leftovers

    public func scanOrphanedLeftovers() {
        guard !isScanningOrphans else { return }
        isScanningOrphans = true
        let service = uninstallerService
        let currentApps = installedApps

        Task { [weak self] in
            let results = await Task.detached(priority: .userInitiated) {
                let apps = currentApps.isEmpty ? service.discoverInstalledApps() : currentApps
                return (apps, service.scanOrphanedLeftovers(installedApps: apps))
            }.value

            guard let self else { return }
            if self.installedApps.isEmpty {
                self.installedApps = results.0
            }
            self.orphanedLeftovers = results.1
            self.isScanningOrphans = false
        }
    }

    public func toggleOrphanedLeftover(id: UUID) {
        guard let idx = orphanedLeftovers.firstIndex(where: { $0.id == id }) else { return }
        orphanedLeftovers[idx].isSelected.toggle()
    }

    public func setAllOrphanedSelected(_ selected: Bool) {
        for idx in orphanedLeftovers.indices {
            orphanedLeftovers[idx].isSelected = selected
        }
    }

    public func requestCleanOrphanedLeftovers() {
        let selected = orphanedLeftovers.filter(\.isSelected)
        guard !selected.isEmpty else {
            showBanner("Select at least one orphaned leftover to clean.", isError: true)
            return
        }
        let bytes = selected.reduce(0) { $0 + $1.size }
        let sizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        pendingConfirmation = PendingOperationConfirmation(
            title: "Clean \(selected.count) Orphaned Leftover(s)?",
            message: "This will move \(selected.count) leftover item(s) (\(sizeText)) from uninstalled apps to the Trash.",
            confirmButtonTitle: "Move to Trash",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                self?.performCleanOrphanedLeftovers(selected)
            }
        )
    }

    private func performCleanOrphanedLeftovers(_ items: [OrphanedLeftoverItem]) {
        let service = uninstallerService
        isPerformingOperation = true
        operationProgressText = "Cleaning \(items.count) orphaned leftover(s)..."

        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                service.cleanOrphanedLeftovers(items)
            }.value

            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil

            let sizeText = ByteCountFormatter.string(fromByteCount: result.bytesFreed, countStyle: .file)
            self.addBytesFreed(result.bytesFreed)
            let summary = result.failures.isEmpty
                ? "Cleaned \(result.trashedPaths.count) orphaned leftover(s) (\(sizeText) freed)"
                : "Cleaned \(result.trashedPaths.count) leftover(s), \(result.failures.count) failed"

            self.recordActivity(ActivityRecord(
                operationType: .cleanOrphanedLeftovers,
                summary: summary,
                targetPaths: result.trashedPaths,
                outcome: result.outcome,
                errorDetails: result.failures.map { "\($0.path): \($0.reason)" }
            ))

            let trashedSet = Set(result.trashedPaths)
            self.orphanedLeftovers.removeAll { trashedSet.contains($0.url.path) }
            self.showBanner(summary, isError: !result.failures.isEmpty)
        }
    }

    // MARK: - Background Agents

    public func scanBackgroundAgents() {
        guard !isScanningAgents else { return }
        isScanningAgents = true
        let service = backgroundAgentsService

        Task { [weak self] in
            let agents = await Task.detached(priority: .userInitiated) {
                service.discoverAgents()
            }.value
            guard let self else { return }
            self.backgroundAgents = agents
            self.isScanningAgents = false
        }
    }

    public func toggleBackgroundAgent(_ agent: BackgroundAgentItem) {
        let targetState = !agent.isLoaded
        let service = backgroundAgentsService
        isPerformingOperation = true
        operationProgressText = "\(targetState ? "Enabling" : "Disabling") \(agent.label)..."

        Task { [weak self] in
            let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
                Result { try service.setAgentEnabled(agent, enabled: targetState) }
            }.value

            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil

            switch result {
            case .success:
                self.recordActivity(ActivityRecord(
                    operationType: .toggleBackgroundAgent,
                    summary: "\(targetState ? "Enabled" : "Disabled") background agent '\(agent.label)'",
                    targetPaths: [agent.plistURL.path],
                    outcome: .succeeded
                ))
                self.scanBackgroundAgents()
                self.showBanner("\(targetState ? "Enabled" : "Disabled") '\(agent.label)'.", isError: false)
            case .failure(let error):
                self.recordActivity(ActivityRecord(
                    operationType: .toggleBackgroundAgent,
                    summary: "Failed to toggle '\(agent.label)'",
                    targetPaths: [agent.plistURL.path],
                    outcome: .failed,
                    errorDetails: [error.localizedDescription]
                ))
                self.showBanner(error.localizedDescription, isError: true)
            }
        }
    }

    public func requestRemoveBackgroundAgent(_ agent: BackgroundAgentItem) {
        let adminNote = agent.scope.requiresAdmin ? " Administrator authorization will be requested." : ""
        pendingConfirmation = PendingOperationConfirmation(
            title: "Remove \(agent.label)?",
            message: "This will unload and move '\(agent.plistURL.lastPathComponent)' to the Trash.\(adminNote)",
            confirmButtonTitle: "Move to Trash",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                self?.performRemoveBackgroundAgent(agent)
            }
        )
    }

    private func performRemoveBackgroundAgent(_ agent: BackgroundAgentItem) {
        let service = backgroundAgentsService
        isPerformingOperation = true
        operationProgressText = "Removing \(agent.label)..."

        Task { [weak self] in
            let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
                Result { try service.removeAgent(agent) }
            }.value

            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil

            switch result {
            case .success:
                self.recordActivity(ActivityRecord(
                    operationType: .removeBackgroundAgent,
                    summary: "Removed background agent '\(agent.label)'",
                    targetPaths: [agent.plistURL.path],
                    outcome: .succeeded
                ))
                self.backgroundAgents.removeAll { $0.id == agent.id }
                self.showBanner("Removed '\(agent.label)' to Trash.", isError: false)
            case .failure(let error):
                self.recordActivity(ActivityRecord(
                    operationType: .removeBackgroundAgent,
                    summary: "Failed to remove '\(agent.label)'",
                    targetPaths: [agent.plistURL.path],
                    outcome: .failed,
                    errorDetails: [error.localizedDescription]
                ))
                self.showBanner(error.localizedDescription, isError: true)
            }
        }
    }

    // MARK: - Dropped App & System Plugins

    public func inspectDroppedApp(at url: URL) -> String? {
        guard url.pathExtension.lowercased() == "app" else {
            showBanner("Drop an .app bundle to inspect and uninstall it.", isError: true)
            return nil
        }
        let cleanPath = url.standardizedFileURL.path
        if let existing = installedApps.first(where: { $0.id == cleanPath }) {
            if !existing.hasScannedLeftovers {
                scanLeftovers(for: existing.id)
            }
            return existing.id
        }
        guard let info = uninstallerService.buildAppInfo(at: url) else {
            showBanner("Could not read application bundle at '\(url.lastPathComponent)'.", isError: true)
            return nil
        }
        installedApps.insert(info, at: 0)
        scanLeftovers(for: info.id)
        return info.id
    }

    public func scanSystemPlugins() {
        guard !isScanningPlugins else { return }
        isScanningPlugins = true
        let service = uninstallerService
        Task { [weak self] in
            let plugins = await Task.detached(priority: .userInitiated) {
                service.scanSystemPlugins()
            }.value
            guard let self else { return }
            self.systemPlugins = plugins
            self.isScanningPlugins = false
        }
    }

    public func requestRemoveSystemPlugin(_ plugin: SystemPluginItem) {
        let adminNote = plugin.requiresElevatedPermissions ? " Administrator authorization will be requested." : ""
        pendingConfirmation = PendingOperationConfirmation(
            title: "Remove \(plugin.name)?",
            message: "This will move '\(plugin.url.lastPathComponent)' to the Trash.\(adminNote)",
            confirmButtonTitle: "Move to Trash",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                self?.performRemoveSystemPlugin(plugin)
            }
        )
    }

    private func performRemoveSystemPlugin(_ plugin: SystemPluginItem) {
        let service = uninstallerService
        isPerformingOperation = true
        operationProgressText = "Removing \(plugin.name)..."
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                service.removeSystemPlugin(plugin)
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil

            let summary = result.failures.isEmpty
                ? "Removed plugin '\(plugin.name)'"
                : "Failed to remove '\(plugin.name)'"
            self.recordActivity(ActivityRecord(
                operationType: .removePlugin,
                summary: summary,
                targetPaths: [plugin.url.path],
                outcome: result.outcome,
                errorDetails: result.failures.map { "\($0.path): \($0.reason)" }
            ))
            if result.failures.isEmpty {
                self.systemPlugins.removeAll { $0.id == plugin.id }
            }
            self.showBanner(summary, isError: !result.failures.isEmpty)
        }
    }

    // MARK: - Junk & Large Files

    public func scanJunk() {
        guard !isScanningJunk else { return }
        isScanningJunk = true
        let service = junkCleanerService
        Task { [weak self] in
            let items = await Task.detached(priority: .userInitiated) {
                service.scanJunk()
            }.value
            guard let self else { return }
            self.junkItems = items
            self.isScanningJunk = false
        }
    }

    public func toggleJunkItem(id: UUID) {
        guard let idx = junkItems.firstIndex(where: { $0.id == id }) else { return }
        junkItems[idx].isSelected.toggle()
    }

    public func setAllJunkSelected(_ selected: Bool) {
        for idx in junkItems.indices {
            if !selected || junkItems[idx].category != .trash {
                junkItems[idx].isSelected = selected
            }
        }
    }

    public func requestCleanJunk() {
        let selected = junkItems.filter(\.isSelected)
        guard !selected.isEmpty else {
            showBanner("Select at least one junk item to clean.", isError: true)
            return
        }
        let bytes = selected.reduce(0) { $0 + $1.size }
        let sizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        let includesTrash = selected.contains { $0.category == .trash }
        pendingConfirmation = PendingOperationConfirmation(
            title: "Clean \(selected.count) Junk Item(s)?",
            message: "This will clean \(sizeText) of caches/logs\(includesTrash ? " and permanently empty selected Trash items" : " by moving them to Trash").",
            confirmButtonTitle: "Clean Junk",
            isDestructiveStyle: includesTrash,
            onConfirm: { [weak self] in
                self?.performCleanJunk(selected)
            }
        )
    }

    private func performCleanJunk(_ items: [JunkItem]) {
        let service = junkCleanerService
        isPerformingOperation = true
        operationProgressText = "Cleaning \(items.count) junk item(s)..."
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                service.cleanJunk(items)
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil

            let sizeText = ByteCountFormatter.string(fromByteCount: result.bytesFreed, countStyle: .file)
            self.addBytesFreed(result.bytesFreed)
            let summary = result.failures.isEmpty
                ? "Cleaned \(result.trashedPaths.count) junk item(s) (\(sizeText) freed)"
                : "Cleaned \(result.trashedPaths.count) item(s), \(result.failures.count) failed"
            self.recordActivity(ActivityRecord(
                operationType: .cleanJunk,
                summary: summary,
                targetPaths: result.trashedPaths,
                outcome: result.outcome,
                errorDetails: result.failures.map { "\($0.path): \($0.reason)" }
            ))
            let cleanedSet = Set(result.trashedPaths)
            self.junkItems.removeAll { cleanedSet.contains($0.url.path) }
            self.showBanner(summary, isError: !result.failures.isEmpty)
        }
    }

    public func scanLargeFiles(minimumMB: Int64 = 100) {
        guard !isScanningLargeFiles else { return }
        isScanningLargeFiles = true
        let targetURL = largeFilesScanURL
        let minBytes = minimumMB * 1024 * 1024
        let service = junkCleanerService
        Task { [weak self] in
            let items = await Task.detached(priority: .userInitiated) {
                service.scanLargeFiles(in: targetURL, minimumBytes: minBytes, includeInstallers: true)
            }.value
            guard let self else { return }
            self.largeFiles = items
            self.isScanningLargeFiles = false
        }
    }

    public func toggleLargeFile(id: UUID) {
        guard let idx = largeFiles.firstIndex(where: { $0.id == id }) else { return }
        largeFiles[idx].isSelected.toggle()
    }

    public func requestRemoveLargeFiles() {
        let selected = largeFiles.filter(\.isSelected)
        guard !selected.isEmpty else {
            showBanner("Select at least one large file or installer to remove.", isError: true)
            return
        }
        let bytes = selected.reduce(0) { $0 + $1.size }
        let sizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        pendingConfirmation = PendingOperationConfirmation(
            title: "Move \(selected.count) Large File(s) to Trash?",
            message: "This will move \(selected.count) selected file(s) (\(sizeText)) to the Trash.",
            confirmButtonTitle: "Move to Trash",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                self?.performRemoveLargeFiles(selected)
            }
        )
    }

    private func performRemoveLargeFiles(_ items: [LargeFileItem]) {
        let service = junkCleanerService
        isPerformingOperation = true
        operationProgressText = "Moving \(items.count) file(s) to Trash..."
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                service.removeLargeFiles(items)
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil

            let sizeText = ByteCountFormatter.string(fromByteCount: result.bytesFreed, countStyle: .file)
            self.addBytesFreed(result.bytesFreed)
            let summary = result.failures.isEmpty
                ? "Moved \(result.trashedPaths.count) large file(s) to Trash (\(sizeText) freed)"
                : "Removed \(result.trashedPaths.count) file(s), \(result.failures.count) failed"
            self.recordActivity(ActivityRecord(
                operationType: .removeLargeFiles,
                summary: summary,
                targetPaths: result.trashedPaths,
                outcome: result.outcome,
                errorDetails: result.failures.map { "\($0.path): \($0.reason)" }
            ))
            let removedSet = Set(result.trashedPaths)
            self.largeFiles.removeAll { removedSet.contains($0.url.path) }
            self.showBanner(summary, isError: !result.failures.isEmpty)
        }
    }

    // MARK: - Duplicate Files

    public func scanDuplicates() {
        guard !isScanningDuplicates else { return }
        isScanningDuplicates = true
        let targetURL = duplicatesScanURL
        let service = junkCleanerService
        Task { [weak self] in
            let groups = await Task.detached(priority: .userInitiated) {
                service.scanDuplicates(in: targetURL)
            }.value
            guard let self else { return }
            self.duplicateGroups = groups
            self.isScanningDuplicates = false
        }
    }

    public func toggleDuplicateEntry(groupID: String, entryID: UUID) {
        guard let gIdx = duplicateGroups.firstIndex(where: { $0.id == groupID }),
              let fIdx = duplicateGroups[gIdx].files.firstIndex(where: { $0.id == entryID }) else { return }
        duplicateGroups[gIdx].files[fIdx].isSelected.toggle()
    }

    public func requestCleanDuplicates() {
        let selected = duplicateGroups.flatMap(\.files).filter(\.isSelected)
        guard !selected.isEmpty else {
            showBanner("Select at least one duplicate file to remove.", isError: true)
            return
        }
        let bytes = selected.reduce(0) { $0 + $1.size }
        let sizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        pendingConfirmation = PendingOperationConfirmation(
            title: "Move \(selected.count) Duplicate File(s) to Trash?",
            message: "This will move \(selected.count) duplicate file(s) (\(sizeText)) to the Trash while keeping your remaining copies.",
            confirmButtonTitle: "Move to Trash",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                self?.performCleanDuplicates(selected)
            }
        )
    }

    private func performCleanDuplicates(_ entries: [DuplicateFileEntry]) {
        let service = junkCleanerService
        isPerformingOperation = true
        operationProgressText = "Removing \(entries.count) duplicate(s)..."
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                service.removeDuplicates(entries)
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil

            let sizeText = ByteCountFormatter.string(fromByteCount: result.bytesFreed, countStyle: .file)
            self.addBytesFreed(result.bytesFreed)
            let summary = result.failures.isEmpty
                ? "Removed \(result.trashedPaths.count) duplicate(s) (\(sizeText) freed)"
                : "Removed \(result.trashedPaths.count) duplicate(s), \(result.failures.count) failed"
            self.recordActivity(ActivityRecord(
                operationType: .cleanDuplicates,
                summary: summary,
                targetPaths: result.trashedPaths,
                outcome: result.outcome,
                errorDetails: result.failures.map { "\($0.path): \($0.reason)" }
            ))
            let trashedSet = Set(result.trashedPaths)
            for idx in self.duplicateGroups.indices {
                self.duplicateGroups[idx].files.removeAll { trashedSet.contains($0.url.path) }
            }
            self.duplicateGroups.removeAll { $0.files.count < 2 }
            self.showBanner(summary, isError: !result.failures.isEmpty)
        }
    }

    // MARK: - Extensions, Health & Maintenance

    public func refreshHealthSnapshot() {
        let service = systemToolkitService
        Task { [weak self] in
            let (snap, batt) = await Task.detached(priority: .utility) {
                (service.captureHealthSnapshot(), service.readBatteryHealth())
            }.value
            self?.healthSnapshot = snap
            self?.batteryHealth = batt
        }
    }

    public func quitRunningAppProcess(pid: Int32, name: String) {
        if systemToolkitService.quitRunningApp(pid: pid) {
            showBanner("Quit '\(name)'.", isError: false)
            refreshHealthSnapshot()
        } else {
            showBanner("Could not quit '\(name)'.", isError: true)
        }
    }

    public func scanExtensions() {
        guard !isScanningExtensions else { return }
        isScanningExtensions = true
        let service = systemToolkitService
        Task { [weak self] in
            let items = await Task.detached(priority: .userInitiated) {
                service.scanExtensions()
            }.value
            guard let self else { return }
            self.browserExtensions = items
            self.isScanningExtensions = false
        }
    }

    public func requestRemoveExtension(_ item: BrowserExtensionItem) {
        pendingConfirmation = PendingOperationConfirmation(
            title: "Remove \(item.name)?",
            message: "This will move the \(item.host.rawValue) extension '\(item.name)' to the Trash.",
            confirmButtonTitle: "Move to Trash",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                self?.performRemoveExtension(item)
            }
        )
    }

    private func performRemoveExtension(_ item: BrowserExtensionItem) {
        let service = systemToolkitService
        isPerformingOperation = true
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                service.removeExtension(item)
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            let summary = result.failures.isEmpty
                ? "Removed \(item.host.rawValue) extension '\(item.name)'"
                : "Failed to remove '\(item.name)'"
            self.recordActivity(ActivityRecord(
                operationType: .removeExtension,
                summary: summary,
                targetPaths: [item.url.path],
                outcome: result.outcome,
                errorDetails: result.failures.map { "\($0.path): \($0.reason)" }
            ))
            if result.failures.isEmpty {
                self.browserExtensions.removeAll { $0.id == item.id }
            }
            self.showBanner(summary, isError: !result.failures.isEmpty)
        }
    }

    public func requestRunMaintenanceTask(_ task: MaintenanceTaskKind) {
        pendingConfirmation = PendingOperationConfirmation(
            title: "Run \(task.rawValue)?",
            message: task.subtitle,
            confirmButtonTitle: "Run Now",
            onConfirm: { [weak self] in
                self?.performMaintenanceTask(task)
            }
        )
    }

    private func performMaintenanceTask(_ task: MaintenanceTaskKind) {
        let service = systemToolkitService
        isPerformingOperation = true
        operationProgressText = "Running \(task.rawValue)..."
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                service.runMaintenanceTask(task)
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil
            self.recordActivity(ActivityRecord(
                operationType: .runMaintenance,
                summary: "\(task.rawValue): \(result.message)",
                targetPaths: [task.rawValue],
                outcome: result.succeeded ? .succeeded : .failed,
                errorDetails: result.succeeded ? [] : [result.message]
            ))
            self.showBanner(result.message, isError: !result.succeeded)
        }
    }

    // MARK: - Code Quarantine, Space Lens & Smart Scan

    public func requestClearQuarantine(for app: InstalledAppInfo) {
        pendingConfirmation = PendingOperationConfirmation(
            title: "Clear Gatekeeper Quarantine for \(app.name)?",
            message: "This removes 'com.apple.quarantine' from '\(app.bundleURL.lastPathComponent)' so macOS stops blocking it as damaged/unverified.",
            confirmButtonTitle: "Clear Quarantine",
            onConfirm: { [weak self] in
                self?.performClearQuarantine(for: app)
            }
        )
    }

    private func performClearQuarantine(for app: InstalledAppInfo) {
        let service = uninstallerService
        isPerformingOperation = true
        Task { [weak self] in
            let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
                Result { try service.clearQuarantineAttribute(at: app.bundleURL) }
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            switch result {
            case .success:
                if let idx = self.installedApps.firstIndex(where: { $0.id == app.id }) {
                    self.installedApps[idx].hasQuarantineAttribute = false
                }
                self.recordActivity(ActivityRecord(
                    operationType: .clearQuarantine,
                    summary: "Cleared Gatekeeper quarantine for '\(app.name)'",
                    targetPaths: [app.bundleURL.path],
                    outcome: .succeeded
                ))
                self.showBanner("Cleared quarantine attribute for '\(app.name)'.", isError: false)
            case .failure(let error):
                self.showBanner(error.localizedDescription, isError: true)
            }
        }
    }

    public func scanSpaceLens() {
        guard !isScanningSpaceLens else { return }
        isScanningSpaceLens = true
        let targetURL = spaceLensURL
        let service = junkCleanerService
        spaceLensTask?.cancel()
        spaceLensTask = Task { [weak self] in
            let entries = await Task.detached(priority: .userInitiated) {
                service.scanSpaceLens(in: targetURL)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.spaceLensEntries = entries
            self.isScanningSpaceLens = false
        }
    }

    public func cancelSpaceLens() {
        spaceLensTask?.cancel()
        spaceLensTask = nil
        isScanningSpaceLens = false
    }

    public func requestRemoveSpaceLensEntry(_ entry: SpaceLensEntry) {
        let sizeText = ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file)
        pendingConfirmation = PendingOperationConfirmation(
            title: "Move '\(entry.name)' to Trash?",
            message: "This will move '\(entry.url.path)' (\(sizeText)) to the Trash.",
            confirmButtonTitle: "Move to Trash",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                guard let self else { return }
                do {
                    try FileManager.default.trashItem(at: entry.url, resultingItemURL: nil)
                    self.spaceLensEntries.removeAll { $0.id == entry.id }
                    self.showBanner("Moved '\(entry.name)' (\(sizeText)) to Trash.", isError: false)
                } catch {
                    self.showBanner(error.localizedDescription, isError: true)
                }
            }
        )
    }

    public func runSmartScan() {
        guard !isRunningSmartScan else { return }
        isRunningSmartScan = true
        let junkService = junkCleanerService
        let appService = uninstallerService
        smartScanTask?.cancel()
        smartScanTask = Task { [weak self] in
            let report = await Task.detached(priority: .userInitiated) {
                junkService.runSmartScan(uninstallerService: appService)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.smartScanReport = report
            self.isRunningSmartScan = false
        }
    }

    public func cancelSmartScan() {
        smartScanTask?.cancel()
        smartScanTask = nil
        isRunningSmartScan = false
    }

    public func requestCleanSmartScan() {
        guard let report = smartScanReport, report.totalReclaimableBytes > 0 else { return }
        let sizeText = ByteCountFormatter.string(fromByteCount: report.totalReclaimableBytes, countStyle: .file)
        pendingConfirmation = PendingOperationConfirmation(
            title: "Clean \(sizeText) via Smart Scan?",
            message: "This will move \(report.junkItems.filter(\.isSelected).count) cache/log item(s), \(report.orphanedLeftovers.count) orphaned leftover(s), and \(report.oldInstallers.count) installer(s) to the Trash.",
            confirmButtonTitle: "Clean All Safe Items",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                self?.performCleanSmartScan(report)
            }
        )
    }

    private func performCleanSmartScan(_ report: SmartScanReport) {
        let junkService = junkCleanerService
        let appService = uninstallerService
        isPerformingOperation = true
        operationProgressText = "Running Smart Scan cleanup..."
        Task { [weak self] in
            let (totalFreed, totalCleaned, failures) = await Task.detached(priority: .userInitiated) {
                let r1 = junkService.cleanJunk(report.junkItems.filter(\.isSelected))
                let r2 = appService.cleanOrphanedLeftovers(report.orphanedLeftovers)
                let r3 = junkService.removeLargeFiles(report.oldInstallers)
                return (
                    r1.bytesFreed + r2.bytesFreed + r3.bytesFreed,
                    r1.trashedPaths.count + r2.trashedPaths.count + r3.trashedPaths.count,
                    r1.failures + r2.failures + r3.failures
                )
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil
            let sizeText = ByteCountFormatter.string(fromByteCount: totalFreed, countStyle: .file)
            self.addBytesFreed(totalFreed)
            let summary = "Smart Scan cleaned \(totalCleaned) item(s) (\(sizeText) freed)\(failures.isEmpty ? "" : ", \(failures.count) failed")"
            self.recordActivity(ActivityRecord(
                operationType: .smartClean,
                summary: summary,
                targetPaths: ["Smart Scan"],
                outcome: failures.isEmpty ? .succeeded : .partialFailure,
                errorDetails: failures.map { "\($0.path): \($0.reason)" }
            ))
            self.smartScanReport = nil
            self.runSmartScan()
            self.showBanner(summary, isError: !failures.isEmpty)
        }
    }

    // MARK: - Homebrew & Auto-Clean

    public func scanHomebrew() {
        guard !isScanningBrew else { return }
        isScanningBrew = true
        let service = systemToolkitService
        Task { [weak self] in
            let packages = await Task.detached(priority: .userInitiated) {
                service.scanHomebrewPackages()
            }.value
            guard let self else { return }
            self.homebrewPackages = packages
            self.isScanningBrew = false
        }
    }

    public func upgradeBrewPackage(_ pkg: HomebrewPackageItem) {
        let service = systemToolkitService
        isPerformingOperation = true
        operationProgressText = "Upgrading \(pkg.name)..."
        Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                service.upgradeHomebrewPackage(pkg)
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil
            self.recordActivity(ActivityRecord(
                operationType: .homebrewOperation,
                summary: res.message,
                targetPaths: [pkg.name],
                outcome: res.succeeded ? .succeeded : .failed,
                errorDetails: res.succeeded ? [] : [res.message]
            ))
            if res.succeeded { self.scanHomebrew() }
            self.showBanner(res.message, isError: !res.succeeded)
        }
    }

    public func upgradeAllHomebrewPackages() {
        let service = systemToolkitService
        isPerformingOperation = true
        operationProgressText = "Upgrading all outdated Homebrew packages..."
        Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                service.upgradeAllOutdatedHomebrew()
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil
            self.recordActivity(ActivityRecord(
                operationType: .homebrewOperation,
                summary: res.message,
                targetPaths: ["brew upgrade"],
                outcome: res.succeeded ? .succeeded : .failed,
                errorDetails: res.succeeded ? [] : [res.message]
            ))
            if res.succeeded { self.scanHomebrew() }
            self.showBanner(res.message, isError: !res.succeeded)
        }
    }

    public func requestUninstallBrewPackage(_ pkg: HomebrewPackageItem) {
        pendingConfirmation = PendingOperationConfirmation(
            title: "Uninstall Homebrew \(pkg.isCask ? "Cask" : "Formula") '\(pkg.name)'?",
            message: "This will run 'brew uninstall \(pkg.isCask ? "--cask " : "")\(pkg.name)'.",
            confirmButtonTitle: "Uninstall",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                self?.performUninstallBrewPackage(pkg)
            }
        )
    }

    private func performUninstallBrewPackage(_ pkg: HomebrewPackageItem) {
        let service = systemToolkitService
        isPerformingOperation = true
        operationProgressText = "Uninstalling \(pkg.name)..."
        Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                service.uninstallHomebrewPackage(pkg)
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil
            self.recordActivity(ActivityRecord(
                operationType: .homebrewOperation,
                summary: res.message,
                targetPaths: [pkg.name],
                outcome: res.succeeded ? .succeeded : .failed,
                errorDetails: res.succeeded ? [] : [res.message]
            ))
            if res.succeeded {
                self.homebrewPackages.removeAll { $0.id == pkg.id }
            }
            self.showBanner(res.message, isError: !res.succeeded)
        }
    }

    public func runBrewCleanup() {
        let service = systemToolkitService
        isPerformingOperation = true
        operationProgressText = "Running Homebrew cleanup..."
        Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                service.runHomebrewCleanup()
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil
            self.recordActivity(ActivityRecord(
                operationType: .homebrewOperation,
                summary: res.message,
                targetPaths: ["brew cleanup"],
                outcome: res.succeeded ? .succeeded : .failed
            ))
            self.showBanner(res.message, isError: !res.succeeded)
        }
    }

    public func runAutoCleanIfEnabled() {
        let trashDays = settings.autoCleanOldTrashDays
        let installerDays = settings.autoCleanOldInstallersDays
        guard trashDays > 0 || installerDays > 0 else { return }

        let service = junkCleanerService
        Task { [weak self] in
            let (trashedCount, freedBytes) = await Task.detached(priority: .utility) {
                let home = FileManager.default.homeDirectoryForCurrentUser
                var count = 0
                var freed: Int64 = 0
                if trashDays > 0 {
                    let r = service.cleanItemsOlderThan(days: trashDays, in: home.appendingPathComponent(".Trash"), permanentlyDelete: true)
                    count += r.trashedPaths.count
                    freed += r.bytesFreed
                }
                if installerDays > 0 {
                    let r = service.cleanItemsOlderThan(
                        days: installerDays,
                        in: home.appendingPathComponent("Downloads"),
                        extensions: JunkCleanerService.installerExtensions,
                        permanentlyDelete: false
                    )
                    count += r.trashedPaths.count
                    freed += r.bytesFreed
                }
                return (count, freed)
            }.value

            guard let self, trashedCount > 0 else { return }
            self.addBytesFreed(freedBytes)
            let sizeText = ByteCountFormatter.string(fromByteCount: freedBytes, countStyle: .file)
            self.recordActivity(ActivityRecord(
                operationType: .autoClean,
                summary: "Auto-Clean removed \(trashedCount) old item(s) (\(sizeText) freed)",
                targetPaths: ["Auto-Clean Schedule"],
                outcome: .succeeded
            ))
        }
    }

    // MARK: - Secure Shredder & Storage Alerts

    public func requestShredItems(urls: [URL]) {
        guard !urls.isEmpty else { return }
        pendingConfirmation = PendingOperationConfirmation(
            title: "Securely Shred \(urls.count) Item(s)?",
            message: "WARNING: Shredding overwrites file bytes with zeros and PERMANENTLY deletes \(urls.count) item(s) without moving them to Trash. This cannot be undone.",
            confirmButtonTitle: "Shred Permanently",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                self?.performShredItems(urls: urls)
            }
        )
    }

    private func performShredItems(urls: [URL]) {
        let cleaner = junkCleanerService
        let protected = settings.protectedDirectories
        isPerformingOperation = true
        operationProgressText = "Securely shredding \(urls.count) item(s)..."

        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                cleaner.shredItems(urls: urls, protectedDirectories: protected)
            }.value

            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil

            let summary = result.failures.isEmpty
                ? "Securely shredded \(result.succeededPaths.count) item(s)"
                : "Shredded \(result.succeededPaths.count) item(s), \(result.failures.count) failed"

            self.recordActivity(ActivityRecord(
                operationType: .shredItem,
                summary: summary,
                targetPaths: urls.map(\.path),
                outcome: result.outcome,
                errorDetails: result.failures.map { "\($0.path): \($0.reason)" }
            ))
            self.scanCurrentDirectory()
            self.showBanner(summary, isError: !result.failures.isEmpty)
        }
    }

    public func checkStorageAlertsIfEnabled() {
        guard settings.enableStorageAlerts else { return }
        let lowDiskGB = settings.lowDiskAlertThresholdGB
        let largeTrashGB = settings.largeTrashAlertThresholdGB
        let toolkit = systemToolkitService

        Task { [weak self] in
            let warnings = await Task.detached(priority: .utility) {
                toolkit.checkStorageAlerts(lowDiskGB: lowDiskGB, largeTrashGB: largeTrashGB)
            }.value
            guard let self, let first = warnings.first else { return }
            toolkit.postStorageNotification(title: "MacHide Storage Alert", body: warnings.joined(separator: " "))
            if self.statusBannerMessage == nil {
                self.showBanner(first, isError: true)
            }
        }
    }

    // MARK: - File Lock & App Settings Backup

    public func setLockedForItems(urls: [URL], lock: Bool) {
        guard !urls.isEmpty else { return }
        let service = itemService
        let protected = settings.protectedDirectories
        isPerformingOperation = true
        operationProgressText = "\(lock ? "Locking" : "Unlocking") \(urls.count) item(s)..."

        Task { [weak self] in
            let (succeeded, failed) = await Task.detached(priority: .userInitiated) {
                var ok = 0
                var errs: [String] = []
                for url in urls {
                    do {
                        try service.setLocked(lock, at: url, protectedDirectories: protected)
                        ok += 1
                    } catch {
                        errs.append("\(url.path): \(error.localizedDescription)")
                    }
                }
                return (ok, errs)
            }.value

            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil

            let summary = "\(lock ? "Locked" : "Unlocked") \(succeeded) item(s)\(failed.isEmpty ? "" : ", \(failed.count) failed")"
            self.recordActivity(ActivityRecord(
                operationType: lock ? .lockItem : .unlockItem,
                summary: summary,
                targetPaths: urls.map(\.path),
                outcome: failed.isEmpty ? .succeeded : (succeeded > 0 ? .partialFailure : .failed),
                errorDetails: failed
            ))
            self.scanCurrentDirectory()
            self.showBanner(summary, isError: !failed.isEmpty)
        }
    }

    public func backupAppSettings(for app: InstalledAppInfo) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let cleanName = app.name.replacingOccurrences(of: "/", with: "-")
        let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
        let zipURL = desktop.appendingPathComponent("\(cleanName)-Settings-\(formatter.string(from: Date())).zip")
        let service = uninstallerService

        isPerformingOperation = true
        operationProgressText = "Backing up settings for \(app.name)..."

        Task { [weak self] in
            let result: Result<URL, Error> = await Task.detached(priority: .userInitiated) {
                Result { try service.backupAppSettings(for: app, destinationURL: zipURL) }
            }.value

            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil

            switch result {
            case .success(let savedURL):
                self.recordActivity(ActivityRecord(
                    operationType: .backupAppSettings,
                    summary: "Backed up \(app.name) settings to \(savedURL.lastPathComponent)",
                    targetPaths: [savedURL.path],
                    outcome: .succeeded
                ))
                self.showBanner("Saved backup to Desktop/\(savedURL.lastPathComponent)", isError: false)
            case .failure(let error):
                self.showBanner(error.localizedDescription, isError: true)
            }
        }
    }

    public func addBytesFreed(_ bytes: Int64) {
        guard bytes > 0 else { return }
        settings.totalBytesFreed += bytes
        settingsStore.save(settings)
    }

    public func exportDiagnosticReportToDesktop() {
        let toolkit = systemToolkitService
        let appsCount = installedApps.count
        let agentsCount = backgroundAgents.count
        let freed = settings.totalBytesFreed

        isPerformingOperation = true
        operationProgressText = "Generating diagnostic report..."
        Task { [weak self] in
            let result: Result<URL, Error> = await Task.detached(priority: .userInitiated) {
                Result {
                    let health = toolkit.captureHealthSnapshot()
                    let battery = toolkit.readBatteryHealth()
                    let markdown = toolkit.generateDiagnosticReportMarkdown(
                        health: health,
                        battery: battery,
                        installedAppsCount: appsCount,
                        backgroundAgentsCount: agentsCount,
                        totalBytesFreed: freed
                    )
                    let formatter = DateFormatter()
                    formatter.dateFormat = "yyyyMMdd-HHmmss"
                    let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
                    let fileURL = desktop.appendingPathComponent("MacHide-Diagnostics-\(formatter.string(from: Date())).md")
                    try markdown.write(to: fileURL, atomically: true, encoding: .utf8)
                    return fileURL
                }
            }.value

            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil

            switch result {
            case .success(let url):
                self.recordActivity(ActivityRecord(
                    operationType: .exportDiagnostics,
                    summary: "Exported diagnostic report to \(url.lastPathComponent)",
                    targetPaths: [url.path],
                    outcome: .succeeded
                ))
                self.showBanner("Saved report to Desktop/\(url.lastPathComponent)", isError: false)
            case .failure(let error):
                self.showBanner(error.localizedDescription, isError: true)
            }
        }
    }

    public func requestEmptyTrash() {
        pendingConfirmation = PendingOperationConfirmation(
            title: "Empty Trash?",
            message: "This will permanently delete all items currently in your Trash. This action cannot be undone.",
            confirmButtonTitle: "Empty Trash",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                self?.performEmptyTrash()
            }
        )
    }

    private func performEmptyTrash() {
        let cleaner = junkCleanerService
        isPerformingOperation = true
        operationProgressText = "Emptying Trash..."
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                let trashItems = cleaner.scanJunk(includeTrash: true).filter { $0.category == .trash }
                return cleaner.cleanJunk(trashItems)
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil
            self.addBytesFreed(result.bytesFreed)
            let sizeText = ByteCountFormatter.string(fromByteCount: result.bytesFreed, countStyle: .file)
            let summary = "Emptied Trash (\(result.trashedPaths.count) item(s), \(sizeText) freed)"
            self.recordActivity(ActivityRecord(
                operationType: .cleanJunk,
                summary: summary,
                targetPaths: ["~/.Trash"],
                outcome: result.outcome,
                errorDetails: result.failures.map { "\($0.path): \($0.reason)" }
            ))
            self.refreshHealthSnapshot()
            self.showBanner(summary, isError: !result.failures.isEmpty)
        }
    }

    // MARK: - System Tweaks, AI Assets, Snapshots & Simulators

    public func loadSystemTweaks() {
        guard !isScanningTweaks else { return }
        isScanningTweaks = true
        let service = systemTweaksService
        Task { [weak self] in
            let tweaks = await Task.detached(priority: .userInitiated) {
                service.loadTweaksWithCurrentState()
            }.value
            guard let self else { return }
            self.systemTweaks = tweaks
            self.isScanningTweaks = false
        }
    }

    public func toggleSystemTweak(_ item: SystemTweakItem) {
        let apply = !item.isApplied
        let service = systemTweaksService
        isPerformingOperation = true
        Task { [weak self] in
            let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
                Result { try service.setTweak(item, apply: apply) }
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            switch result {
            case .success:
                if let idx = self.systemTweaks.firstIndex(where: { $0.id == item.id }) {
                    self.systemTweaks[idx].isApplied = apply
                }
                self.recordActivity(ActivityRecord(
                    operationType: .systemTweak,
                    summary: "\(apply ? "Applied" : "Reverted") tweak '\(item.title)'",
                    targetPaths: ["\(item.domain) \(item.key)"],
                    outcome: .succeeded
                ))
                self.showBanner("\(apply ? "Applied" : "Reverted") '\(item.title)'.", isError: false)
            case .failure(let error):
                self.showBanner(error.localizedDescription, isError: true)
            }
        }
    }

    public func applyAllTweaksInCategory(_ category: SystemTweakCategory, apply: Bool) {
        let targets = systemTweaks.filter { $0.category == category && $0.isApplied != apply }
        guard !targets.isEmpty else {
            showBanner("All \(category.rawValue) tweaks are already \(apply ? "applied" : "at defaults").", isError: false)
            return
        }
        let service = systemTweaksService
        isPerformingOperation = true
        operationProgressText = "\(apply ? "Applying" : "Reverting") \(targets.count) tweak(s)..."
        Task { [weak self] in
            let count = await Task.detached(priority: .userInitiated) {
                var ok = 0
                for item in targets {
                    if (try? service.setTweak(item, apply: apply)) != nil { ok += 1 }
                }
                return ok
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil
            self.loadSystemTweaks()
            self.recordActivity(ActivityRecord(
                operationType: .systemTweak,
                summary: "\(apply ? "Applied" : "Reverted") \(count) \(category.rawValue) tweak(s)",
                targetPaths: targets.map { "\($0.domain) \($0.key)" },
                outcome: .succeeded
            ))
            self.showBanner("\(apply ? "Applied" : "Reverted") \(count) tweak(s).", isError: false)
        }
    }

    public func revertAllSystemTweaks() {
        let applied = systemTweaks.filter(\.isApplied)
        guard !applied.isEmpty else {
            showBanner("All tweaks are already at macOS defaults.", isError: false)
            return
        }
        pendingConfirmation = PendingOperationConfirmation(
            title: "Revert All \(applied.count) System Tweaks?",
            message: "This restores all Apple Intelligence, Privacy, and UX tweaks back to macOS defaults.",
            confirmButtonTitle: "Revert All",
            onConfirm: { [weak self] in
                guard let self else { return }
                let service = self.systemTweaksService
                self.isPerformingOperation = true
                Task { [weak self] in
                    await Task.detached(priority: .userInitiated) {
                        for item in applied { try? service.setTweak(item, apply: false) }
                    }.value
                    guard let self else { return }
                    self.isPerformingOperation = false
                    self.loadSystemTweaks()
                    self.showBanner("Reverted \(applied.count) tweak(s) to macOS defaults.", isError: false)
                }
            }
        )
    }

    public func exportAppleIntelligenceProfileToDesktop() {
        let xml = systemTweaksService.generateAppleIntelligenceBlockProfile()
        let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
        let profileURL = desktop.appendingPathComponent("MacPulse-Disable-AppleIntelligence.mobileconfig")
        do {
            try xml.write(to: profileURL, atomically: true, encoding: .utf8)
            showBanner("Saved profile to Desktop/MacPulse-Disable-AppleIntelligence.mobileconfig (double-click to install in System Settings).", isError: false)
        } catch {
            showBanner(error.localizedDescription, isError: true)
        }
    }

    public func scanAIAssets() {
        guard !isScanningAIAssets else { return }
        isScanningAIAssets = true
        let service = systemTweaksService
        Task { [weak self] in
            let assets = await Task.detached(priority: .userInitiated) {
                service.scanAIAssets()
            }.value
            guard let self else { return }
            self.aiAssets = assets
            self.isScanningAIAssets = false
        }
    }

    public func toggleAIAsset(id: String) {
        guard let idx = aiAssets.firstIndex(where: { $0.id == id }) else { return }
        aiAssets[idx].isSelected.toggle()
    }

    public func requestPurgeAIAssets() {
        let selected = aiAssets.filter(\.isSelected)
        guard !selected.isEmpty else {
            showBanner("Select at least one AI asset to purge.", isError: true)
            return
        }
        let bytes = selected.reduce(0) { $0 + $1.size }
        let sizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        pendingConfirmation = PendingOperationConfirmation(
            title: "Purge \(selected.count) AI Asset(s) (\(sizeText))?",
            message: "Moves selected Apple Intelligence / generative model caches to Trash (macOS can re-download them later if you re-enable Apple Intelligence).",
            confirmButtonTitle: "Move to Trash",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                guard let self else { return }
                let service = self.systemTweaksService
                self.isPerformingOperation = true
                Task { [weak self] in
                    let res = await Task.detached(priority: .userInitiated) {
                        service.purgeAIAssets(selected)
                    }.value
                    guard let self else { return }
                    self.isPerformingOperation = false
                    self.addBytesFreed(res.bytesFreed)
                    let freed = ByteCountFormatter.string(fromByteCount: res.bytesFreed, countStyle: .file)
                    let summary = "Purged \(res.trashedPaths.count) AI asset(s) (\(freed) freed)"
                    self.recordActivity(ActivityRecord(
                        operationType: .purgeAIAssets,
                        summary: summary,
                        targetPaths: res.trashedPaths,
                        outcome: res.outcome,
                        errorDetails: res.failures.map { "\($0.path): \($0.reason)" }
                    ))
                    let removed = Set(res.trashedPaths)
                    self.aiAssets.removeAll { removed.contains($0.url.path) }
                    self.showBanner(summary, isError: !res.failures.isEmpty)
                }
            }
        )
    }

    public func scanTimeMachineSnapshots() {
        guard !isScanningSnapshots else { return }
        isScanningSnapshots = true
        let service = systemTweaksService
        Task { [weak self] in
            let snaps = await Task.detached(priority: .userInitiated) {
                service.listTimeMachineSnapshots()
            }.value
            guard let self else { return }
            self.timeMachineSnapshots = snaps
            self.isScanningSnapshots = false
        }
    }

    public func requestDeleteTimeMachineSnapshot(_ snapshot: TimeMachineSnapshotItem) {
        pendingConfirmation = PendingOperationConfirmation(
            title: "Delete Local Snapshot '\(snapshot.dateLabel)'?",
            message: "Deletes this local APFS Time Machine snapshot to free purgeable space (requires admin).",
            confirmButtonTitle: "Delete Snapshot",
            isDestructiveStyle: true,
            onConfirm: { [weak self] in
                guard let self else { return }
                let service = self.systemTweaksService
                self.isPerformingOperation = true
                Task { [weak self] in
                    let res = await Task.detached(priority: .userInitiated) {
                        service.deleteTimeMachineSnapshot(snapshot)
                    }.value
                    guard let self else { return }
                    self.isPerformingOperation = false
                    if res.succeeded {
                        self.timeMachineSnapshots.removeAll { $0.id == snapshot.id }
                    }
                    self.showBanner(res.message, isError: !res.succeeded)
                }
            }
        )
    }

    public func deleteUnavailableSimulators() {
        let service = systemTweaksService
        isPerformingOperation = true
        operationProgressText = "Cleaning unavailable Xcode simulators..."
        Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                service.deleteUnavailableSimulators()
            }.value
            guard let self else { return }
            self.isPerformingOperation = false
            self.operationProgressText = nil
            self.showBanner(res.message, isError: !res.succeeded)
        }
    }
}
