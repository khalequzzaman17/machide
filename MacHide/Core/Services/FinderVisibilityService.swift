import Foundation

public enum FinderVisibilityError: LocalizedError, Equatable {
    case readFailed(String)
    case writeFailed(String)
    case verificationFailed(expected: Bool, actual: Bool)
    case refreshFailed(String)

    public var errorDescription: String? {
        switch self {
        case .readFailed(let reason):
            return "Unable to read Finder visibility preference: \(reason)"
        case .writeFailed(let reason):
            return "Unable to update Finder visibility preference: \(reason)"
        case .verificationFailed(let expected, let actual):
            return "Finder preference verification failed: expected \(expected ? "YES" : "NO"), got \(actual ? "YES" : "NO")."
        case .refreshFailed(let reason):
            return "Finder preference updated, but Finder refresh failed: \(reason)"
        }
    }
}

/// Manages global Finder hidden-file visibility (`com.apple.finder AppleShowAllFiles`).
public final class FinderVisibilityService: @unchecked Sendable {
    public static let defaultDomain = "com.apple.finder"
    public static let preferenceKey = "AppleShowAllFiles"

    private let domain: String
    private let processRunner: ProcessRunning
    private let defaultsExecutable = "/usr/bin/defaults"
    private let killallExecutable = "/usr/bin/killall"
    private let osascriptExecutable = "/usr/bin/osascript"

    public init(
        domain: String = FinderVisibilityService.defaultDomain,
        processRunner: ProcessRunning = SystemProcessRunner()
    ) {
        self.domain = domain
        self.processRunner = processRunner
    }

    /// Reads the current `AppleShowAllFiles` preference. Returns `false` if the key is unset.
    public func readShowAllFiles() throws -> Bool {
        let output = try processRunner.run(
            executablePath: defaultsExecutable,
            arguments: ["read", domain, Self.preferenceKey]
        )

        if !output.succeeded {
            // `defaults read` exits with 1 when the domain or key does not exist yet (Finder default is hidden = false)
            let combined = (output.stderr + " " + output.stdout).lowercased()
            if combined.contains("does not exist") || combined.contains("not found") {
                return false
            }
            throw FinderVisibilityError.readFailed(output.stderr.isEmpty ? "exit code \(output.exitCode)" : output.stderr)
        }

        return Self.parseDefaultsBool(output.stdout)
    }

    /// Sets `AppleShowAllFiles` to the requested state, verifies it, and optionally refreshes Finder
    /// only if the state actually changed.
    @discardableResult
    public func setShowAllFiles(
        _ showAll: Bool,
        refreshFinderIfChanged: Bool = true
    ) throws -> (changed: Bool, refreshedFinder: Bool) {
        let current = try readShowAllFiles()
        if current == showAll {
            return (changed: false, refreshedFinder: false)
        }

        let valueArg = showAll ? "YES" : "NO"
        let writeOutput = try processRunner.run(
            executablePath: defaultsExecutable,
            arguments: ["write", domain, Self.preferenceKey, "-bool", valueArg]
        )

        guard writeOutput.succeeded else {
            throw FinderVisibilityError.writeFailed(
                writeOutput.stderr.isEmpty ? "exit code \(writeOutput.exitCode)" : writeOutput.stderr
            )
        }

        // Also override macOS system-wide Open/Save dialog default (NSGlobalDomain)
        // and flush cfprefsd so macOS defaults never override MacHide after restart.
        if domain == Self.defaultDomain {
            _ = try? processRunner.run(
                executablePath: defaultsExecutable,
                arguments: ["write", "NSGlobalDomain", Self.preferenceKey, "-bool", valueArg]
            )
            CFPreferencesAppSynchronize("com.apple.finder" as CFString)
            CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        }

        let verified = try readShowAllFiles()
        guard verified == showAll else {
            throw FinderVisibilityError.verificationFailed(expected: showAll, actual: verified)
        }

        var didRefresh = false
        if refreshFinderIfChanged && domain == Self.defaultDomain {
            try refreshFinder()
            didRefresh = true
        }

        return (changed: true, refreshedFinder: didRefresh)
    }

    /// Restarts Finder so preference changes take effect immediately.
    public func refreshFinder() throws {
        let output = try processRunner.run(
            executablePath: killallExecutable,
            arguments: ["Finder"]
        )
        if !output.succeeded {
            let err = output.stderr.lowercased()
            // If Finder wasn't running, macOS will launch it with the new preference when opened.
            if !err.contains("no matching processes") {
                throw FinderVisibilityError.refreshFailed(
                    output.stderr.isEmpty ? "exit code \(output.exitCode)" : output.stderr
                )
            }
        }
    }

    /// Sets Finder Icon View arrangement to "Keep Arranged By Name" on all open Finder windows
    /// so hiding/unhiding items never leaves scattered empty gaps.
    public func arrangeOpenFinderWindowsByName() {
        let script = """
        tell application "Finder"
            if not running then return
            set winCount to count of Finder windows
            repeat with i from 1 to winCount
                try
                    set w to Finder window i
                    if current view of w is icon view then
                        set arrangement of icon view options of w to arranged by name
                    end if
                end try
            end repeat
        end tell
        """
        _ = try? processRunner.run(
            executablePath: osascriptExecutable,
            arguments: ["-e", script]
        )
    }

    /// Sets Finder Icon View arrangement to "Keep Arranged By Name" for a specific folder if open in Finder.
    public func arrangeFinderFolderByName(at url: URL) {
        let escapedPath = url.standardizedFileURL.path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        tell application "Finder"
            if not running then return
            set targetFolder to POSIX file "\(escapedPath)" as alias
            try
                set cw to container window of targetFolder
                if current view of cw is icon view then
                    set arrangement of icon view options of cw to arranged by name
                end if
            end try
        end tell
        """
        _ = try? processRunner.run(
            executablePath: osascriptExecutable,
            arguments: ["-e", script]
        )
    }

    internal static func parseDefaultsBool(_ raw: String) -> Bool {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized == "1" || normalized == "yes" || normalized == "true"
    }
}
