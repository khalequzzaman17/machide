import Foundation

/// Describes how an item's visibility is determined on macOS.
public enum VisibilityStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case visible = "Visible"
    case hiddenByFlag = "Hidden (BSD Flag)"
    case hiddenByDotPrefix = "Hidden (Dot-Prefixed)"
    case hiddenByBoth = "Hidden (Flag + Dot)"

    public var isHidden: Bool {
        self != .visible
    }

    public var hasBSDFlag: Bool {
        self == .hiddenByFlag || self == .hiddenByBoth
    }

    public var isDotPrefixed: Bool {
        self == .hiddenByDotPrefix || self == .hiddenByBoth
    }

    public var shortLabel: String {
        switch self {
        case .visible:
            return "Visible"
        case .hiddenByFlag:
            return "BSD Hidden"
        case .hiddenByDotPrefix:
            return "Dot-Prefixed"
        case .hiddenByBoth:
            return "Flag + Dot"
        }
    }

    public var explanation: String {
        switch self {
        case .visible:
            return "Item is visible in Finder and standard directory listings."
        case .hiddenByFlag:
            return "Hidden via the macOS BSD UF_HIDDEN flag (chflags hidden). Filename is unchanged."
        case .hiddenByDotPrefix:
            return "Hidden because its filename begins with a dot (.). Standard Unix/macOS convention."
        case .hiddenByBoth:
            return "Both dot-prefixed and marked with the BSD UF_HIDDEN flag."
        }
    }
}
