import Foundation

/// Scope of a macOS LaunchAgent or LaunchDaemon plist.
public enum BackgroundAgentScope: String, CaseIterable, Identifiable, Sendable {
    case userAgent = "User LaunchAgent"
    case globalAgent = "Global LaunchAgent"
    case systemDaemon = "System LaunchDaemon"

    public var id: String { rawValue }

    public var requiresAdmin: Bool {
        self != .userAgent
    }
}

/// Represents a LaunchAgent or LaunchDaemon entry discovered on macOS.
public struct BackgroundAgentItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let plistURL: URL
    public let scope: BackgroundAgentScope
    public let programPath: String?
    public let runAtLoad: Bool
    public let keepAlive: Bool
    public var isLoaded: Bool

    public init(
        id: String? = nil,
        label: String,
        plistURL: URL,
        scope: BackgroundAgentScope,
        programPath: String?,
        runAtLoad: Bool,
        keepAlive: Bool,
        isLoaded: Bool
    ) {
        self.id = id ?? plistURL.standardizedFileURL.path
        self.label = label
        self.plistURL = plistURL
        self.scope = scope
        self.programPath = programPath
        self.runAtLoad = runAtLoad
        self.keepAlive = keepAlive
        self.isLoaded = isLoaded
    }
}
