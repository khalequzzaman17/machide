import Foundation

/// Manages RemoveMacAI-inspired Apple Intelligence disabling, AI asset purging,
/// privacy/telemetry hardening, macOS UX tweaks, Time Machine local snapshots,
/// and unavailable Xcode simulator cleanup — all SIP-safe and reversible.
public final class SystemTweaksService: @unchecked Sendable {
    private let processRunner: ProcessRunning
    private let sizeCalculator: AppUninstallerService
    private let defaultsExecutable = "/usr/bin/defaults"

    public init(
        processRunner: ProcessRunning = SystemProcessRunner(),
        sizeCalculator: AppUninstallerService = AppUninstallerService()
    ) {
        self.processRunner = processRunner
        self.sizeCalculator = sizeCalculator
    }

    // MARK: - Tweak Catalog

    public static func catalog() -> [SystemTweakItem] {
        [
            // Apple Intelligence & AI
            SystemTweakItem(
                id: "ai.optout",
                title: "Disable Apple Intelligence Opt-In",
                subtitle: "Sets CloudSubscriptionFeatures optIn to false so Apple Intelligence stays off.",
                category: .appleIntelligence,
                domain: "com.apple.CloudSubscriptionFeatures.optIn",
                key: "545129924",
                appliedValue: .bool(false),
                revertValue: .unset
            ),
            SystemTweakItem(
                id: "ai.siri",
                title: "Disable Siri & Assistant",
                subtitle: "Turns off Siri Assistant background integration while keeping standard dictation.",
                category: .appleIntelligence,
                domain: "com.apple.assistant.support",
                key: "Assistant Enabled",
                appliedValue: .bool(false),
                revertValue: .bool(true)
            ),
            SystemTweakItem(
                id: "ai.siri.menu",
                title: "Hide Siri from Menu Bar",
                subtitle: "Removes the Siri icon from the macOS Menu Bar.",
                category: .appleIntelligence,
                domain: "com.apple.Siri",
                key: "StatusMenuVisible",
                appliedValue: .bool(false),
                revertValue: .bool(true),
                restartProcess: "SystemUIServer"
            ),
            SystemTweakItem(
                id: "ai.writingtools",
                title: "Disable Writing Tools & Summaries",
                subtitle: "Turns off system-wide AI Writing Tools & auto-summaries where supported.",
                category: .appleIntelligence,
                domain: "NSGlobalDomain",
                key: "NSWritingToolsEnabled",
                appliedValue: .bool(false),
                revertValue: .unset
            ),

            // Privacy & Telemetry
            SystemTweakItem(
                id: "priv.siri.analytics",
                title: "Disable Siri Data Sharing",
                subtitle: "Prevents Siri & Dictation audio/analytics sharing with Apple.",
                category: .privacy,
                domain: "com.apple.assistant.support",
                key: "Siri Data Sharing Opt-In Status",
                appliedValue: .int(2),
                revertValue: .unset
            ),
            SystemTweakItem(
                id: "priv.ads",
                title: "Disable Personalized Apple Ads",
                subtitle: "Opts out of Apple personalized advertising tracking.",
                category: .privacy,
                domain: "com.apple.AdLib",
                key: "allowApplePersonalizedAdvertising",
                appliedValue: .bool(false),
                revertValue: .unset
            ),
            SystemTweakItem(
                id: "priv.spotlight.web",
                title: "Disable Spotlight Web Suggestions",
                subtitle: "Keeps Spotlight searches local without sending queries to Apple.",
                category: .privacy,
                domain: "com.apple.lookup.shared",
                key: "LookupSuggestionsDisabled",
                appliedValue: .bool(true),
                revertValue: .bool(false)
            ),
            SystemTweakItem(
                id: "priv.safari.suggestions",
                title: "Disable Safari Search Suggestions",
                subtitle: "Stops Safari from preloading and sending search suggestions.",
                category: .privacy,
                domain: "com.apple.Safari",
                key: "SuppressSearchSuggestions",
                appliedValue: .bool(true),
                revertValue: .bool(false)
            ),
            SystemTweakItem(
                id: "priv.crashreporter",
                title: "Silence Crash Reporter Dialogs",
                subtitle: "Sets CrashReporter dialog type to 'none' to prevent popups.",
                category: .privacy,
                domain: "com.apple.CrashReporter",
                key: "DialogType",
                appliedValue: .string("none"),
                revertValue: .unset
            ),

            // Finder, Dock & UX Tweaks
            SystemTweakItem(
                id: "ux.wallpaper.click",
                title: "Prevent Wallpaper Click Hiding Windows",
                subtitle: "Stops clicking the desktop wallpaper from hiding all open app windows.",
                category: .finderAndUI,
                domain: "com.apple.WindowManager",
                key: "EnableStandardClickToShowDesktop",
                appliedValue: .bool(false),
                revertValue: .bool(true)
            ),
            SystemTweakItem(
                id: "ux.finder.posixpath",
                title: "Show Full Path in Finder Title Bar",
                subtitle: "Displays the full POSIX path in Finder window titles.",
                category: .finderAndUI,
                domain: "com.apple.finder",
                key: "_FXShowPosixPathInTitle",
                appliedValue: .bool(true),
                revertValue: .bool(false),
                restartProcess: "Finder"
            ),
            SystemTweakItem(
                id: "ux.finder.pathbar",
                title: "Show Finder Path Bar & Status Bar",
                subtitle: "Always displays the bottom path bar in Finder windows.",
                category: .finderAndUI,
                domain: "com.apple.finder",
                key: "ShowPathbar",
                appliedValue: .bool(true),
                revertValue: .bool(false),
                restartProcess: "Finder"
            ),
            SystemTweakItem(
                id: "ux.dsstore.network",
                title: "Avoid .DS_Store on Network Drives",
                subtitle: "Prevents macOS from creating .DS_Store clutter on SMB/NFS shares.",
                category: .finderAndUI,
                domain: "com.apple.desktopservices",
                key: "DSDontWriteNetworkStores",
                appliedValue: .bool(true),
                revertValue: .bool(false)
            ),
            SystemTweakItem(
                id: "ux.dsstore.usb",
                title: "Avoid .DS_Store on USB Volumes",
                subtitle: "Prevents macOS from creating .DS_Store clutter on external USB drives.",
                category: .finderAndUI,
                domain: "com.apple.desktopservices",
                key: "DSDontWriteUSBStores",
                appliedValue: .bool(true),
                revertValue: .bool(false)
            ),
            SystemTweakItem(
                id: "ux.dock.fast",
                title: "Instant Dock Auto-Hide",
                subtitle: "Removes the delay before the macOS Dock slides out.",
                category: .finderAndUI,
                domain: "com.apple.dock",
                key: "autohide-delay",
                appliedValue: .float(0),
                revertValue: .unset,
                restartProcess: "Dock"
            )
        ]
    }

