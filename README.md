# MacPulse — macOS System Health, Uninstaller, Cleaner & Visibility Suite

MacPulse (evolved from MacHide) is a native macOS utility built with **Swift** and **SwiftUI** (MVVM architecture, minimum deployment target **macOS 13.0**) combining complete **App Uninstallation**, **Junk & Space Management**, **Background Agents & Homebrew Control**, **macOS Maintenance**, and **File/Folder Visibility Management**.

> **Important Security Note:** Hiding a file or folder via BSD flags (`chflags hidden`) or dot-prefixing only conceals it from standard Finder and directory views. **Hiding is not encryption or password protection.**

---

## Features

- **Dark-Mode Native macOS UI:** Built with SwiftUI `NavigationSplitView`, rounded cards, SF Symbols, and native macOS dialogs.
- **Dashboard & Smart Scan:**
  - Displays total scanned items, hidden files, hidden folders, visible files, visible folders, and current Finder `AppleShowAllFiles` status.
  - Global Finder visibility controls (**Show All Hidden Items**, **Hide All Hidden Items**, **Refresh Finder**, **Arrange Icons** by name).
  - **Smart Scan** one-click checkup across System & Dev Junk, Orphaned Leftovers, and Downloads Installers.
  - Directory quick actions (**Show Hidden Files/Folders Only**, **Hide Visible Files/Folders Only**).
- **App Uninstaller, Orphaned Leftovers & Plugins:**
  - Discovers installed `.app` bundles (with drag-and-drop support), Mach-O architecture (`Apple Silicon` / `Universal` / `Intel`), code signature status, and Gatekeeper `com.apple.quarantine` inspection/removal.
  - Scans `Application Support`, `Containers`, `Group Containers`, `Preferences`, `Caches`, `HTTPStorages`, `Saved State`, `WebKit`, `Logs`, `LaunchAgents`/`Daemons`, `Cookies`, and `/var/db/receipts` (`.bom` via `lsbom`).
  - Supports **Quit & Uninstall** (moves to Trash with optional admin elevation), **Reset App**, **Orphaned Leftovers** cleanup, and **System Plugins** (`Audio Plug-Ins`, `PreferencePanes`, `QuickLook`).
- **Junk & Space (Cleaner, Large Files, Duplicates, Space Lens):**
  - Cleans User Caches, Logs, Xcode DerivedData, SwiftPM/Homebrew/npm/Composer caches, and Trash.
  - Finds large files & `.dmg`/`.pkg`/`.iso` installers, SHA-256 verified **Duplicate Files**, and visual **Space Lens** folder size breakdowns.
- **Background Agents & Maintenance Toolkit:**
  - Manages `LaunchAgents` and `LaunchDaemons` (`launchctl` enable/disable/remove), Browser & IDE Extensions (`Chrome`, `Arc`, `Brave`, `Edge`, `VS Code`, `Cursor`), and one-click macOS maintenance (`Flush DNS`, `Rebuild LaunchServices`, `Reset Icon Cache`, `Reindex Spotlight`).
- **Menu Bar Health Monitor & CLI Companion (`machide-cli`):**
  - Live Disk Free, RAM usage, Running Apps quitter, and quick actions in the Menu Bar, plus `machide` CLI commands (`status`, `global`, `hide`, `show`, `apps`, `uninstall`, `orphans`, `agents`, `arrange-finder`).
- **File Explorer:**
  - Browse local directories, navigate parent/child folders, search in real time, and filter by `All`, `Files`, `Folders`, `Hidden`, or `Visible`.
  - Multi-select items with batch Hide/Show actions, context menu (`Hide`, `Show`, `Rename to Unhide...`, `Reveal in Finder`), and drag-and-drop support.
- **Dual Visibility Engine:**
  - **Global Finder Visibility:** Reads and updates `com.apple.finder AppleShowAllFiles` via `/usr/bin/defaults`, verifies the written value, and refreshes Finder only when the state actually changes.
  - **Individual Item Visibility:** Uses `/usr/bin/chflags` (`hidden` / `nohidden`) with explicit executable paths and argument arrays (safe with spaces, quotes, and special characters), and verifies the resulting BSD `UF_HIDDEN` flag via `lstat(2)`.
- **Dot-Prefixed Item Awareness:**
  - Separately detects dot-prefixed items (`.env`, `.git`, `.ssh`, `.config`) vs. BSD `UF_HIDDEN` flags.
  - Never renames dot-prefixed or system-managed items automatically; provides an explicit, confirmation-gated **Rename to Unhide** option for non-system user dotfiles.
