import SwiftUI
import MacHideCore

private final class DashboardOptionsState: ObservableObject {
    @Published var includeSubfolders: Bool = false
    @Published var watchFutureItems: Bool = false
}

struct DashboardView: View {
    @ObservedObject var viewModel: AppViewModel
    @StateObject private var options = DashboardOptionsState()

    private let healthColumns = [
        GridItem(.adaptive(minimum: 200, maximum: 280), spacing: 14)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                headerSection

                systemHealthGrid

                smartScanCard

                quickToolsStrip

                globalFinderCard

                directoryQuickActionsCard

                SafetyBannerView(
                    title: "Safe Trash & Visibility",
                    message: "MacPulse moves uninstalled apps, leftovers, and junk to Trash for recovery (unless you choose Secure Shred). Hiding files via BSD flags or dot-prefixing is not encryption.",
                    systemImage: "shield.checkered",
                    tint: .blue
                )
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("MacPulse Overview")
                    .font(.largeTitle.weight(.bold))
                Text("macOS System Health, App Uninstaller, Junk Cleaner & Visibility Suite")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                viewModel.showCommandPalette = true
            } label: {
                Label("Commands (⌘K)", systemImage: "command")
            }
            .buttonStyle(.bordered)

            Button {
                viewModel.refreshHealthSnapshot()
                viewModel.refreshFinderStatus()
                viewModel.scanCurrentDirectory()
            } label: {
                Label("Refresh All", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isScanning)
        }
    }

    private var systemHealthGrid: some View {
        let freeDisk = viewModel.healthSnapshot.map { ByteCountFormatter.string(fromByteCount: $0.diskFreeBytes, countStyle: .file) } ?? "—"
        let totalDisk = viewModel.healthSnapshot.map { ByteCountFormatter.string(fromByteCount: $0.diskTotalBytes, countStyle: .file) } ?? "—"
        let usedRAM = viewModel.healthSnapshot.map { ByteCountFormatter.string(fromByteCount: Int64($0.memoryUsedBytes), countStyle: .memory) } ?? "—"
        let totalRAM = viewModel.healthSnapshot.map { ByteCountFormatter.string(fromByteCount: Int64($0.memoryTotalBytes), countStyle: .memory) } ?? "—"
        let cpuLoad = viewModel.healthSnapshot.map { String(format: "CPU Load: %.2f", $0.cpuLoad1Min) } ?? "Checking CPU..."

        let batteryValue = viewModel.batteryHealth.map { "\($0.maxCapacityPercent)% Health" } ?? "Desktop / AC"
        let batterySub = viewModel.batteryHealth.map { "\($0.currentChargePercent)% • \($0.cycleCount) cycles" } ?? "Always connected"

        return LazyVGrid(columns: healthColumns, spacing: 14) {
            StatCardView(
                title: "Disk Available",
                value: freeDisk,
                subtitle: "of \(totalDisk) total",
                systemImage: "internaldrive.fill",
                accentColor: .blue
            )
            StatCardView(
                title: "Memory Used",
                value: usedRAM,
                subtitle: "of \(totalRAM) • \(cpuLoad)",
                systemImage: "memorychip.fill",
                accentColor: .purple
            )
            StatCardView(
                title: "Battery & Power",
                value: batteryValue,
                subtitle: batterySub,
                systemImage: "battery.100.bolt",
                accentColor: .green
            )
            StatCardView(
                title: "Space Freed",
                value: ByteCountFormatter.string(fromByteCount: viewModel.settings.totalBytesFreed, countStyle: .file),
                subtitle: "Lifetime cleaned by MacPulse",
                systemImage: "sparkles",
                accentColor: .mint
            )
        }
    }

    private var smartScanCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Smart Scan")
                        .font(.headline)
                    Text("Scan System & Dev Junk, Orphaned Leftovers, and Downloads Installers in one click.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if viewModel.isRunningSmartScan {
                    ProgressView()
                        .controlSize(.small)
                    Button("Cancel") {
                        viewModel.cancelSmartScan()
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        viewModel.runSmartScan()
                    } label: {
                        Label("Run Smart Scan", systemImage: "sparkles")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isPerformingOperation)
                }

                if let report = viewModel.smartScanReport, report.totalReclaimableBytes > 0 {
                    Button {
                        viewModel.requestCleanSmartScan()
                    } label: {
                        Label(
                            "Clean \(ByteCountFormatter.string(fromByteCount: report.totalReclaimableBytes, countStyle: .file))",
                            systemImage: "trash.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .disabled(viewModel.isPerformingOperation)
                }
            }

            if let report = viewModel.smartScanReport {
                HStack(spacing: 16) {
                    Label(
                        "Junk: \(ByteCountFormatter.string(fromByteCount: report.junkBytes, countStyle: .file))",
                        systemImage: "internaldrive.fill"
                    )
                    Label(
                        "Orphans: \(ByteCountFormatter.string(fromByteCount: report.orphanedBytes, countStyle: .file))",
                        systemImage: "trash.slash.fill"
                    )
                    Label(
                        "Installers: \(ByteCountFormatter.string(fromByteCount: report.installersBytes, countStyle: .file))",
                        systemImage: "externaldrive.fill"
                    )
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private var quickToolsStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quick Modules")
                .font(.headline)

            LazyVGrid(columns: healthColumns, spacing: 12) {
                quickModuleButton(
                    title: "App Uninstaller",
                    subtitle: "Apps, Leftovers & Plugins",
                    systemImage: "trash.slash.fill",
                    tint: .red
                ) {
                    viewModel.selectedSidebarItem = .appUninstaller
                }

                quickModuleButton(
                    title: "Junk & Space Lens",
                    subtitle: "Caches, Duplicates & SSD Map",
                    systemImage: "sparkles",
                    tint: .orange
                ) {
                    viewModel.selectedSidebarItem = .junkCleaner
                }

                quickModuleButton(
                    title: "Background Agents",
                    subtitle: "LaunchAgents & Daemons",
                    systemImage: "cpu.fill",
                    tint: .cyan
                ) {
                    viewModel.selectedSidebarItem = .backgroundAgents
                }

                quickModuleButton(
                    title: "Maintenance & Brew",
                    subtitle: "DNS, Extensions & Homebrew",
                    systemImage: "wrench.and.screwdriver.fill",
                    tint: .indigo
                ) {
                    viewModel.selectedSidebarItem = .maintenance
                }
            }
        }
    }

    private func quickModuleButton(
        title: String,
        subtitle: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.title2)
                    .foregroundStyle(tint)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var globalFinderCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Global Finder Visibility")
                        .font(.headline)
                    Text("Controls macOS Finder & Open/Save visibility (`AppleShowAllFiles`) and keeps Icon Views arranged serially.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    viewModel.arrangeFinderIconsManually()
                } label: {
                    Label("Arrange Icons", systemImage: "square.grid.3x3")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    viewModel.refreshFinderManually()
                } label: {
                    Label("Refresh Finder", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack(spacing: 12) {
                Button {
                    viewModel.setGlobalFinderVisibility(true)
                } label: {
                    Label(
                        viewModel.finderShowAllFiles ? "Show All Hidden Items (Active)" : "Show All Hidden Items",
                        systemImage: viewModel.finderShowAllFiles ? "checkmark.circle.fill" : "eye.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(viewModel.finderShowAllFiles ? .green : .gray.opacity(0.35))
                .controlSize(.large)
                .disabled(viewModel.isPerformingOperation)

                Button {
                    viewModel.setGlobalFinderVisibility(false)
                } label: {
                    Label(
                        !viewModel.finderShowAllFiles ? "Hide All Hidden Items (Active)" : "Hide All Hidden Items",
                        systemImage: !viewModel.finderShowAllFiles ? "checkmark.circle.fill" : "eye.slash.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(!viewModel.finderShowAllFiles ? .orange : .gray.opacity(0.35))
                .controlSize(.large)
                .disabled(viewModel.isPerformingOperation)
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private var directoryQuickActionsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Folder Visibility Actions")
                        .font(.headline)
                    Text("Scanning: \(viewModel.currentDirectoryURL.path) • \(viewModel.scanSummary.totalItems) item(s)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Spacer()
                Button {
                    if let url = FolderPicker.chooseFolder(initialURL: viewModel.currentDirectoryURL, title: "Choose Scan Directory") {
                        viewModel.navigateTo(url)
                    }
                } label: {
                    Label("Choose Folder", systemImage: "folder.badge.gearshape")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack(spacing: 18) {
                Toggle("Include subfolders (apply entirely)", isOn: $options.includeSubfolders)
                    .toggleStyle(.checkbox)
                Toggle("Auto-apply to future files in this folder", isOn: $options.watchFutureItems)
                    .toggleStyle(.checkbox)
            }
            .font(.subheadline)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                let hiddenFiles = viewModel.scanSummary.bsdHiddenFilesCount
                let visibleFiles = viewModel.scanSummary.visibleFilesCount
                let hiddenFolders = viewModel.scanSummary.bsdHiddenFoldersCount
                let visibleFolders = viewModel.scanSummary.visibleFoldersCount

                Button {
                    viewModel.setVisibilityForScannedItems(
                        hide: false,
                        filesOnly: true,
                        recursive: options.includeSubfolders,
                        watchFutureItems: options.watchFutureItems
                    )
                } label: {
                    Label(
                        hiddenFiles > 0 ? "Show Hidden Files Only (\(hiddenFiles))" : "Show Hidden Files Only",
                        systemImage: hiddenFiles == 0 ? "checkmark.circle" : "doc.badge.plus"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(hiddenFiles > 0 ? .green : .gray.opacity(0.3))
                .controlSize(.large)

                Button {
                    viewModel.setVisibilityForScannedItems(
                        hide: true,
                        filesOnly: true,
                        recursive: options.includeSubfolders,
                        watchFutureItems: options.watchFutureItems
                    )
                } label: {
                    Label(
                        visibleFiles > 0 ? "Hide Visible Files Only (\(visibleFiles))" : "Hide Visible Files Only",
                        systemImage: "eye.slash"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(visibleFiles > 0 ? .orange : .gray.opacity(0.3))
                .controlSize(.large)

                Button {
                    viewModel.setVisibilityForScannedItems(
                        hide: false,
                        foldersOnly: true,
                        recursive: options.includeSubfolders,
                        watchFutureItems: options.watchFutureItems
                    )
                } label: {
                    Label(
                        hiddenFolders > 0 ? "Show Hidden Folders Only (\(hiddenFolders))" : "Show Hidden Folders Only",
                        systemImage: hiddenFolders == 0 ? "checkmark.circle" : "folder.badge.plus"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(hiddenFolders > 0 ? .green : .gray.opacity(0.3))
                .controlSize(.large)

                Button {
                    viewModel.setVisibilityForScannedItems(
                        hide: true,
                        foldersOnly: true,
                        recursive: options.includeSubfolders,
                        watchFutureItems: options.watchFutureItems
                    )
                } label: {
                    Label(
                        visibleFolders > 0 ? "Hide Visible Folders Only (\(visibleFolders))" : "Hide Visible Folders Only",
                        systemImage: "folder.fill.badge.minus"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(visibleFolders > 0 ? .orange : .gray.opacity(0.3))
                .controlSize(.large)
            }

            if !viewModel.folderRules.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Active Background Folder Rules (\(viewModel.folderRules.count))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(viewModel.folderRules) { rule in
                        HStack {
                            Image(systemName: "bolt.circle.fill")
                                .foregroundStyle(.cyan)
                            Text(rule.summary)
                                .font(.caption.weight(.medium))
                            Text("• \(rule.directoryPath)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button {
                                viewModel.removeFolderRule(rule)
                            } label: {
                                Image(systemName: "xmark.circle")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}