    // MARK: - Read / Apply / Revert Tweaks

    public func loadTweaksWithCurrentState() -> [SystemTweakItem] {
        Self.catalog().map { item in
            var copy = item
            copy.isApplied = isTweakApplied(item)
            return copy
        }
    }

    public func isTweakApplied(_ item: SystemTweakItem) -> Bool {
        guard let output = try? processRunner.run(
            executablePath: defaultsExecutable,
            arguments: ["read", item.domain, item.key]
        ), output.succeeded else {
            return false
        }
        let raw = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch item.appliedValue {
        case .bool(let b):
            return b ? (raw == "1" || raw == "true" || raw == "yes") : (raw == "0" || raw == "false" || raw == "no")
        case .int(let i):
            return Int(raw) == i
        case .float(let f):
            return Double(raw).map { abs($0 - f) < 0.001 } ?? false
        case .string(let s):
            return raw == s.lowercased()
        case .unset:
            return false
        }
    }

    /// Returns a dry-run preview of the exact `defaults` commands that would run.
    public func dryRunDescription(for item: SystemTweakItem, apply: Bool) -> String {
        let targetVal = apply ? item.appliedValue : item.revertValue
        if targetVal == .unset {
            return "defaults delete \(item.domain) \(item.key)"
        }
        let args = targetVal.defaultsArguments.joined(separator: " ")
        return "defaults write \(item.domain) \(item.key) \(args)"
    }

