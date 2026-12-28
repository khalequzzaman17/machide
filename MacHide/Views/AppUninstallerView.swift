import SwiftUI
import AppKit
import UniformTypeIdentifiers
import MacHideCore

private final class AppUninstallerUIState: ObservableObject {
    enum Mode: String, CaseIterable, Identifiable {
        case installedApps = "Installed Apps"
        case orphanedLeftovers = "Orphaned Leftovers"
        case systemPlugins = "System Plugins"
        var id: String { rawValue }
    }

    @Published var mode: Mode = .installedApps
    @Published var searchText: String = ""
    @Published var selectedAppID: String?
    @Published var sortOrder: AppSortOrder = .name
    @Published var filterMode: AppFilterMode = .all
    @Published var isDropTargeted: Bool = false
}

struct AppUninstallerView: View {
    @ObservedObject var viewModel: AppViewModel
    @StateObject private var uiState = AppUninstallerUIState()

    private var filteredApps: [InstalledAppInfo] {
        let query = uiState.searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = viewModel.installedApps.filter { app in
            let matchesSearch = query.isEmpty
                || app.name.lowercased().contains(query)
                || (app.bundleIdentifier?.lowercased().contains(query) ?? false)
            guard matchesSearch else { return false }

            switch uiState.filterMode {
            case .all:
                return true
            case .running:
                return app.isRunning
            case .large:
                return app.totalSize >= 500 * 1024 * 1024
            case .unused:
                return app.isUnused90Days
            case .intelOnly:
                return app.architecture == .intel
            }
        }

        switch uiState.sortOrder {
        case .name:
            return filtered.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .size:
            return filtered.sorted { $0.totalSize > $1.totalSize }
        case .lastUsed:
            return filtered.sorted { ($0.lastUsedDate ?? .distantPast) > ($1.lastUsedDate ?? .distantPast) }
        }
    }

    private var selectedApp: InstalledAppInfo? {
        guard let selectedAppID = uiState.selectedAppID else { return filteredApps.first }
        return viewModel.installedApps.first(where: { $0.id == selectedAppID }) ?? filteredApps.first
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Mode", selection: $uiState.mode) {
                    ForEach(AppUninstallerUIState.Mode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()

                Spacer()

                if uiState.mode == .installedApps {
                    Picker("Filter", selection: $uiState.filterMode) {
                        ForEach(AppFilterMode.allCases) { filter in
                            Text(filter.rawValue).tag(filter)
                        }
                    }
                    .frame(width: 150)

                    Picker("Sort", selection: $uiState.sortOrder) {
                        ForEach(AppSortOrder.allCases) { order in
                            Text(order.rawValue).tag(order)
                        }
                    }
                    .frame(width: 140)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))

            Divider()

            if uiState.mode == .installedApps {
                HSplitView {
                    appListPane
                        .frame(minWidth: 230, idealWidth: 255, maxWidth: 310)

                    appDetailPane
                        .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if uiState.mode == .orphanedLeftovers {
                orphanedLeftoversPane
            } else {
                systemPluginsPane
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.accentColor, lineWidth: uiState.isDropTargeted ? 2.5 : 0)
                .padding(6)
        )
        .onDrop(of: [.fileURL], isTargeted: $uiState.isDropTargeted) { providers in
            handleDroppedApp(providers: providers)
        }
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
                HStack(alignment: .top, spacing: 14) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.bundleURL.path))
                        .resizable()
                        .frame(width: 50, height: 50)

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(app.name)
                                .font(.title2.weight(.bold))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .layoutPriority(1)

                            Spacer(minLength: 8)

