import SwiftUI
import AppKit
import MacHideCore

private final class JunkCleanerUIState: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case junk = "System & Dev Junk"
        case largeFiles = "Large & Old Files"
        case duplicates = "Duplicate Files"
        case spaceLens = "Space Lens"
        var id: String { rawValue }
    }

    @Published var tab: Tab = .junk
    @Published var minimumSizeMB: Int64 = 100
}

struct JunkCleanerView: View {
    @ObservedObject var viewModel: AppViewModel
    @StateObject private var uiState = JunkCleanerUIState()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Tab", selection: $uiState.tab) {
                    ForEach(JunkCleanerUIState.Tab.allCases) { tab in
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

            if uiState.tab == .junk {
                junkPane
            } else if uiState.tab == .largeFiles {
                largeFilesPane
            } else if uiState.tab == .duplicates {
                duplicatesPane
            } else {
                spaceLensPane
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var junkPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("System & Developer Junk")
                        .font(.title2.weight(.bold))
                    Text("Caches, logs, Xcode DerivedData, SwiftPM/Homebrew/npm/Composer caches, and Trash.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    viewModel.scanJunk()
                } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isScanningJunk)

                Button("Select Safe") {
                    viewModel.setAllJunkSelected(true)
                }
                .buttonStyle(.bordered)

                Button("Deselect All") {
                    viewModel.setAllJunkSelected(false)
                }
                .buttonStyle(.bordered)

                let selectedSize = viewModel.junkItems.filter(\.isSelected).reduce(0) { $0 + $1.size }
                Button {
                    viewModel.requestCleanJunk()
                } label: {
                    Label(
                        "Clean (\(ByteCountFormatter.string(fromByteCount: selectedSize, countStyle: .file)))",
                        systemImage: "sparkles"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(selectedSize == 0 || viewModel.isPerformingOperation)
            }

            if viewModel.isScanningJunk && viewModel.junkItems.isEmpty {
                ProgressView("Scanning caches, logs, and developer artifacts...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.junkItems.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 40))
                        .foregroundStyle(.green)
                    Text("No cleanable junk found")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(JunkCategory.allCases) { category in
                        let catItems = viewModel.junkItems.filter { $0.category == category }
                        if !catItems.isEmpty {
                            Section {
                                ForEach(catItems) { item in
                                    HStack(spacing: 10) {
                                        Toggle("", isOn: Binding(
                                            get: { item.isSelected },
                                            set: { _ in viewModel.toggleJunkItem(id: item.id) }
                                        ))
                                        .labelsHidden()
                                        .toggleStyle(.checkbox)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.name)
                                                .font(.body.weight(.medium))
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
                                    .padding(.vertical, 2)
                                }
                            } header: {
                                let catBytes = catItems.reduce(0) { $0 + $1.size }
                                Label(
                                    "\(category.rawValue) (\(ByteCountFormatter.string(fromByteCount: catBytes, countStyle: .file)))",
                                    systemImage: category.systemImage
                                )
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
            if viewModel.junkItems.isEmpty {
                viewModel.scanJunk()
            }
        }
    }

    private var largeFilesPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Large & Old Files")
                        .font(.title2.weight(.bold))
                    Text("Scanning: \(viewModel.largeFilesScanURL.path)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Picker("Threshold", selection: $uiState.minimumSizeMB) {
                    Text("50 MB+").tag(Int64(50))
                    Text("100 MB+").tag(Int64(100))
                    Text("500 MB+").tag(Int64(500))
                }
                .frame(width: 110)

                Button("Choose Folder") {
                    if let url = FolderPicker.chooseFolder(initialURL: viewModel.largeFilesScanURL, title: "Choose Folder to Scan") {
                        viewModel.largeFilesScanURL = url
                        viewModel.scanLargeFiles(minimumMB: uiState.minimumSizeMB)
                    }
                }
                .buttonStyle(.bordered)

                Button {
                    viewModel.scanLargeFiles(minimumMB: uiState.minimumSizeMB)
                } label: {
                    Label("Scan", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isScanningLargeFiles)

                let selectedSize = viewModel.largeFiles.filter(\.isSelected).reduce(0) { $0 + $1.size }
                Button {
                    viewModel.requestRemoveLargeFiles()
                } label: {
                    Label(
                        "Trash Selected (\(ByteCountFormatter.string(fromByteCount: selectedSize, countStyle: .file)))",
                        systemImage: "trash.fill"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(selectedSize == 0 || viewModel.isPerformingOperation)
            }

            if viewModel.isScanningLargeFiles {
                ProgressView("Scanning for large files and installers (.dmg, .pkg, .iso)...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.largeFiles.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "externaldrive.badge.checkmark")
                        .font(.system(size: 40))
                        .foregroundStyle(.green)
                    Text("No large files or installers found")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(viewModel.largeFiles) { item in
                    HStack(spacing: 10) {
                        Toggle("", isOn: Binding(
                            get: { item.isSelected },
                            set: { _ in viewModel.toggleLargeFile(id: item.id) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.checkbox)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(item.name)
                                    .font(.body.weight(.medium))
                                if item.isInstallerArchive {
                                    Text("Installer")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(Color.purple.opacity(0.18), in: Capsule())
                                        .foregroundStyle(.purple)
                                }
                            }
                            Text(item.url.path)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer()

                        if let modDate = item.modificationDate {
                            Text(modDate.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.orange)

                        Button {
                            QuickLookPreviewCoordinator.shared.preview(urls: [item.url])
                        } label: {
                            Image(systemName: "eye")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help("Quick Look")

                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([item.url])
                        } label: {
                            Image(systemName: "magnifyingglass")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help("Reveal in Finder")
                    }
                    .padding(.vertical, 3)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(24)
        .onAppear {
            if viewModel.largeFiles.isEmpty {
                viewModel.scanLargeFiles(minimumMB: uiState.minimumSizeMB)
            }
        }
    }

    private var duplicatesPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Duplicate Files Finder")
                        .font(.title2.weight(.bold))
                    Text("SHA-256 verified duplicates in: \(viewModel.duplicatesScanURL.path)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Choose Folder") {
                    if let url = FolderPicker.chooseFolder(initialURL: viewModel.duplicatesScanURL, title: "Choose Folder for Duplicate Scan") {
                        viewModel.duplicatesScanURL = url
                        viewModel.scanDuplicates()
                    }
                }
                .buttonStyle(.bordered)

                Button {
                    viewModel.scanDuplicates()
                } label: {
                    Label("Scan", systemImage: "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isScanningDuplicates)

                let savings = viewModel.duplicateGroups.reduce(0) { $0 + $1.potentialSavings }
                Button {
                    viewModel.requestCleanDuplicates()
                } label: {
                    Label(
                        "Trash Duplicates (\(ByteCountFormatter.string(fromByteCount: savings, countStyle: .file)))",
                        systemImage: "trash.fill"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(savings == 0 || viewModel.isPerformingOperation)
            }

            if viewModel.isScanningDuplicates {
                ProgressView("Hashing files with SHA-256 to find exact duplicates...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.duplicateGroups.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.green)
                    Text("No duplicate files found")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(viewModel.duplicateGroups) { group in
                        Section {
                            ForEach(group.files) { entry in
                                HStack(spacing: 10) {
                                    Toggle("", isOn: Binding(
                                        get: { entry.isSelected },
                                        set: { _ in viewModel.toggleDuplicateEntry(groupID: group.id, entryID: entry.id) }
                                    ))
                                    .labelsHidden()
                                    .toggleStyle(.checkbox)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.name)
                                            .font(.body.weight(.medium))
                                        Text(entry.url.path)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }

                                    Spacer()

                                    Text(ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)

                                    Button {
                                        NSWorkspace.shared.activateFileViewerSelecting([entry.url])
                                    } label: {
                                        Image(systemName: "magnifyingglass")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                                .padding(.vertical, 2)
                            }
                        } header: {
                            Text("\(group.files.count) identical copies • \(ByteCountFormatter.string(fromByteCount: group.fileSize, countStyle: .file)) each")
                                .font(.caption.weight(.semibold))
                        }
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(24)
        .onAppear {
            if viewModel.duplicateGroups.isEmpty {
                viewModel.scanDuplicates()
            }
        }
    }

    private var spaceLensPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Space Lens")
                        .font(.title2.weight(.bold))
                    Text("Folder size breakdown for: \(viewModel.spaceLensURL.path)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Up") {
                    let parent = viewModel.spaceLensURL.deletingLastPathComponent()
                    if parent.path != viewModel.spaceLensURL.path {
                        viewModel.spaceLensURL = parent
                        viewModel.scanSpaceLens()
                    }
                }
                .buttonStyle(.bordered)

                Button("Choose Folder") {
                    if let url = FolderPicker.chooseFolder(initialURL: viewModel.spaceLensURL, title: "Choose Folder for Space Lens") {
                        viewModel.spaceLensURL = url
                        viewModel.scanSpaceLens()
                    }
                }
                .buttonStyle(.bordered)

                if viewModel.isScanningSpaceLens {
                    Button("Cancel") {
                        viewModel.cancelSpaceLens()
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        viewModel.scanSpaceLens()
                    } label: {
                        Label("Scan", systemImage: "chart.bar.xaxis")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            if viewModel.isScanningSpaceLens {
                ProgressView("Calculating folder sizes...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.spaceLensEntries.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "chart.pie")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("No items to display")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(viewModel.spaceLensEntries) { entry in
                    HStack(spacing: 12) {
                        Image(systemName: entry.isDirectory ? "folder.fill" : "doc.fill")
                            .foregroundStyle(entry.isDirectory ? .blue : .secondary)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(entry.name)
                                    .font(.body.weight(.medium))
                                Spacer()
                                Text(ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file))
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                Text(String(format: "(%.1f%%)", entry.shareOfParent * 100))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(value: min(max(entry.shareOfParent, 0), 1))
                                .tint(entry.shareOfParent > 0.3 ? .orange : .blue)
                        }

                        if entry.isDirectory {
                            Button {
                                viewModel.spaceLensURL = entry.url
                                viewModel.scanSpaceLens()
                            } label: {
                                Image(systemName: "arrow.right.circle")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .help("Drill into folder")
                        }

                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([entry.url])
                        } label: {
                            Image(systemName: "magnifyingglass")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)

                        Button {
                            viewModel.requestRemoveSpaceLensEntry(entry)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(.red)
                    }
                    .padding(.vertical, 3)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(24)
        .onAppear {
            if viewModel.spaceLensEntries.isEmpty {
                viewModel.scanSpaceLens()
            }
        }
    }
}