    public func setTweak(_ item: SystemTweakItem, apply: Bool) throws {
        let targetVal = apply ? item.appliedValue : item.revertValue
        if targetVal == .unset {
            _ = try processRunner.run(
                executablePath: defaultsExecutable,
                arguments: ["delete", item.domain, item.key]
            )
        } else {
            let output = try processRunner.run(
                executablePath: defaultsExecutable,
                arguments: ["write", item.domain, item.key] + targetVal.defaultsArguments
            )
            if !output.succeeded {
                throw BackgroundAgentError.commandFailed(
                    output.stderr.isEmpty ? "defaults write failed (exit \(output.exitCode))." : output.stderr
                )
            }
        }

        if let proc = item.restartProcess {
            _ = try? processRunner.run(executablePath: "/usr/bin/killall", arguments: [proc])
        }
    }

    // MARK: - Enterprise Configuration Profile (.mobileconfig)

    /// Generates a reversible Apple Intelligence restriction `.mobileconfig` profile (SIP-safe).
    public func generateAppleIntelligenceBlockProfile() -> String {
        let uuid1 = UUID().uuidString
        let uuid2 = UUID().uuidString
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>PayloadContent</key>
            <array>
                <dict>
                    <key>PayloadDisplayName</key>
                    <string>MacPulse Apple Intelligence Restrictions</string>
                    <key>PayloadIdentifier</key>
                    <string>com.macpulse.ai-restrictions.\(uuid1)</string>
                    <key>PayloadType</key>
                    <string>com.apple.applicationaccess</string>
                    <key>PayloadUUID</key>
                    <string>\(uuid1)</string>
                    <key>PayloadVersion</key>
                    <integer>1</integer>
                    <key>allowWritingTools</key>
                    <false/>
                    <key>allowGenmoji</key>
                    <false/>
                    <key>allowImagePlayground</key>
                    <false/>
                    <key>allowExternalIntelligenceIntegrations</key>
                    <false/>
                    <key>allowMailSummary</key>
                    <false/>
                    <key>allowNotesTranscriptionSummary</key>
                    <false/>
                    <key>allowSafariSummary</key>
                    <false/>
                </dict>
            </array>
            <key>PayloadDisplayName</key>
            <string>MacPulse - Disable Apple Intelligence</string>
            <key>PayloadIdentifier</key>
            <string>com.macpulse.profile.disable-ai</string>
            <key>PayloadRemovalDisallowed</key>
            <false/>
            <key>PayloadType</key>
            <string>Configuration</string>
            <key>PayloadUUID</key>
            <string>\(uuid2)</string>
            <key>PayloadVersion</key>
            <integer>1</integer>
        </dict>
        </plist>
        """
    }

    // MARK: - AI Assets Scanner & Purger

    /// Scans user & `/Library/AssetsV2` directories for Apple Intelligence / generative model caches.
    public func scanAIAssets(homeDirectory: URL? = nil, systemLibrary: URL? = nil) -> [AIAssetItem] {
        let fm = FileManager.default
        let home = homeDirectory ?? fm.homeDirectoryForCurrentUser
        let userLib = home.appendingPathComponent("Library", isDirectory: true)
        let sysLib = systemLibrary ?? URL(fileURLWithPath: "/Library", isDirectory: true)

        var items: [AIAssetItem] = []

        // User-space AI caches
        let userCandidates: [(URL, String)] = [
            (userLib.appendingPathComponent("Caches/com.apple.generativeexperiences"), "Generative Experiences Cache"),
            (userLib.appendingPathComponent("Caches/com.apple.intelligenceplatform"), "Intelligence Platform Cache"),
            (userLib.appendingPathComponent("Caches/com.apple.siri"), "Siri Cache"),
            (userLib.appendingPathComponent("Assistant"), "Assistant User Data")
        ]
        for (url, label) in userCandidates where fm.fileExists(atPath: url.path) {
            let size = sizeCalculator.directorySize(at: url)
            if size > 0 {
                items.append(AIAssetItem(url: url, name: label, size: size, requiresAdmin: false))
            }
        }

        // System-wide /Library/AssetsV2 generative model assets (SIP-free /Library path)
        let assetsV2 = sysLib.appendingPathComponent("AssetsV2", isDirectory: true)
        if let contents = try? fm.contentsOfDirectory(at: assetsV2, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for child in contents {
                let lower = child.lastPathComponent.lowercased()
                if lower.contains("uaf_fm") || lower.contains("generativemodels") || lower.contains("foundationmodels") || lower.contains("visualintelligence") {
                    let size = sizeCalculator.directorySize(at: child)
                    if size > 0 {
                        items.append(AIAssetItem(url: child, size: size, requiresAdmin: true))
                    }
                }
            }
        }

        return items.sorted { $0.size > $1.size }
    }

    public func purgeAIAssets(_ items: [AIAssetItem]) -> AppUninstallResult {
        var purged: [String] = []
        var failures: [(path: String, reason: String)] = []
        var bytesFreed: Int64 = 0
        var adminItems: [AIAssetItem] = []

        for item in items {
            if item.requiresAdmin {
                adminItems.append(item)
                continue
            }
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                purged.append(item.url.path)
                bytesFreed += item.size
            } catch {
                failures.append((path: item.url.path, reason: error.localizedDescription))
            }
        }

        if !adminItems.isEmpty {
            let trashPath = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash").path
            let cmds = adminItems.map { item -> String in
                let src = shellSingleQuote(item.url.path)
                let dst = shellSingleQuote("\(trashPath)/\(UUID().uuidString.prefix(8))-\(item.url.lastPathComponent)")
                return "/bin/mv \(src) \(dst)"
            }.joined(separator: " && ")
            let escaped = cmds.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            let script = "do shell script \"\(escaped)\" with administrator privileges"
            if let out = try? processRunner.run(executablePath: "/usr/bin/osascript", arguments: ["-e", script]), out.succeeded {
                purged.append(contentsOf: adminItems.map(\.url.path))
                bytesFreed += adminItems.reduce(0) { $0 + $1.size }
            } else {
                for item in adminItems {
                    failures.append((path: item.url.path, reason: "Administrator authorization failed or was cancelled."))
                }
            }
        }

        return AppUninstallResult(
            appName: "AI Assets",
            trashedPaths: purged,
            failures: failures,
            bytesFreed: bytesFreed,
            terminatedRunningApp: false
        )
    }

    // MARK: - Time Machine Local Snapshots & Unavailable Simulators

    public func listTimeMachineSnapshots() -> [TimeMachineSnapshotItem] {
        guard let output = try? processRunner.run(
            executablePath: "/usr/bin/tmutil",
            arguments: ["listlocalsnapshots", "/"]
        ), output.succeeded else {
            return []
        }
        return parseTimeMachineSnapshots(output.stdout)
    }

    public func parseTimeMachineSnapshots(_ text: String) -> [TimeMachineSnapshotItem] {
        var snapshots: [TimeMachineSnapshotItem] = []
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("com.apple.TimeMachine.") {
                let datePart = trimmed
                    .replacingOccurrences(of: "com.apple.TimeMachine.", with: "")
                    .replacingOccurrences(of: ".local", with: "")
                snapshots.append(TimeMachineSnapshotItem(snapshotName: trimmed, dateLabel: datePart))
            }
        }
        return snapshots
    }

    public func deleteTimeMachineSnapshot(_ snapshot: TimeMachineSnapshotItem) -> (succeeded: Bool, message: String) {
        let escaped = shellSingleQuote(snapshot.dateLabel)
        let cmd = "/usr/bin/tmutil deletelocalsnapshots \(escaped)"
        let appleEscaped = cmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(appleEscaped)\" with administrator privileges"
        do {
            let output = try processRunner.run(executablePath: "/usr/bin/osascript", arguments: ["-e", script])
            return output.succeeded
                ? (true, "Deleted local snapshot '\(snapshot.dateLabel)'.")
                : (false, output.stderr.isEmpty ? "Snapshot deletion failed." : output.stderr)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    public func deleteUnavailableSimulators() -> (succeeded: Bool, message: String) {
        do {
            let output = try processRunner.run(
                executablePath: "/usr/bin/xcrun",
                arguments: ["simctl", "delete", "unavailable"]
            )
            return output.succeeded
                ? (true, "Deleted unavailable Xcode simulators.")
                : (false, output.stderr.isEmpty ? "simctl failed (exit \(output.exitCode))." : output.stderr)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    private func shellSingleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
