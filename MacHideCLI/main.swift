import Foundation
import MacHideCore

struct MacHideCLI {
    static func run() -> Int32 {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let command = args.first else {
            printUsage()
            return 0
        }

        let finderService = FinderVisibilityService()
        let itemService = ItemVisibilityService()
        let watcherService = FolderWatcherService()
        let settings = SettingsStore().load()

        switch command {
        case "status":
            do {
                let showAll = try finderService.readShowAllFiles()
                let rules = watcherService.loadRules()
                print("Finder AppleShowAllFiles: \(showAll ? "YES (Showing All)" : "NO (Standard)")")
                print("Saved Folder Rules: \(rules.count)")
                return 0
            } catch {
                fputs("Error: \(error.localizedDescription)\n", stderr)
                return 1
            }

        case "global":
            guard args.count >= 2 else {
                fputs("Usage: machide global <show|hide>\n", stderr)
                return 1
            }
            let sub = args[1].lowercased()
            guard sub == "show" || sub == "hide" else {
                fputs("Unknown global action '\(sub)'. Use 'show' or 'hide'.\n", stderr)
                return 1
            }
            do {
                let showAll = (sub == "show")
                let result = try finderService.setShowAllFiles(showAll, refreshFinderIfChanged: settings.autoRefreshFinderOnGlobalChange)
                print("Global Finder visibility set to \(showAll ? "YES" : "NO") (changed: \(result.changed), refreshedFinder: \(result.refreshedFinder))")
                return 0
            } catch {
                fputs("Error: \(error.localizedDescription)\n", stderr)
                return 1
            }

        case "hide", "show":
            let hide = (command == "hide")
            let recursive = args.contains("--recursive") || args.contains("-r")
            let paths = args.dropFirst().filter { $0 != "--recursive" && $0 != "-r" }
            guard !paths.isEmpty else {
                fputs("Usage: machide \(command) <path>... [--recursive]\n", stderr)
                return 1
            }
            let urls = paths.map { URL(fileURLWithPath: $0).standardizedFileURL }
            let result = itemService.applyVisibility(
                to: urls,
                hide: hide,
                recursive: recursive,
                followSymlinks: settings.followSymbolicLinksRecursively,
                protectedDirectories: settings.protectedDirectories
            )
            print("\(hide ? "Hidden" : "Unhidden"): \(result.succeededPaths.count) succeeded, \(result.failures.count) failed")
            for failure in result.failures {
                fputs("  Failed [\(failure.path)]: \(failure.reason)\n", stderr)
            }
            return result.failures.isEmpty ? 0 : 1

        case "apply-rules":
            let updated = watcherService.applyAllSavedRules(protectedDirectories: settings.protectedDirectories)
            print("Applied saved folder rules (\(updated) item(s) updated).")
            return 0

        case "--help", "-h", "help":
            printUsage()
            return 0

        default:
            fputs("Unknown command '\(command)'.\n", stderr)
            printUsage()
            return 1
        }
    }

    static func printUsage() {
        print("""
        MacHide CLI Companion (machide)

        Usage:
          machide status                         Show current Finder visibility & saved rules count
          machide global <show|hide>             Toggle global Finder & Open/Save hidden visibility
          machide hide <path>... [--recursive]   Hide files/folders using BSD UF_HIDDEN flag
          machide show <path>... [--recursive]   Unhide files/folders using BSD UF_HIDDEN flag
          machide apply-rules                    Apply all saved background folder rules now
        """)
    }
}

exit(MacHideCLI.run())
