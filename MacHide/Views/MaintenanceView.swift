import SwiftUI
import AppKit
import MacHideCore

private final class MaintenanceUIState: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case maintenance = "macOS Maintenance"
        case extensions = "Browser & IDE Extensions"
        case homebrew = "Homebrew Packages"
        var id: String { rawValue }
    }

    @Published var tab: Tab = .maintenance
    @Published var hostFilter: String = "All"
    @Published var brewSearch: String = ""
}

struct MaintenanceView: View {
    @ObservedObject var viewModel: AppViewModel
    @StateObject private var uiState = MaintenanceUIState()

    private var filteredExtensions: [BrowserExtensionItem] {
        if uiState.hostFilter == "All" {
            return viewModel.browserExtensions
        }
        return viewModel.browserExtensions.filter { $0.host.rawValue == uiState.hostFilter }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Tab", selection: $uiState.tab) {
                    ForEach(MaintenanceUIState.Tab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))

            Divider()

            if uiState.tab == .maintenance {
                maintenancePane
            } else if uiState.tab == .extensions {
                extensionsPane
            } else {
                homebrewPane
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var maintenancePane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("macOS Maintenance Toolkit")
                            .font(.title2.weight(.bold))
                        Text("One-click system maintenance tasks to fix DNS, 'Open With' duplicates, icon caches, and Spotlight.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        viewModel.exportDiagnosticReportToDesktop()
                    } label: {
                        Label("Export Diagnostic Report", systemImage: "doc.text")
                    }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.isPerformingOperation)
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    ForEach(MaintenanceTaskKind.allCases) { task in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Image(systemName: task.systemImage)
                                    .font(.title2)
                                    .foregroundStyle(.blue)
                                Text(task.rawValue)
                                    .font(.headline)
                                Spacer()
                            }
                            Text(task.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            Button("Run Task") {
                                viewModel.requestRunMaintenanceTask(task)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(viewModel.isPerformingOperation)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
                        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            .padding(24)
        }
    }

    private var extensionsPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Browser & IDE Extensions")
                        .font(.title2.weight(.bold))
                    Text("\(filteredExtensions.count) extension(s) discovered across Chrome, Arc, Brave, Edge, VS Code, and Cursor.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                Picker("Host", selection: $uiState.hostFilter) {
                    Text("All").tag("All")
                    ForEach(ExtensionHost.allCases) { host in
                        Text(host.rawValue).tag(host.rawValue)
                    }
                }
                .frame(width: 160)

                Button {
                    viewModel.scanExtensions()
                } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isScanningExtensions)
            }

            if viewModel.isScanningExtensions && viewModel.browserExtensions.isEmpty {
                ProgressView("Scanning browser and editor extensions...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredExtensions.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "puzzlepiece")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("No extensions found")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredExtensions) { item in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(item.name)
                                    .font(.body.weight(.medium))
                                Text(item.host.rawValue)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.blue.opacity(0.16), in: Capsule())
                                    .foregroundStyle(.blue)
                                Text("v\(item.version)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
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
                            viewModel.requestRemoveExtension(item)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(.red)
                        .disabled(viewModel.isPerformingOperation)

                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([item.url])
                        } label: {
                            Image(systemName: "magnifyingglass")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(24)
        .onAppear {
            if viewModel.browserExtensions.isEmpty {
                viewModel.scanExtensions()
            }
        }
    }

    private var filteredBrewPackages: [HomebrewPackageItem] {
        let q = uiState.brewSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return viewModel.homebrewPackages }
        return viewModel.homebrewPackages.filter { $0.name.lowercased().contains(q) }
    }

    private var homebrewPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Homebrew Formulae & Casks")
                        .font(.title2.weight(.bold))
                    Text("\(filteredBrewPackages.count) installed package(s)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                TextField("Search brew packages...", text: $uiState.brewSearch)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)

                let outdatedCount = viewModel.homebrewPackages.filter(\.isOutdated).count
                if outdatedCount > 0 {
                    Button {
                        viewModel.upgradeAllHomebrewPackages()
                    } label: {
                        Label("Upgrade All (\(outdatedCount))", systemImage: "arrow.up.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .disabled(viewModel.isPerformingOperation)
                }

                Button {
                    viewModel.runBrewCleanup()
                } label: {
                    Label("Brew Cleanup", systemImage: "sparkles")
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isPerformingOperation)

                Button {
                    viewModel.scanHomebrew()
                } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isScanningBrew)
            }

            if viewModel.isScanningBrew && viewModel.homebrewPackages.isEmpty {
                ProgressView("Querying Homebrew packages...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredBrewPackages.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "mug")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("No Homebrew packages found")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredBrewPackages) { pkg in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(pkg.name)
                                    .font(.body.weight(.medium))
                                Text(pkg.isCask ? "Cask" : "Formula")
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background((pkg.isCask ? Color.purple : Color.blue).opacity(0.16), in: Capsule())
                                    .foregroundStyle(pkg.isCask ? .purple : .blue)
                                if pkg.isOutdated {
                                    Text("Update: \(pkg.latestVersion ?? "available")")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.2), in: Capsule())
                                        .foregroundStyle(.orange)
                                }
                            }
                            Text("Installed: \(pkg.installedVersion)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if pkg.isOutdated {
                            Button("Upgrade") {
                                viewModel.upgradeBrewPackage(pkg)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .tint(.orange)
                            .disabled(viewModel.isPerformingOperation)
                        }

                        Button {
                            viewModel.requestUninstallBrewPackage(pkg)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(.red)
                        .disabled(viewModel.isPerformingOperation)
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(24)
        .onAppear {
            if viewModel.homebrewPackages.isEmpty {
                viewModel.scanHomebrew()
            }
        }
    }
}
