import SwiftUI
import UniformTypeIdentifiers
import MacHideCore

struct BulkOperationsView: View {
    @ObservedObject var viewModel: AppViewModel
    @StateObject private var bulkVM = BulkOperationsViewModel()

    private var previewTargets: [FileItem] {
        bulkVM.matchingItems(in: viewModel.scannedItems)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bulk Operations")
                        .font(.largeTitle.weight(.bold))
                    Text("Target specific file types, folders, or dropped items in \(viewModel.currentDirectoryURL.path).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                scopeCard
                dropZoneCard

                SafetyBannerView(
                    title: "Selective & Safe Execution",
                    message: "Only matched items are modified. Unselected items are never touched. Recursive operations require explicit confirmation and never follow symbolic links unless enabled in Settings.",
                    systemImage: "shield.checkered",
                    tint: .green
                )
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var scopeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Directory Scope & File Type Filter")
                .font(.headline)

            Picker("Target Scope", selection: $bulkVM.targetScope) {
                ForEach(BulkOperationsViewModel.TargetScope.allCases) { scope in
                    Text(scope.rawValue).tag(scope)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)

            if bulkVM.targetScope == .specificExtensions {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Comma-separated extensions (e.g. log, tmp, bak)", text: $bulkVM.extensionFilterText)
                        .textFieldStyle(.roundedBorder)

                    let available = bulkVM.availableExtensions(in: viewModel.scannedItems)
                    if !available.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                Text("Detected:")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                ForEach(available, id: \.self) { ext in
                                    Button(".\(ext)") {
                                        var current = bulkVM.parsedExtensions()
                                        if current.contains(ext) {
                                            current.remove(ext)
                                        } else {
                                            current.insert(ext)
                                        }
                                        bulkVM.extensionFilterText = current.sorted().joined(separator: ", ")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                            }
                        }
                    }
                }
            }

            Toggle("Apply recursively to matched folders", isOn: $bulkVM.recursive)
                .toggleStyle(.checkbox)

            HStack {
                Text("\(previewTargets.count) item(s) matched in current directory")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    let urls = previewTargets.map(\.url)
                    viewModel.executeVisibilityChange(
                        urls: urls,
                        hide: true,
                        recursive: bulkVM.recursive,
                        operationType: .bulkHide,
                        summaryPrefix: "Bulk hide (\(bulkVM.targetScope.rawValue))"
                    )
                } label: {
                    Label("Hide Matched", systemImage: "eye.slash.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(previewTargets.isEmpty || viewModel.isPerformingOperation)

                Button {
                    let urls = previewTargets.map(\.url)
                    viewModel.executeVisibilityChange(
                        urls: urls,
                        hide: false,
                        recursive: bulkVM.recursive,
                        operationType: .bulkShow,
                        summaryPrefix: "Bulk show (\(bulkVM.targetScope.rawValue))"
                    )
                } label: {
                    Label("Show Matched", systemImage: "eye.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(previewTargets.isEmpty || viewModel.isPerformingOperation)
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private var dropZoneCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Drag & Drop Staging Zone")
                    .font(.headline)
                Spacer()
                if !bulkVM.customDroppedURLs.isEmpty {
                    Button("Clear Staged") {
                        bulkVM.clearDroppedURLs()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            VStack(spacing: 8) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(bulkVM.isDropTargeted ? Color.accentColor : .secondary)
                Text(bulkVM.customDroppedURLs.isEmpty
                     ? "Drop files or folders here to stage them for bulk Hide/Show"
                     : "\(bulkVM.customDroppedURLs.count) item(s) staged")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        bulkVM.isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.35),
                        style: StrokeStyle(lineWidth: 1.5, dash: [6])
                    )
            )
            .onDrop(of: [.fileURL], isTargeted: $bulkVM.isDropTargeted) { providers in
                handleDrop(providers: providers)
            }

            if !bulkVM.customDroppedURLs.isEmpty {
                ForEach(bulkVM.customDroppedURLs, id: \.path) { url in
                    Text(url.path)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                HStack {
                    Spacer()
                    Button("Hide Staged") {
                        viewModel.executeVisibilityChange(
                            urls: bulkVM.customDroppedURLs,
                            hide: true,
                            recursive: bulkVM.recursive,
                            operationType: .bulkHide
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)

                    Button("Show Staged") {
                        viewModel.executeVisibilityChange(
                            urls: bulkVM.customDroppedURLs,
                            hide: false,
                            recursive: bulkVM.recursive,
                            operationType: .bulkShow
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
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

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            handled = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                guard let urlData = data as? Data,
                      let url = URL(dataRepresentation: urlData, relativeTo: nil) else { return }
                Task { @MainActor in
                    bulkVM.addDroppedURLs([url])
                }
            }
        }
        return handled
    }
}
