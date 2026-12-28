import SwiftUI
import AppKit
import MacHideCore

@MainActor
final class MacHideServicesProvider: NSObject {
    weak var viewModel: AppViewModel?

    init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    @objc func hideItems(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        handleService(pboard: pboard, hide: true)
    }

    @objc func unhideItems(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        handleService(pboard: pboard, hide: false)
    }

    private func handleService(pboard: NSPasteboard, hide: Bool) {
        guard let urls = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else {
            return
        }
        viewModel?.executeVisibilityChange(urls: urls, hide: hide, recursive: false)
    }
}

final class MacHideAppDelegate: NSObject, NSApplicationDelegate {
    var servicesProvider: MacHideServicesProvider?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSUpdateDynamicServices()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep MacHide running in the Menu Bar so background folder rules continue watching future files.
        return false
    }
}

@main
struct MacHideApp: App {
    @NSApplicationDelegateAdaptor(MacHideAppDelegate.self) private var appDelegate
    @StateObject private var appViewModel = AppViewModel()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup(id: "main") {
            MainContentView(viewModel: appViewModel)
                .preferredColorScheme(.dark)
                .frame(minWidth: 1020, minHeight: 680)
                .onAppear {
                    let provider = MacHideServicesProvider(viewModel: appViewModel)
                    appDelegate.servicesProvider = provider
                    NSApplication.shared.servicesProvider = provider
                    appViewModel.bootstrap()
                }
        }
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About MacHide") {
                    NSApplication.shared.activate(ignoringOtherApps: true)
                    openWindow(id: "about")
                }
            }
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Visibility") {
                Button("Rescan Current Folder") {
                    appViewModel.scanCurrentDirectory()
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("Refresh Finder Status") {
                    appViewModel.refreshFinderStatus()
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Button("Toggle Global Finder Visibility") {
                    appViewModel.setGlobalFinderVisibility(!appViewModel.finderShowAllFiles)
                }
                .keyboardShortcut("h", modifiers: [.command, .shift])

                Divider()

                Button("Command Palette...") {
                    appViewModel.showCommandPalette = true
                }
                .keyboardShortcut("k", modifiers: .command)
            }
        }

        MenuBarExtra("MacHide", systemImage: appViewModel.finderShowAllFiles ? "eye.fill" : "eye.slash.fill") {
            Text("Finder: \(appViewModel.finderShowAllFiles ? "Showing All Hidden" : "Standard")")
            if !appViewModel.folderRules.isEmpty {
                Text("Watched Folder Rules: \(appViewModel.folderRules.count)")
            }

            Divider()

            Button(appViewModel.finderShowAllFiles ? "✓ Show All Hidden Items" : "Show All Hidden Items") {
                appViewModel.setGlobalFinderVisibility(true)
            }
            Button(!appViewModel.finderShowAllFiles ? "✓ Hide All Hidden Items" : "Hide All Hidden Items") {
                appViewModel.setGlobalFinderVisibility(false)
            }

            if let health = appViewModel.healthSnapshot {
                let freeDisk = ByteCountFormatter.string(fromByteCount: health.diskFreeBytes, countStyle: .file)
                let usedRAM = ByteCountFormatter.string(fromByteCount: Int64(health.memoryUsedBytes), countStyle: .memory)
                let totalRAM = ByteCountFormatter.string(fromByteCount: Int64(health.memoryTotalBytes), countStyle: .memory)
                Text("Disk Free: \(freeDisk) • RAM: \(usedRAM)/\(totalRAM)")
                let hrs = Int(health.uptimeSeconds) / 3600
                let mins = (Int(health.uptimeSeconds) % 3600) / 60
                Text(String(format: "CPU Load: %.2f • Uptime: %dh %dm", health.cpuLoad1Min, hrs, mins))
                Menu("Memory Breakdown") {
                    Text("Active: \(ByteCountFormatter.string(fromByteCount: Int64(health.memoryActiveBytes), countStyle: .memory))")
                    Text("Wired: \(ByteCountFormatter.string(fromByteCount: Int64(health.memoryWiredBytes), countStyle: .memory))")
                    Text("Compressed: \(ByteCountFormatter.string(fromByteCount: Int64(health.memoryCompressedBytes), countStyle: .memory))")
                    Text("Free: \(ByteCountFormatter.string(fromByteCount: Int64(health.memoryFreeBytes), countStyle: .memory))")
                }
            }

            if let batt = appViewModel.batteryHealth {
                Text("Battery: \(batt.currentChargePercent)% • Health: \(batt.maxCapacityPercent)% (\(batt.cycleCount) cycles)")
            }

            Button("Refresh Health Stats") {
                appViewModel.refreshHealthSnapshot()
            }

            if let running = appViewModel.healthSnapshot?.runningApps, !running.isEmpty {
                Menu("Quit Running App (\(running.count))") {
                    ForEach(running.prefix(12)) { proc in
                        Button("Quit \(proc.name)") {
                            appViewModel.quitRunningAppProcess(pid: proc.id, name: proc.name)
                        }
                    }
                }
            }

            Divider()

            Button("Arrange Finder Icons") {
                appViewModel.arrangeFinderIconsManually()
            }

            Button("Run Smart Scan") {
                appViewModel.selectedSidebarItem = .dashboard
                appViewModel.runSmartScan()
                NSApplication.shared.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }

            Button("Empty Trash...") {
                appViewModel.requestEmptyTrash()
                NSApplication.shared.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }

            Button("Open App Uninstaller") {
                appViewModel.selectedSidebarItem = .appUninstaller
                NSApplication.shared.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }

            Button("Open Junk & Space") {
                appViewModel.selectedSidebarItem = .junkCleaner
                NSApplication.shared.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }

            Button("Open Background Agents") {
                appViewModel.selectedSidebarItem = .backgroundAgents
                NSApplication.shared.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }

            Divider()

            Button("Open MacHide") {
                NSApplication.shared.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }

            Button("About MacHide") {
                NSApplication.shared.activate(ignoringOtherApps: true)
                openWindow(id: "about")
            }

            Button("Quit MacHide") {
                NSApplication.shared.terminate(nil)
            }
        }

        Window("About MacHide", id: "about") {
            AboutView()
        }
        .windowResizability(.contentSize)
    }
}
