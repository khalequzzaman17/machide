import SwiftUI
import AppKit
import UniformTypeIdentifiers
import MacHideCore

struct FileExplorerView: View {
    @ObservedObject var viewModel: AppViewModel
    @StateObject private var explorerVM = FileExplorerViewModel()

    private var filteredItems: [FileItem] {
        explorerVM.filteredItems(from: viewModel.scannedItems)
    }

    private var selectedItems: [FileItem] {
        explorerVM.selectedItems(from: filteredItems)
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbarHeader
            Divider()
            filterBar
            Divider()

            if !selectedItems.isEmpty {
                selectionActionBar
                Divider()
            }

            itemList
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.accentColor, lineWidth: explorerVM.isDropTargeted ? 2.5 : 0)
                .padding(6)
        )
        .onDrop(of: [.fileURL], isTargeted: $explorerVM.isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private var toolbarHeader: some View {
        HStack(spacing: 10) {
            Button {
                viewModel.navigateUp()
                explorerVM.deselectAll()
            } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.bordered)
            .help("Parent Folder")

            Button {
                viewModel.navigateTo(FileManager.default.homeDirectoryForCurrentUser)
                explorerVM.deselectAll()
            } label: {
                Image(systemName: "house")
            }
            .buttonStyle(.bordered)
            .help("Home Folder")

            Text(viewModel.currentDirectoryURL.path)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.head)
                .textSelection(.enabled)

            Spacer()

            Button {
                if let url = FolderPicker.chooseFolder(initialURL: viewModel.currentDirectoryURL) {
                    viewModel.navigateTo(url)
                    explorerVM.deselectAll()
                }
            } label: {
                Label("Open Folder", systemImage: "folder")
            }
            .buttonStyle(.bordered)

            Button {
                viewModel.scanCurrentDirectory()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .help("Refresh")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var filterBar: some View {
        HStack(spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search files and folders...", text: $explorerVM.searchText)
                    .textFieldStyle(.plain)
                if !explorerVM.searchText.isEmpty {
                    Button {
                        explorerVM.searchText = ""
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
            .frame(maxWidth: 280)

            Picker("Filter", selection: $explorerVM.filterOption) {
                ForEach(FileFilterOption.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .fixedSize()

            Spacer()

            Toggle("Recursive", isOn: $explorerVM.applyRecursively)
                .toggleStyle(.checkbox)
                .help("Apply Hide/Show operations recursively to selected folders (requires confirmation).")

            Button("Select All") {
                explorerVM.selectAll(filteredItems)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            if !explorerVM.selectedItemIDs.isEmpty {
                Button("Clear") {
                    explorerVM.deselectAll()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var selectionActionBar: some View {
        HStack(spacing: 12) {
            Text("\(selectedItems.count) selected")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)

            Spacer()

            Button {
                QuickLookPreviewCoordinator.shared.preview(urls: selectedItems.map(\.url))
            } label: {
                Label("Quick Look", systemImage: "eye.circle")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .keyboardShortcut("y", modifiers: .command)

            Button {
                viewModel.executeVisibilityChange(
                    urls: selectedItems.map(\.url),
                    hide: true,
                    recursive: explorerVM.applyRecursively
                )
            } label: {
                Label("Hide Selected", systemImage: "eye.slash")
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.small)

            Button {
                QuickLookPreviewCoordinator.shared.preview(urls: selectedItems.map(\.url))
            } label: {
                Label("Quick Look", systemImage: "eye.circle")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .keyboardShortcut("y", modifiers: .command)

            Button {
                viewModel.executeVisibilityChange(
                    urls: selectedItems.map(\.url),
                    hide: false,
                    recursive: explorerVM.applyRecursively
                )
            } label: {
                Label("Show Selected", systemImage: "eye")
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .controlSize(.small)

            Button {
                viewModel.setLockedForItems(urls: selectedItems.map(\.url), lock: true)
            } label: {
                Label("Lock", systemImage: "lock.fill")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                viewModel.setLockedForItems(urls: selectedItems.map(\.url), lock: false)
            } label: {
                Label("Unlock", systemImage: "lock.open")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                viewModel.requestShredItems(urls: selectedItems.map(\.url))
            } label: {
                Label("Shred", systemImage: "flame.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.small)
            .help("Overwrite and permanently delete selected items")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.1))
    }

    private var itemList: some View {
        Group {
            if filteredItems.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "folder.badge.questionmark")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("No matching items")
                        .font(.headline)
                    Text("Try changing the search query, filter, or drag a folder here to inspect it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredItems, selection: $explorerVM.selectedItemIDs) { item in
                    FileRowView(
                        item: item,
                        isSelected: explorerVM.selectedItemIDs.contains(item.id),
                        onToggleSelect: { explorerVM.toggleSelection(for: item) },
                        onOpenFolder: {
                            if item.isFolder {
                                viewModel.navigateTo(item.url)
                                explorerVM.deselectAll()
                            }
                        }
                    )
                    .contextMenu {
                        itemContextMenu(for: item)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
    }

    @ViewBuilder
    private func itemContextMenu(for item: FileItem) -> some View {
        if item.isFolder {
            Button("Open Folder") {
                viewModel.navigateTo(item.url)
                explorerVM.deselectAll()
            }
            Divider()
        }

        Button("Hide (BSD Flag)") {
            viewModel.executeVisibilityChange(
                urls: [item.url],
                hide: true,
                recursive: explorerVM.applyRecursively
            )
        }

        Button("Show (Clear BSD Flag)") {
            viewModel.executeVisibilityChange(
                urls: [item.url],
                hide: false,
                recursive: explorerVM.applyRecursively
            )
        }

        if item.visibilityStatus.isDotPrefixed {
            Divider()
            Button("Rename to Unhide...") {
                viewModel.requestRenameToUnhide(item: item)
            }
        }

        Divider()

        Button("Quick Look") {
            QuickLookPreviewCoordinator.shared.preview(urls: [item.url])
        }

        Button("Reveal in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([item.url])
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            handled = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                guard let urlData = data as? Data,
                      let url = URL(dataRepresentation: urlData, relativeTo: nil) else { return }
                Task { @MainActor in
                    var isDir: ObjCBool = false
                    if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                        viewModel.navigateTo(url)
                        explorerVM.deselectAll()
                    } else {
                        viewModel.navigateTo(url.deletingLastPathComponent())
                        explorerVM.selectedItemIDs = [url.path]
                    }
                }
            }
        }
        return handled
    }
}

private struct FileRowView: View {
    let item: FileItem
    let isSelected: Bool
    let onToggleSelect: () -> Void
    let onOpenFolder: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onToggleSelect) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)

            Image(systemName: iconName)
                .font(.title3)
                .foregroundStyle(iconColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.body.weight(.medium))
                        .opacity(item.isHidden ? 0.72 : 1.0)
                    if item.isProtectedLocation {
                        Image(systemName: "lock.shield.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                            .help("Protected system location")
                    } else if item.isSystemManaged {
                        Image(systemName: "gear.badge")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                            .help("System-managed item")
                    }
                }

                Text(item.parentPath)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            Text(item.itemType.rawValue)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 82, alignment: .leading)

            Text(item.formattedSize)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 74, alignment: .trailing)

            Text(item.formattedDate)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 135, alignment: .trailing)

            VisibilityBadgeView(status: item.visibilityStatus)
                .frame(width: 120, alignment: .trailing)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            onOpenFolder()
        }
    }

    private var iconName: String {
        switch item.itemType {
        case .folder:
            return "folder.fill"
        case .symlink:
            return "link"
        case .file:
            return "doc.fill"
        }
    }

    private var iconColor: Color {
        switch item.itemType {
        case .folder:
            return item.isHidden ? .purple : .blue
        case .symlink:
            return .cyan
        case .file:
            return item.isHidden ? .orange : .secondary
        }
    }
}