- **Safety & Undo History:**
  - Protects critical macOS system directories (`/System`, `/Library`, `/usr`, `/bin`, `/sbin`, `/private`, `/dev`, `/var`, `/cores`, `/Applications`) and warns on system-managed items (`.DS_Store`, etc.).
  - Never deletes, moves, or overwrites file contents; never follows symbolic links during recursive operations unless explicitly enabled.
  - Full **Activity History** with one-click **Undo** for reversible operations.

---

## Project Architecture (MVVM)

```
MacHide/
├── MacHide.xcodeproj/          # Complete Xcode project (MacHide + MacHideCore + MacHideTests)
├── MacHide/
│   ├── App/MacHideApp.swift    # SwiftUI @main entry point
│   ├── Core/
│   │   ├── Models/             # FileItem, VisibilityStatus, ScanSummary, ActivityRecord, AppSettings
│   │   ├── Services/           # ProcessRunner, FinderVisibilityService, ItemVisibilityService,
│   │   │                       # DirectoryScannerService, SafetyGuardService, ActivityHistoryService
│   │   └── ViewModels/         # AppViewModel, FileExplorerViewModel, BulkOperationsViewModel
│   ├── Views/                  # Dashboard, FileExplorer, HiddenItems, BulkOperations, ActivityHistory, Settings
│   ├── Assets.xcassets/        # AppIcon.appiconset
│   ├── Info.plist
│   └── MacHide.entitlements
├── MacHideTests/               # Automated unit & integration tests (temporary directories only)
└── scripts/
    ├── generate_icon.swift     # Generates AppIcon PNG assets
    └── build_dmg.sh            # Builds MacHide.app and packages MacHide-1.0.0.dmg
```

---

## Build & Run Instructions (From Source / GitHub)

Generated build outputs (`build/`, `*.dmg`, `*.app`) and generated icon PNGs (`MacHide/Assets.xcassets/AppIcon.appiconset/*.png`) are excluded via `.gitignore` so the repository stays clean. Everything is generated automatically during build.

### Option 1: Build Universal Binary (`arm64` + `x86_64`) & DMG via Script (Recommended)
```bash
git clone https://github.com/your-username/machide.git
cd machide
chmod +x scripts/build_dmg.sh

# Build Universal MacHide.app + MacHide-1.0.0.dmg (also generates app icons):
./scripts/build_dmg.sh

# Or build DMG AND install directly to /Applications/MacHide.app:
./scripts/build_dmg.sh --install
```
This automatically runs `swift scripts/generate_icon.swift` to create the icon assets, compiles Universal Binaries (`arm64` + `x86_64`) for `MacHide`, `MacHideCore`, and `machide-cli`, and packages `build/MacHide-1.0.0.dmg`.

### Option 2: Using Xcode
1. Generate the icon PNGs first (if not already built via `build_dmg.sh`):
   ```bash
   swift scripts/generate_icon.swift
   ```
2. Open `MacHide.xcodeproj` in Xcode 15 or newer (macOS 13.0+ deployment target).
3. Select the **MacHide** scheme and press `Cmd + R` to build and run.
4. Press `Cmd + U` to run the `MacHideTests` suite.

### CLI Companion (`machide-cli`)
Once installed in `/Applications`, you can also manage visibility from Terminal:
```bash
/Applications/MacHide.app/Contents/MacOS/machide-cli status
/Applications/MacHide.app/Contents/MacOS/machide-cli global show
/Applications/MacHide.app/Contents/MacOS/machide-cli hide /path/to/folder --recursive
```

### Installing from DMG
1. Open `build/MacHide-1.0.0.dmg`.
2. Drag **MacHide.app** into the **Applications** folder.
3. On first launch (if ad-hoc signed for local use), right-click **MacHide.app** → **Open** (or allow in **System Settings → Privacy & Security**).

---

## Release & Distribution Checklist

For public distribution outside your own Mac, pass `SIGN_IDENTITY` and `NOTARY_PROFILE` to `scripts/build_dmg.sh`:
```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="AC_NOTARY_PROFILE" \
./scripts/build_dmg.sh
```
This signs `MacHide.app` with Hardened Runtime, creates `build/MacHide-1.0.0.dmg`, submits it via `xcrun notarytool`, and staples the notarization ticket.

---

## Running Automated Tests

All tests use isolated temporary directories and never modify real system directories or your active Finder preferences:
- In Xcode: `Cmd + U` (or `xcodebuild test -project MacHide.xcodeproj -scheme MacHide`).
- With Command Line Tools: compile `MacHideCore` and `MacHideTests/MacHideTests.swift` with `swiftc` and execute the test runner.

---

## License

MacHide is licensed under the [MIT License](LICENSE).
