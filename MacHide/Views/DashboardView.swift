import SwiftUI
import MacHideCore

private final class DashboardOptionsState: ObservableObject {
    @Published var includeSubfolders: Bool = false
    @Published var watchFutureItems: Bool = false
}

struct DashboardView: View {
    @ObservedObject var viewModel: AppViewModel
    @StateObject private var options = DashboardOptionsState()

    private let columns = [
        GridItem(.adaptive(minimum: 185, maximum: 260), spacing: 14)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                headerSection

                LazyVGrid(columns: columns, spacing: 14) {
                    StatCardView(
                        title: "Total Scanned",
                        value: "\(viewModel.scanSummary.totalItems)",
                        subtitle: viewModel.currentDirectoryURL.lastPathComponent,
                        systemImage: "doc.text.magnifyingglass",
                        accentColor: .blue
                    )
                    StatCardView(
                        title: "Hidden Files",
                        value: "\(viewModel.scanSummary.hiddenFilesCount)",
                        subtitle: "BSD flag or dot-prefixed",
                        systemImage: "eye.slash.fill",
                        accentColor: .orange
                    )
                    StatCardView(
                        title: "Hidden Folders",
                        value: "\(viewModel.scanSummary.hiddenFoldersCount)",
                        subtitle: "Directories hidden from view",
                        systemImage: "folder.fill.badge.minus",
                        accentColor: .purple
                    )
                    StatCardView(
                        title: "Visible Files",
                        value: "\(viewModel.scanSummary.visibleFilesCount)",
                        subtitle: "Standard visible files",
                        systemImage: "doc.fill",
                        accentColor: .green
                    )
                    StatCardView(
                        title: "Visible Folders",
                        value: "\(viewModel.scanSummary.visibleFoldersCount)",
                        subtitle: "Standard visible folders",
                        systemImage: "folder.fill",
                        accentColor: .teal
                    )
                    StatCardView(
                        title: "Finder Status",
                        value: viewModel.finderShowAllFiles ? "Showing All" : "Standard",
                        subtitle: "AppleShowAllFiles = \(viewModel.finderShowAllFiles ? "YES" : "NO")",
                        systemImage: viewModel.finderShowAllFiles ? "eye.fill" : "eye.slash.fill",
                        accentColor: viewModel.finderShowAllFiles ? .cyan : .indigo
                    )
                }

                globalFinderCard
                smartScanCard
                directoryQuickActionsCard

                SafetyBannerView(
                    title: "Visibility Is Not Encryption",
                    message: "Hiding a file or folder via BSD flags (chflags hidden) or dot-prefixing only conceals it from standard Finder and directory views. It does not encrypt, password-protect, or restrict read access.",
                    systemImage: "lock.open.trianglebadge.exclamationmark",
                    tint: .yellow
                )
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Visibility Dashboard")
                    .font(.largeTitle.weight(.bold))
                Text("Scanning: \(viewModel.currentDirectoryURL.path)")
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

            Button {
                viewModel.refreshFinderStatus()
                viewModel.scanCurrentDirectory()
            } label: {
                Label("Rescan", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isScanning)
        }
    }

    private var globalFinderCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Global Finder Visibility")
                        .font(.headline)
                    Text("Controls macOS Finder & Open/Save dialog visibility (`AppleShowAllFiles`) for all existing and future items, even after MacHide is closed.")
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
                .help("Organize open Finder Icon View windows serially by name")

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
                Button {
                    viewModel.runSmartScan()
                } label: {
                    if viewModel.isRunningSmartScan {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Run Smart Scan", systemImage: "sparkles")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isRunningSmartScan || viewModel.isPerformingOperation)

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

    private var directoryQuickActionsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Directory Visibility Actions")
                    .font(.headline)
                Text("Apply BSD hidden flags (`chflags hidden` / `chflags nohidden`) to items in the currently scanned folder without renaming them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                Button {
                    viewModel.runSmartScan()
                } label: {
                    if viewModel.isRunningSmartScan {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Run Smart Scan", systemImage: "sparkles")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isRunningSmartScan || viewModel.isPerformingOperation)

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
}