                            VStack(alignment: .trailing, spacing: 1) {
                                Text(ByteCountFormatter.string(fromByteCount: app.selectedRemovalSize, countStyle: .file))
                                    .font(.title3.weight(.bold))
                                    .fixedSize()
                                Text("selected to remove")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                            }
                        }

                        HStack(spacing: 6) {
                            Text("v\(app.version)")
                                .font(.caption)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.18), in: Capsule())
                                .fixedSize()
                            if app.architecture != .unknown {
                                Text(app.architecture.rawValue)
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(
                                        (app.architecture == .intel ? Color.orange : Color.blue).opacity(0.16),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(app.architecture == .intel ? .orange : .blue)
                                    .fixedSize()
                            }
                            if app.signingStatus != .unknown {
                                Text(app.signingStatus.rawValue)
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(
                                        (app.signingStatus == .unsigned || app.signingStatus == .adHoc ? Color.yellow : Color.green).opacity(0.16),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(app.signingStatus == .unsigned || app.signingStatus == .adHoc ? .yellow : .green)
                                    .fixedSize()
                            }
                            if app.hasQuarantineAttribute {
                                Text("Quarantined")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.purple.opacity(0.2), in: Capsule())
                                    .foregroundStyle(.purple)
                                    .fixedSize()
                            }
                            if let cask = app.homebrewCaskName {
                                Text("Brew: \(cask)")
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.teal.opacity(0.18), in: Capsule())
                                    .foregroundStyle(.teal)
                                    .fixedSize()
                            }
                            if app.isSystemApp {
                                Text("System Protected")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.red.opacity(0.18), in: Capsule())
                                    .foregroundStyle(.red)
                                    .fixedSize()
                            }
                        }

                        HStack(spacing: 8) {
                            Text(app.bundleIdentifier ?? "No Bundle Identifier")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if let lastUsed = app.lastUsedDate {
                                Text("• Last used \(lastUsed.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption)
                                    .foregroundStyle(app.isUnused90Days ? .orange : .secondary)
                                    .fixedSize()
                            }
                        }

                        Text(app.bundleURL.path)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            viewModel.scanLeftovers(for: app.id)
                        } label: {
                            Label("Rescan", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()

                        Button("Select All") {
                            viewModel.setAllAssociatedItemsSelected(appID: app.id, selected: true)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()

                        Button("Deselect All") {
                            viewModel.setAllAssociatedItemsSelected(appID: app.id, selected: false)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()

                        Spacer()
                    }

                    HStack(spacing: 8) {
                        if app.hasQuarantineAttribute {
                            Button {
                                viewModel.requestClearQuarantine(for: app)
                            } label: {
                                Label("Clear Quarantine", systemImage: "lock.open.fill")
                            }
                            .buttonStyle(.bordered)
                            .tint(.purple)
                            .controlSize(.small)
                            .fixedSize()
                            .disabled(viewModel.isPerformingOperation)
                        }

                        Button {
                            viewModel.backupAppSettings(for: app)
                        } label: {
                            Label("Backup Settings", systemImage: "archivebox")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()
                        .disabled(viewModel.isPerformingOperation || !app.hasScannedLeftovers)

                        Button {
                            viewModel.requestResetApp(app)
                        } label: {
                            Label("Reset App", systemImage: "arrow.counterclockwise")
                        }
                        .buttonStyle(.bordered)
                        .tint(.orange)
                        .controlSize(.small)
                        .fixedSize()
                        .disabled(app.isSystemApp || viewModel.isPerformingOperation || !app.hasScannedLeftovers)

                        Spacer()

                        Button {
                            viewModel.requestUninstallApp(app)
                        } label: {
                            Label(app.isRunning ? "Quit & Uninstall" : "Uninstall", systemImage: "trash.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.small)
                        .fixedSize()
                        .disabled(app.isSystemApp || app.selectedRemovalSize == 0 || viewModel.isPerformingOperation)
                    }
                }

                Divider()

                if !app.hasScannedLeftovers {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Scanning Library, Containers, Preferences, Caches, LaunchAgents, and BOM Receipts...")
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

    private var orphanedLeftoversPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Orphaned Leftovers")
                        .font(.title2.weight(.bold))
                    Text("Library artifacts from previously deleted apps that are no longer in /Applications.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                Button {
                    viewModel.scanOrphanedLeftovers()
                } label: {
                    Label("Scan Leftovers", systemImage: "magnifyingglass")
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isScanningOrphans)

                Button("Select All") {
                    viewModel.setAllOrphanedSelected(true)
                }
                .buttonStyle(.bordered)

                Button("Deselect All") {
                    viewModel.setAllOrphanedSelected(false)
                }
                .buttonStyle(.bordered)

                let selectedSize = viewModel.orphanedLeftovers.filter(\.isSelected).reduce(0) { $0 + $1.size }
                Button {
                    viewModel.requestCleanOrphanedLeftovers()
                } label: {
                    Label(
                        "Clean Selected (\(ByteCountFormatter.string(fromByteCount: selectedSize, countStyle: .file)))",
                        systemImage: "trash.fill"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(selectedSize == 0 || viewModel.isPerformingOperation)
            }

            if viewModel.isScanningOrphans {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Scanning ~/Library for orphaned app data...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.orphanedLeftovers.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 40))
                        .foregroundStyle(.green)
                    Text("No orphaned leftovers found")
                        .font(.headline)
                    Text("Click 'Scan Leftovers' to check ~/Library for data from uninstalled apps.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(viewModel.orphanedLeftovers) { item in
                    HStack(spacing: 10) {
                        Toggle("", isOn: Binding(
                            get: { item.isSelected },
                            set: { _ in viewModel.toggleOrphanedLeftover(id: item.id) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.checkbox)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(item.name)
                                    .font(.body.weight(.medium))
                                Text(item.category.rawValue)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.blue.opacity(0.15), in: Capsule())
                                    .foregroundStyle(.blue)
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
                    }
                    .padding(.vertical, 3)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(24)
        .onAppear {
            if viewModel.orphanedLeftovers.isEmpty {
                viewModel.scanOrphanedLeftovers()
            }
        }
    }

    private var systemPluginsPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("System & Audio Plug-Ins")
                        .font(.title2.weight(.bold))
                    Text("Audio Components/VST/VST3/HAL, Preference Panes, and QuickLook Plug-Ins.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    viewModel.scanSystemPlugins()
                } label: {
                    Label("Rescan Plugins", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isScanningPlugins)
            }

            if viewModel.isScanningPlugins && viewModel.systemPlugins.isEmpty {
                ProgressView("Scanning system and user plugin folders...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.systemPlugins.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "puzzlepiece.extension")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("No third-party plugins found")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(SystemPluginCategory.allCases) { category in
                        let catPlugins = viewModel.systemPlugins.filter { $0.category == category }
                        if !catPlugins.isEmpty {
                            Section(category.rawValue) {
                                ForEach(catPlugins) { plugin in
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(plugin.name)
                                                    .font(.body.weight(.medium))
                                                if plugin.requiresElevatedPermissions {
                                                    Text("System/Admin")
                                                        .font(.caption2)
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 1)
                                                        .background(Color.orange.opacity(0.2), in: Capsule())
                                                        .foregroundStyle(.orange)
                                                }
                                            }
                                            Text(plugin.url.path)
                                                .font(.caption2.monospaced())
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }

                                        Spacer()

                                        Text(ByteCountFormatter.string(fromByteCount: plugin.size, countStyle: .file))
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)

                                        Button {
                                            viewModel.requestRemoveSystemPlugin(plugin)
                                        } label: {
                                            Image(systemName: "trash")
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                        .tint(.red)
                                        .disabled(viewModel.isPerformingOperation)

                                        Button {
                                            NSWorkspace.shared.activateFileViewerSelecting([plugin.url])
                                        } label: {
                                            Image(systemName: "magnifyingglass")
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                    }
                                    .padding(.vertical, 2)
                                }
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
            if viewModel.systemPlugins.isEmpty {
                viewModel.scanSystemPlugins()
            }
        }
    }

    private func handleDroppedApp(providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            handled = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL? = if let data = item as? Data {
                    URL(dataRepresentation: data, relativeTo: nil)
                } else {
                    item as? URL
                }
                guard let url else { return }
                Task { @MainActor in
                    if let appID = viewModel.inspectDroppedApp(at: url) {
                        uiState.mode = .installedApps
                        uiState.selectedAppID = appID
                    }
                }
            }
        }
        return handled
    }
}
