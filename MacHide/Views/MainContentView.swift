import SwiftUI
import AppKit
import MacHideCore

struct SidebarView: View {
    @Binding var selection: SidebarItem
    let hiddenCount: Int
    let historyCount: Int

    var body: some View {
        List(SidebarItem.allCases, selection: $selection) { item in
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
        .listStyle(.sidebar)
        .navigationTitle("MacHide")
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
