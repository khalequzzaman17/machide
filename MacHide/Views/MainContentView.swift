import SwiftUI
import AppKit
import MacHideCore

struct SidebarView: View {
    @Binding var selection: SidebarItem
    let hiddenCount: Int
    let historyCount: Int

    var body: some View {
        List(selection: $selection) {
            Section("Overview") {
                sidebarRow(.dashboard)
            }

            Section("Cleanup & Apps") {
                sidebarRow(.appUninstaller)
                sidebarRow(.junkCleaner)
            }

            Section("System & Maintenance") {
                sidebarRow(.backgroundAgents)
                sidebarRow(.systemTweaks)
                sidebarRow(.maintenance)
            }

            Section("Visibility & Files") {
                sidebarRow(.fileExplorer)
                sidebarRow(.hiddenItems)
                sidebarRow(.bulkOperations)
            }

            Section("App") {
                sidebarRow(.activityHistory)
                sidebarRow(.settings)
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("MacPulse")
    }

    @ViewBuilder
    private func sidebarRow(_ item: SidebarItem) -> some View {
        HStack {
            Label(item.rawValue, systemImage: item.systemImage)
                .font(.body.weight(.medium))
            Spacer()
            if item == .hiddenItems && hiddenCount > 0 {
                Text("\(hiddenCount)")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.orange.opacity(0.2), in: Capsule())
                    .foregroundStyle(.orange)
            } else if item == .activityHistory && historyCount > 0 {
                Text("\(historyCount)")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.2), in: Capsule())
                    .foregroundStyle(.secondary)
            }
        }
        .tag(item)
    }
}

struct MainContentView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(
                selection: $viewModel.selectedSidebarItem,
                hiddenCount: viewModel.scanSummary.hiddenFilesCount + viewModel.scanSummary.hiddenFoldersCount,
                historyCount: viewModel.activityHistory.count
            )
            .frame(width: 220)
            .frame(maxHeight: .infinity)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))

            Divider()

            ZStack(alignment: .bottom) {
                Group {
                    switch viewModel.selectedSidebarItem {
                    case .dashboard:
                        DashboardView(viewModel: viewModel)
                    case .fileExplorer:
                        FileExplorerView(viewModel: viewModel)
                    case .hiddenItems:
                        HiddenItemsView(viewModel: viewModel)
                    case .bulkOperations:
                        BulkOperationsView(viewModel: viewModel)
                    case .appUninstaller:
                        AppUninstallerView(viewModel: viewModel)
                    case .junkCleaner:
                        JunkCleanerView(viewModel: viewModel)
                    case .backgroundAgents:
                        BackgroundAgentsView(viewModel: viewModel)
                    case .systemTweaks:
                        SystemTweaksView(viewModel: viewModel)
                    case .maintenance:
                        MaintenanceView(viewModel: viewModel)
                    case .activityHistory:
                        ActivityHistoryView(viewModel: viewModel)
                    case .settings:
                        SettingsView(viewModel: viewModel)
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)

                if let progressText = viewModel.operationProgressText {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text(progressText)
                            .font(.subheadline)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
                    )
                    .padding(16)
                } else if let banner = viewModel.statusBannerMessage {
                    HStack(spacing: 10) {
                        Image(systemName: viewModel.statusBannerIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(viewModel.statusBannerIsError ? .red : .green)
                        Text(banner)
                            .font(.subheadline)
                            .lineLimit(2)
                        Spacer()
                        Button {
                            viewModel.dismissBanner()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.bold))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(viewModel.statusBannerIsError ? Color.red.opacity(0.4) : Color.green.opacity(0.35), lineWidth: 1)
                    )
                    .padding(16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeInOut(duration: 0.2), value: viewModel.statusBannerMessage)
        }
        .alert(item: $viewModel.pendingConfirmation) { confirmation in
            Alert(
                title: Text(confirmation.title),
                message: Text(confirmation.message),
                primaryButton: confirmation.isDestructiveStyle
                    ? .destructive(Text(confirmation.confirmButtonTitle)) { confirmation.onConfirm() }
                    : .default(Text(confirmation.confirmButtonTitle)) { confirmation.onConfirm() },
                secondaryButton: .cancel()
            )
        }
        .sheet(isPresented: $viewModel.showCommandPalette) {
            CommandPaletteSheet(viewModel: viewModel)
        }
    }
}

private final class CommandPaletteState: ObservableObject {
    @Published var query: String = ""
}

private struct CommandPaletteAction: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let systemImage: String
    let run: @MainActor () -> Void
}

private struct CommandPaletteSheet: View {
    @ObservedObject var viewModel: AppViewModel
    @StateObject private var state = CommandPaletteState()
    @Environment(\.dismiss) private var dismiss

    private var actions: [CommandPaletteAction] {
        var list: [CommandPaletteAction] = SidebarItem.allCases.map { item in
            CommandPaletteAction(
                title: "Go to \(item.rawValue)",
                subtitle: "Navigate to \(item.rawValue)",
                systemImage: item.systemImage,
                run: { viewModel.selectedSidebarItem = item }
            )
        }
        list.append(contentsOf: [
            CommandPaletteAction(
                title: "Run Smart Scan",
                subtitle: "Scan Junk, Orphaned Leftovers, and Downloads Installers",
                systemImage: "sparkles",
                run: {
                    viewModel.selectedSidebarItem = .dashboard
                    viewModel.runSmartScan()
                }
            ),
            CommandPaletteAction(
                title: "Arrange Finder Icons by Name",
                subtitle: "Organize open Finder Icon View windows serially",
                systemImage: "square.grid.3x3",
                run: { viewModel.arrangeFinderIconsManually() }
            ),
            CommandPaletteAction(
                title: "Toggle Global Finder Visibility",
                subtitle: "Switch AppleShowAllFiles ON/OFF",
                systemImage: "eye.fill",
                run: { viewModel.setGlobalFinderVisibility(!viewModel.finderShowAllFiles) }
            ),
            CommandPaletteAction(
                title: "Refresh Finder",
                subtitle: "Restart Finder to apply visibility changes",
                systemImage: "arrow.triangle.2.circlepath",
                run: { viewModel.refreshFinderManually() }
            ),
            CommandPaletteAction(
                title: "Scan Installed Apps",
                subtitle: "Discover apps for uninstallation",
                systemImage: "trash.slash.fill",
                run: {
                    viewModel.selectedSidebarItem = .appUninstaller
                    viewModel.scanInstalledApps()
                }
            )
        ])
        let q = state.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return list }
        return list.filter { $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Type a command or section...", text: $state.query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                Button("Esc") { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            .padding(14)

            Divider()

            List(actions) { action in
                Button {
                    action.run()
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: action.systemImage)
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(action.title)
                                .font(.body.weight(.medium))
                            Text(action.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 4)
            }
            .listStyle(.inset)
        }
        .frame(width: 520, height: 380)
    }
}

enum FolderPicker {
    @MainActor
    static func chooseFolder(initialURL: URL? = nil, title: String = "Select Directory") -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        if let initialURL {
            panel.directoryURL = initialURL
        }
        return panel.runModal() == .OK ? panel.url : nil
    }
}
