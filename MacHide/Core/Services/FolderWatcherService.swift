import Foundation
import CoreServices
import Darwin

/// Persists folder visibility rules and watches directories recursively using macOS FSEvents
/// so newly created future files (including inside nested subfolders) automatically receive
/// the configured visibility state while MacHide runs in the background.
public final class FolderWatcherService: @unchecked Sendable {
    private let storageURL: URL
    private let itemVisibilityService: ItemVisibilityService
    private let safetyGuard: SafetyGuardService
    private let queue = DispatchQueue(label: "com.machide.folderwatcher", qos: .utility)

    private var streams: [UUID: FSEventStreamRef] = [:]
    private var activeRuleExecutions = Set<UUID>()

    public init(
        storageURL: URL? = nil,
        itemVisibilityService: ItemVisibilityService = ItemVisibilityService(),
        safetyGuard: SafetyGuardService = SafetyGuardService()
    ) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let dir = appSupport.appendingPathComponent("MacHide", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.storageURL = dir.appendingPathComponent("folder_rules.json")
        }
        self.itemVisibilityService = itemVisibilityService
        self.safetyGuard = safetyGuard
    }

    deinit {
        stopAll()
    }

    public func loadRules() -> [FolderVisibilityRule] {
        guard FileManager.default.fileExists(atPath: storageURL.path),
              let data = try? Data(contentsOf: storageURL) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([FolderVisibilityRule].self, from: data)) ?? []
    }

    public func saveRules(_ rules: [FolderVisibilityRule]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(rules) {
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

    /// Starts recursive FSEvents watchers for all configured rules.
    public func startWatching(
        rules: [FolderVisibilityRule],
        protectedDirectories: [String],
        onRuleApplied: (@Sendable (FolderVisibilityRule, Int) -> Void)? = nil
    ) {
        stopAll()
        for rule in rules {
            watchRule(rule, protectedDirectories: protectedDirectories, onRuleApplied: onRuleApplied)
        }
    }

    public func stopAll() {
        queue.sync {
            for (_, stream) in streams {
                FSEventStreamStop(stream)
                FSEventStreamInvalidate(stream)
                FSEventStreamRelease(stream)
            }
            streams.removeAll()
        }
    }

    /// Applies a rule immediately to matching items in the target directory.
    @discardableResult
    public func applyRule(
        _ rule: FolderVisibilityRule,
        protectedDirectories: [String]
    ) -> BulkOperationResult {
        let dirURL = URL(fileURLWithPath: rule.directoryPath)
        guard !safetyGuard.isProtectedLocation(dirURL, protectedDirectories: protectedDirectories) else {
            return BulkOperationResult(
                succeededPaths: [],
                failures: [(path: rule.directoryPath, reason: "Protected directory cannot be modified.")],
                undoSteps: []
            )
        }

        let targets = collectMatchingURLs(for: rule)
            .filter { url in
                let hasFlag = (try? itemVisibilityService.hasBSDHiddenFlag(at: url)) ?? false
                return hasFlag != rule.hide
            }

        guard !targets.isEmpty else {
            return BulkOperationResult(succeededPaths: [], failures: [], undoSteps: [])
        }

        return itemVisibilityService.applyVisibility(
            to: targets,
            hide: rule.hide,
            recursive: false,
            followSymlinks: false,
            protectedDirectories: protectedDirectories
        )
    }

    /// Applies all saved rules across their configured directories.
    @discardableResult
    public func applyAllSavedRules(protectedDirectories: [String]) -> Int {
        let rules = loadRules()
        var totalUpdated = 0
        for rule in rules {
            let result = applyRule(rule, protectedDirectories: protectedDirectories)
            totalUpdated += result.succeededPaths.count
        }
        return totalUpdated
    }

    private final class StreamBox {
        weak var service: FolderWatcherService?
        let rule: FolderVisibilityRule
        let protectedDirectories: [String]
        let onRuleApplied: (@Sendable (FolderVisibilityRule, Int) -> Void)?

        init(
            service: FolderWatcherService,
            rule: FolderVisibilityRule,
            protectedDirectories: [String],
            onRuleApplied: (@Sendable (FolderVisibilityRule, Int) -> Void)?
        ) {
            self.service = service
            self.rule = rule
            self.protectedDirectories = protectedDirectories
            self.onRuleApplied = onRuleApplied
        }
    }

    private func watchRule(
        _ rule: FolderVisibilityRule,
        protectedDirectories: [String],
        onRuleApplied: (@Sendable (FolderVisibilityRule, Int) -> Void)?
    ) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: rule.directoryPath, isDirectory: &isDir), isDir.boolValue else {
            return
        }

        let box = StreamBox(
            service: self,
            rule: rule,
            protectedDirectories: protectedDirectories,
            onRuleApplied: onRuleApplied
        )
        let boxPtr = Unmanaged.passRetained(box).toOpaque()

        var context = FSEventStreamContext(
            version: 0,
            info: boxPtr,
            retain: nil,
            release: { ptr in
                guard let ptr else { return }
                Unmanaged<StreamBox>.fromOpaque(ptr).release()
            },
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            let box = Unmanaged<StreamBox>.fromOpaque(info).takeUnretainedValue()
            guard let service = box.service else { return }
            guard !service.activeRuleExecutions.contains(box.rule.id) else { return }
            service.activeRuleExecutions.insert(box.rule.id)
            defer { service.activeRuleExecutions.remove(box.rule.id) }

            let result = service.applyRule(box.rule, protectedDirectories: box.protectedDirectories)
            if !result.succeededPaths.isEmpty {
                box.onRuleApplied?(box.rule, result.succeededPaths.count)
            }
        }

        let paths = [rule.directoryPath] as CFArray
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            paths,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.25,
            flags
        ) else {
            Unmanaged<StreamBox>.fromOpaque(boxPtr).release()
            return
        }

        queue.sync {
            FSEventStreamSetDispatchQueue(stream, queue)
            if FSEventStreamStart(stream) {
                streams[rule.id] = stream
            } else {
                FSEventStreamInvalidate(stream)
                FSEventStreamRelease(stream)
            }
        }
    }

    private func collectMatchingURLs(for rule: FolderVisibilityRule) -> [URL] {
        let fm = FileManager.default
        let rootURL = URL(fileURLWithPath: rule.directoryPath)
        var results: [URL] = []

        func scan(_ dir: URL) {
            guard let contents = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: []
            ) else { return }

            for url in contents {
                let isSymlink = safetyGuard.isSymbolicLink(url)
                if isSymlink {
                    continue
                }
                var isDir: ObjCBool = false
                let exists = fm.fileExists(atPath: url.path, isDirectory: &isDir)
                guard exists else { continue }

                let matchesKind: Bool = switch rule.targetKind {
                case .allItems: true
                case .filesOnly: !isDir.boolValue
                case .foldersOnly: isDir.boolValue
                }

                if matchesKind {
                    results.append(url)
                }

                if rule.recursive && isDir.boolValue {
                    scan(url)
                }
            }
        }

        scan(rootURL)
        return results
    }
}
