import Foundation

/// Categories for RemoveMacAI-inspired system tweaks.
public enum SystemTweakCategory: String, CaseIterable, Identifiable, Sendable {
    case appleIntelligence = "Apple Intelligence & AI"
    case privacy = "Privacy & Telemetry"
    case finderAndUI = "Finder, Dock & UX"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .appleIntelligence:
            return "brain.head.profile"
        case .privacy:
            return "hand.raised.fill"
        case .finderAndUI:
            return "macwindow"
        }
    }
}

/// Value type written to macOS `defaults` for a tweak.
public enum DefaultsTweakValue: Hashable, Sendable {
    case bool(Bool)
    case int(Int)
    case float(Double)
    case string(String)
    case unset

    public var defaultsArguments: [String] {
        switch self {
        case .bool(let v):
            return ["-bool", v ? "YES" : "NO"]
        case .int(let v):
            return ["-int", "\(v)"]
        case .float(let v):
            return ["-float", "\(v)"]
        case .string(let v):
            return ["-string", v]
        case .unset:
            return []
        }
    }
}

/// A reversible macOS preference tweak (Apple Intelligence, Privacy, or UX).
public struct SystemTweakItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let category: SystemTweakCategory
    public let domain: String
    public let key: String
    public let appliedValue: DefaultsTweakValue
    public let revertValue: DefaultsTweakValue
    public let restartProcess: String?
    public var isApplied: Bool

    public init(
        id: String,
        title: String,
        subtitle: String,
        category: SystemTweakCategory,
        domain: String,
        key: String,
        appliedValue: DefaultsTweakValue,
        revertValue: DefaultsTweakValue,
        restartProcess: String? = nil,
        isApplied: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.category = category
        self.domain = domain
        self.key = key
        self.appliedValue = appliedValue
        self.revertValue = revertValue
        self.restartProcess = restartProcess
        self.isApplied = isApplied
    }
}

/// A local Apple Intelligence / generative AI model or cache directory discovered on disk.
public struct AIAssetItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let size: Int64
    public let requiresAdmin: Bool
    public var isSelected: Bool

    public init(url: URL, name: String? = nil, size: Int64, requiresAdmin: Bool, isSelected: Bool = true) {
        self.id = url.standardizedFileURL.path
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.size = size
        self.requiresAdmin = requiresAdmin
        self.isSelected = isSelected
    }
}

/// A local APFS Time Machine snapshot.
public struct TimeMachineSnapshotItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let snapshotName: String
    public let dateLabel: String

    public init(snapshotName: String, dateLabel: String) {
        self.id = snapshotName
        self.snapshotName = snapshotName
        self.dateLabel = dateLabel
    }
}
