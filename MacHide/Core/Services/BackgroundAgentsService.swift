import Foundation

public enum BackgroundAgentError: LocalizedError {
    case commandFailed(String)

    public var errorDescription: String? {
        switch self {
        case .commandFailed(let reason):
            return reason
        }
    }
}

/// Discovers and manages macOS LaunchAgents and LaunchDaemons.
public final class BackgroundAgentsService: @unchecked Sendable {
    private let processRunner: ProcessRunning

    public init(processRunner: ProcessRunning = SystemProcessRunner()) {
        self.processRunner = processRunner
    }

    public static var defaultLocations: [(URL, BackgroundAgentScope)] {
        let userAgents = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        return [
            (userAgents, .userAgent),
            (URL(fileURLWithPath: "/Library/LaunchAgents", isDirectory: true), .globalAgent),
            (URL(fileURLWithPath: "/Library/LaunchDaemons", isDirectory: true), .systemDaemon)
        ]
    }

    /// Discovers all LaunchAgents and LaunchDaemons and checks their current `launchctl` loaded status.
    public func discoverAgents(
        locations: [(URL, BackgroundAgentScope)]? = nil
    ) -> [BackgroundAgentItem] {
        let fm = FileManager.default
        let searchLocations = locations ?? Self.defaultLocations
        let loadedLabels = fetchLoadedLabels()

        var agents: [BackgroundAgentItem] = []
        var seenPaths = Set<String>()

        for (dir, scope) in searchLocations {
            guard let contents = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }

            for plistURL in contents where plistURL.pathExtension.lowercased() == "plist" {
                let path = plistURL.standardizedFileURL.path
                guard !seenPaths.contains(path) else { continue }
                seenPaths.insert(path)

                guard let dict = NSDictionary(contentsOf: plistURL) as? [String: Any] else {
                    continue
                }

                let label = (dict["Label"] as? String) ?? plistURL.deletingPathExtension().lastPathComponent
                let program = (dict["Program"] as? String)
                    ?? (dict["ProgramArguments"] as? [String])?.first
                let runAtLoad = (dict["RunAtLoad"] as? Bool) ?? false
                let keepAlive = (dict["KeepAlive"] as? Bool) ?? (dict["KeepAlive"] != nil)

                agents.append(BackgroundAgentItem(
                    label: label,
                    plistURL: plistURL,
                    scope: scope,
                    programPath: program,
                    runAtLoad: runAtLoad,
                    keepAlive: keepAlive,
                    isLoaded: loadedLabels.contains(label)
                ))
            }
        }

        return agents.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    /// Enables (loads) or disables (unloads) a LaunchAgent or LaunchDaemon.
    public func setAgentEnabled(_ agent: BackgroundAgentItem, enabled: Bool) throws {
        let subcommand = enabled ? "load" : "unload"
        if agent.scope.requiresAdmin {
            let escaped = shellSingleQuote(agent.plistURL.path)
            try runAdminShellCommand("/bin/launchctl \(subcommand) -w \(escaped)")
        } else {
            let output = try processRunner.run(
                executablePath: "/bin/launchctl",
                arguments: [subcommand, "-w", agent.plistURL.path]
            )
            if !output.succeeded {
                throw BackgroundAgentError.commandFailed(
                    output.stderr.isEmpty ? "launchctl \(subcommand) failed (exit \(output.exitCode))." : output.stderr
                )
            }
        }
    }

    /// Unloads and moves a LaunchAgent/LaunchDaemon plist to the Trash.
    public func removeAgent(_ agent: BackgroundAgentItem) throws {
        if agent.scope.requiresAdmin {
            let escaped = shellSingleQuote(agent.plistURL.path)
            let userTrash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash").path
            let dest = shellSingleQuote("\(userTrash)/\(UUID().uuidString.prefix(8))-\(agent.plistURL.lastPathComponent)")
            try runAdminShellCommand("/bin/launchctl unload -w \(escaped) 2>/dev/null || true && /bin/mv \(escaped) \(dest)")
        } else {
            _ = try? processRunner.run(
                executablePath: "/bin/launchctl",
                arguments: ["unload", "-w", agent.plistURL.path]
            )
            try FileManager.default.trashItem(at: agent.plistURL, resultingItemURL: nil)
        }
    }

    private func fetchLoadedLabels() -> Set<String> {
        guard let output = try? processRunner.run(
            executablePath: "/bin/launchctl",
            arguments: ["list"]
        ), output.succeeded else {
            return []
        }

        var labels = Set<String>()
        for line in output.stdout.components(separatedBy: .newlines).dropFirst() {
            let parts = line.split(whereSeparator: { $0 == "\t" || $0 == " " })
            if let label = parts.last, !label.isEmpty {
                labels.insert(String(label))
            }
        }
        return labels
    }

    private func runAdminShellCommand(_ command: String) throws {
        let appleScriptEscaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(appleScriptEscaped)\" with administrator privileges"
        let output = try processRunner.run(executablePath: "/usr/bin/osascript", arguments: ["-e", script])
        if !output.succeeded {
            throw BackgroundAgentError.commandFailed(
                output.stderr.isEmpty ? "Administrator authorization failed or was cancelled." : output.stderr
            )
        }
    }

    private func shellSingleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
