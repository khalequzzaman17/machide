import Foundation
import Darwin

public enum SafetyDecision: Equatable, Sendable {
    case allowed
    case requiresWarning(String)
    case blocked(String)

    public var isAllowed: Bool {
        if case .allowed = self { return true }
        return false
    }

    public var isBlocked: Bool {
        if case .blocked = self { return true }
        return false
    }

    public var message: String? {
        switch self {
        case .allowed:
            return nil
        case .requiresWarning(let msg), .blocked(let msg):
            return msg
        }
    }
}

/// Enforces macOS system-location protections, symlink safety, and rename validation.
public struct SafetyGuardService: Sendable {
    public static let systemManagedNames: Set<String> = [
        ".DS_Store",
        ".localized",
        ".Trashes",
        ".Spotlight-V100",
        ".fseventsd",
        ".DocumentRevisions-V100",
        ".TemporaryItems",
        ".vol",
        ".file",
        ".VolumeIcon.icns"
    ]

    public static let criticalSecurityDotNames: Set<String> = [
        ".ssh",
        ".gnupg"
    ]

    /// Standard macOS user root folders whose own visibility must not be bulk-toggled,
    /// while normal user files/folders inside them remain manageable.
    public static let protectedUserRootFolderNames: Set<String> = [
        "Applications",
        "Desktop",
        "Documents",
        "Downloads",
        "Library",
        "Movies",
        "Music",
        "Pictures",
        "Public",
        ".Trash"
    ]

    /// Home subdirectories whose entire subtree is protected by default.
    public static let protectedHomeSubtreeNames: Set<String> = [
        "Library",
        ".ssh",
        ".gnupg"
    ]

    public init() {}

    /// Checks whether a URL is the user's home directory, a protected macOS user root folder,
    /// or inside a protected system or user-configured directory.
    /// Resolves symlinks on the parent path to prevent symlink-based bypasses.
    public func isProtectedLocation(_ url: URL, protectedDirectories: [String]) -> Bool {
        let standardizedPath = url.standardizedFileURL.path
        let parentResolvedPath = url.deletingLastPathComponent()
            .resolvingSymlinksInPath()
            .appendingPathComponent(url.lastPathComponent)
            .standardizedFileURL.path

        if standardizedPath == "/" || parentResolvedPath == "/" {
            return true
        }

        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        let cleanHome = homeURL.standardizedFileURL.path
        let resolvedHome = homeURL.resolvingSymlinksInPath().standardizedFileURL.path

        for candidate in [standardizedPath, parentResolvedPath] {
            if candidate == cleanHome || candidate == resolvedHome {
                return true
            }
            for rootName in Self.protectedUserRootFolderNames {
                let cleanRoot = "\(cleanHome)/\(rootName)"
                let resolvedRoot = "\(resolvedHome)/\(rootName)"
                if candidate == cleanRoot || candidate == resolvedRoot {
                    return true
                }
            }
            for subtreeName in Self.protectedHomeSubtreeNames {
                let cleanSubtree = "\(cleanHome)/\(subtreeName)"
                let resolvedSubtree = "\(resolvedHome)/\(subtreeName)"
                if candidate == cleanSubtree || candidate == resolvedSubtree
                    || candidate.hasPrefix(cleanSubtree + "/") || candidate.hasPrefix(resolvedSubtree + "/") {
                    return true
                }
            }
        }

        for protected in protectedDirectories {
            let cleanProtected = URL(fileURLWithPath: protected).standardizedFileURL.path
            let resolvedProtected = URL(fileURLWithPath: protected).resolvingSymlinksInPath().standardizedFileURL.path

            for candidate in [standardizedPath, parentResolvedPath] {
                for protectedCandidate in [cleanProtected, resolvedProtected] {
                    if candidate == protectedCandidate || candidate.hasPrefix(protectedCandidate + "/") {
                        return true
                    }
                }
            }
        }
        return false
    }

    /// Checks whether an item is a macOS system-managed file or root-owned item.
    public func isSystemManagedItem(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        if Self.systemManagedNames.contains(name) {
            return true
        }

        var statInfo = stat()
        if lstat(url.path, &statInfo) == 0 {
            // Root-owned items in non-user spaces or immutable system flags
            if statInfo.st_uid == 0 && getuid() != 0 {
                return true
            }
        }
        return false
    }

    /// Checks whether the URL is a symbolic link using `lstat` (does not follow the link).
    public func isSymbolicLink(_ url: URL) -> Bool {
        var statInfo = stat()
        guard lstat(url.path, &statInfo) == 0 else {
            return false
        }
        return (statInfo.st_mode & S_IFMT) == S_IFLNK
    }

    /// Evaluates whether a visibility flag change should proceed, warn, or be blocked.
    public func evaluateVisibilityChange(
        for url: URL,
        protectedDirectories: [String],
        allowProtectedOverride: Bool = false
    ) -> SafetyDecision {
        if isProtectedLocation(url, protectedDirectories: protectedDirectories) && !allowProtectedOverride {
            return .blocked("'\(url.path)' is inside a protected macOS location. Modify protected directories in Settings only if you understand the risk.")
        }

        if isSystemManagedItem(url) {
            return .requiresWarning("'\(url.lastPathComponent)' is a system-managed item. Modifying it may affect macOS or Finder behavior.")
        }

        return .allowed
    }

    /// Evaluates whether a dot-prefixed item may be explicitly renamed to unhide.
    public func evaluateRenameToUnhide(
        for url: URL,
        protectedDirectories: [String]
    ) -> SafetyDecision {
        let name = url.lastPathComponent

        guard name.hasPrefix("."), name != ".", name != ".." else {
            return .blocked("Only dot-prefixed items can be renamed to unhide.")
        }

        if isProtectedLocation(url, protectedDirectories: protectedDirectories) {
            return .blocked("Refusing to rename '\(name)' inside a protected system location.")
        }

        if Self.systemManagedNames.contains(name) || isSystemManagedItem(url) {
            return .blocked("Refusing to rename system-managed item '\(name)'.")
        }

        if Self.criticalSecurityDotNames.contains(name) {
            return .blocked("Refusing to rename critical security directory '\(name)' because doing so can break SSH/GPG keys.")
        }

        let strippedName = String(name.drop(while: { $0 == "." }))
        guard !strippedName.isEmpty else {
            return .blocked("Cannot strip leading dots from '\(name)' because the resulting name would be empty.")
        }

        let destination = url.deletingLastPathComponent().appendingPathComponent(strippedName)
        if FileManager.default.fileExists(atPath: destination.path) {
            return .blocked("Cannot rename '\(name)' to '\(strippedName)' because '\(strippedName)' already exists in this folder.")
        }

        return .allowed
    }

    /// Computes the proposed visible name when stripping leading dots.
    public func proposedVisibleName(for dotPrefixedName: String) -> String? {
        guard dotPrefixedName.hasPrefix(".") else { return nil }
        let stripped = String(dotPrefixedName.drop(while: { $0 == "." }))
        return stripped.isEmpty ? nil : stripped
    }
}
