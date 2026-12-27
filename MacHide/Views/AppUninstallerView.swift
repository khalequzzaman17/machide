import SwiftUI
import AppKit
import MacHideCore

private final class AppUninstallerUIState: ObservableObject {
    @Published var searchText: String = ""
    @Published var selectedAppID: String?
}

struct AppUninstallerView: View {
    @ObservedObject var viewModel: AppViewModel
    @StateObject private var uiState = AppUninstallerUIState()

    private var filteredApps: [InstalledAppInfo] {
        let query = uiState.searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return viewModel.installedApps }
        return viewModel.installedApps.filter { app in
            app.name.lowercased().contains(query)
                || (app.bundleIdentifier?.lowercased().contains(query) ?? false)
        }
    }

    private var selectedApp: InstalledAppInfo? {
        guard let selectedAppID = uiState.selectedAppID else { return filteredApps.first }
        return viewModel.installedApps.first(where: { $0.id == selectedAppID }) ?? filteredApps.first
    }

    var body: some View {
        HSplitView {
            appListPane
                .frame(minWidth: 270, idealWidth: 310, maxWidth: 380)

            appDetailPane
                .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            if viewModel.installedApps.isEmpty {
                viewModel.scanInstalledApps()
            }
        }
    }

    private var appListPane: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Installed Apps")
                        .font(.headline)
                    Text("\(filteredApps.count) app(s)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    viewModel.scanInstalledApps()
                } label: {
                    if viewModel.isScanningApps {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isScanningApps)
                .help("Rescan installed applications")
            }
            .padding(14)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search apps or bundle ID...", text: $uiState.searchText)
                    .textFieldStyle(.plain)
                if !uiState.searchText.isEmpty {
                    Button {
                        uiState.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            Divider()

            if viewModel.isScanningApps && viewModel.installedApps.isEmpty {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Scanning /Applications...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredApps.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "app.dashed")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("No matching applications")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredApps, selection: $uiState.selectedAppID) { app in
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.bundleURL.path))
                            .resizable()
                            .frame(width: 28, height: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(app.name)
                                    .font(.body.weight(.medium))
                                    .lineLimit(1)
                                if app.isRunning {
                                    Text("Running")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.green.opacity(0.2), in: Capsule())
                                        .foregroundStyle(.green)
                                }
                            }
                            Text(ByteCountFormatter.string(fromByteCount: app.totalSize, countStyle: .file))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 3)
                    .tag(app.id)
                }
                .listStyle(.inset)
                .onChange(of: uiState.selectedAppID) { newID in
                    if let newID,
                       let app = viewModel.installedApps.first(where: { $0.id == newID }),
                       !app.hasScannedLeftovers {
                        viewModel.scanLeftovers(for: newID)
                    }
                }
            }
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.35))
    }

    @ViewBuilder
    private var appDetailPane: some View {
        if let app = selectedApp {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 14) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.bundleURL.path))
                        .resizable()
                        .frame(width: 52, height: 52)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(app.name)
                                .font(.title2.weight(.bold))
                            Text("v\(app.version)")
                                .font(.caption)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.18), in: Capsule())
                            if app.isSystemApp {
                                Text("System Protected")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.red.opacity(0.18), in: Capsule())
                                    .foregroundStyle(.red)
                            }
                        }

                        Text(app.bundleIdentifier ?? "No Bundle Identifier")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)

                        Text(app.bundleURL.path)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 4) {
                        Text(ByteCountFormatter.string(fromByteCount: app.selectedRemovalSize, countStyle: .file))
                            .font(.title3.weight(.bold))
                        Text("selected to remove")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        viewModel.scanLeftovers(for: app.id)
                    } label: {
                        Label("Rescan Leftovers", systemImage: "magnifyingglass")
                    }
                    .buttonStyle(.bordered)

                    Button("Select All") {
                        viewModel.setAllAssociatedItemsSelected(appID: app.id, selected: true)
                    }
                    .buttonStyle(.bordered)

                    Button("Deselect All") {
                        viewModel.setAllAssociatedItemsSelected(appID: app.id, selected: false)
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Button {
                        viewModel.requestResetApp(app)
                    } label: {
                        Label("Reset App", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                    .disabled(app.isSystemApp || viewModel.isPerformingOperation || !app.hasScannedLeftovers)

                    Button {
                        viewModel.requestUninstallApp(app)
                    } label: {
                        Label(app.isRunning ? "Quit & Uninstall" : "Uninstall", systemImage: "trash.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(app.isSystemApp || app.selectedRemovalSize == 0 || viewModel.isPerformingOperation)
                }

                Divider()

                if !app.hasScannedLeftovers {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Scanning Library, Containers, Preferences, Caches, LaunchAgents, and Receipts...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(AppLeftoverCategory.allCases) { category in
                            let categoryItems = app.associatedItems.filter { $0.category == category }
                            if !categoryItems.isEmpty {
                                Section {
                                    ForEach(categoryItems) { item in
                                        HStack(spacing: 10) {
                                            Toggle("", isOn: Binding(
                                                get: { item.isSelected },
                                                set: { _ in viewModel.toggleAssociatedItem(appID: app.id, itemID: item.id) }
                                            ))
                                            .labelsHidden()
                                            .toggleStyle(.checkbox)
                                            .disabled(app.isSystemApp)

                                            VStack(alignment: .leading, spacing: 2) {
                                                HStack(spacing: 6) {
                                                    Text(item.name)
                                                        .font(.body.weight(.medium))
                                                    if item.requiresElevatedPermissions {
                                                        Text("System/Admin")
                                                            .font(.caption2)
                                                            .padding(.horizontal, 5)
                                                            .padding(.vertical, 1)
                                                            .background(Color.orange.opacity(0.2), in: Capsule())
                                                            .foregroundStyle(.orange)
                                                    }
                                                }
                                                Text(item.url.path)
                                                    .font(.caption2.monospaced())
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)
                                            }

                                            Spacer()

                                            Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(.secondary)

                                            Button {
                                                NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                            } label: {
                                                Image(systemName: "magnifyingglass")
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.mini)
                                            .help("Reveal in Finder")
                                        }
                                        .padding(.vertical, 2)
                                    }
                                } header: {
                                    Label(category.rawValue, systemImage: category.systemImage)
                                        .font(.caption.weight(.semibold))
                                }
                            }
                        }
                    }
                    .listStyle(.inset(alternatesRowBackgrounds: true))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .padding(24)
            .onAppear {
                if !app.hasScannedLeftovers {
                    viewModel.scanLeftovers(for: app.id)
                }
            }
        } else {
            VStack(spacing: 10) {
                Image(systemName: "trash.slash.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text("Select an application to inspect its files and leftovers")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
