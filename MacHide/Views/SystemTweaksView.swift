import SwiftUI
import AppKit
import MacHideCore

private final class SystemTweaksUIState: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case tweaks = "Tweaks & Privacy"
        case aiAssets = "AI Assets Purger"
        case snapshots = "Snapshots & Simulators"
        var id: String { rawValue }
    }

    @Published var tab: Tab = .tweaks
    @Published var showDryRun: Bool = false
}

struct SystemTweaksView: View {
    @ObservedObject var viewModel: AppViewModel
    @StateObject private var uiState = SystemTweaksUIState()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Tab", selection: $uiState.tab) {
                    ForEach(SystemTweaksUIState.Tab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()

                Spacer()

                if uiState.tab == .tweaks {
                    Toggle("Dry-Run Preview", isOn: $uiState.showDryRun)
                        .toggleStyle(.checkbox)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))

            Divider()

            if uiState.tab == .tweaks {
                tweaksPane
            } else if uiState.tab == .aiAssets {
                aiAssetsPane
            } else {
                snapshotsPane
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var tweaksPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("System Tweaks, Apple Intelligence & Privacy")
                        .font(.title2.weight(.bold))
                    Text("SIP-safe, reversible macOS tweaks inspired by RemoveMacAI.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                Button {
                    viewModel.exportAppleIntelligenceProfileToDesktop()
                } label: {
                    Label("Export AI Block Profile (.mobileconfig)", systemImage: "doc.badge.gearshape")
                }
                .buttonStyle(.bordered)

                Button("Revert All") {
                    viewModel.revertAllSystemTweaks()
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isPerformingOperation)

                Button {
                    viewModel.loadSystemTweaks()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isScanningTweaks)
            }

            List {
                ForEach(SystemTweakCategory.allCases) { category in
                    let items = viewModel.systemTweaks.filter { $0.category == category }
                    if !items.isEmpty {
                        Section {
                            ForEach(items) { item in
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.title)
                                            .font(.body.weight(.medium))
                                        Text(item.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        if uiState.showDryRun {
                                            Text(viewModel.systemTweaksService.dryRunDescription(for: item, apply: !item.isApplied))
                                                .font(.caption2.monospaced())
                                                .foregroundStyle(.cyan)
                                        }
                                    }

                                    Spacer()

                                    Toggle("", isOn: Binding(
                                        get: { item.isApplied },
                                        set: { _ in viewModel.toggleSystemTweak(item) }
                                    ))
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .disabled(viewModel.isPerformingOperation)
                                }
                                .padding(.vertical, 3)
                            }
                        } header: {
                            HStack {
                                Label(category.rawValue, systemImage: category.systemImage)
                                    .font(.caption.weight(.semibold))
                                Spacer()
                                Button("Apply All") {
                                    viewModel.applyAllTweaksInCategory(category, apply: true)
                                }
                                .buttonStyle(.borderless)
                                .font(.caption)
                            }
                        }
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(24)
        .onAppear {
            if viewModel.systemTweaks.isEmpty {
                viewModel.loadSystemTweaks()
            }
        }
    }

    private var aiAssetsPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Apple Intelligence & Generative Assets")
                        .font(.title2.weight(.bold))
                    Text("Reclaim SSD space from local AI caches and /Library/AssetsV2 foundation models (keeps SIP intact).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                Button {
                    viewModel.scanAIAssets()
                } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isScanningAIAssets)

                let selectedBytes = viewModel.aiAssets.filter(\.isSelected).reduce(0) { $0 + $1.size }
                Button {
                    viewModel.requestPurgeAIAssets()
                } label: {
                    Label(
                        "Purge (\(ByteCountFormatter.string(fromByteCount: selectedBytes, countStyle: .file)))",
                        systemImage: "trash.fill"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(selectedBytes == 0 || viewModel.isPerformingOperation)
            }

            if viewModel.isScanningAIAssets && viewModel.aiAssets.isEmpty {
                ProgressView("Scanning for local AI model caches...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.aiAssets.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 40))
                        .foregroundStyle(.green)
                    Text("No local Apple Intelligence caches or assets found")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(viewModel.aiAssets) { asset in
                    HStack(spacing: 10) {
                        Toggle("", isOn: Binding(
                            get: { asset.isSelected },
                            set: { _ in viewModel.toggleAIAsset(id: asset.id) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.checkbox)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(asset.name)
                                    .font(.body.weight(.medium))
                                if asset.requiresAdmin {
                                    Text("System/Admin")
                                        .font(.caption2)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.orange.opacity(0.2), in: Capsule())
                                        .foregroundStyle(.orange)
                                }
                            }
                            Text(asset.url.path)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer()

                        Text(ByteCountFormatter.string(fromByteCount: asset.size, countStyle: .file))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)

                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([asset.url])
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
            if viewModel.aiAssets.isEmpty {
                viewModel.scanAIAssets()
            }
        }
    }

    private var snapshotsPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Local Snapshots & Xcode Simulators")
                        .font(.title2.weight(.bold))
                    Text("Free APFS purgeable space by removing local Time Machine snapshots and unavailable Xcode simulators.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                Button {
                    viewModel.deleteUnavailableSimulators()
                } label: {
                    Label("Clean Unavailable Simulators", systemImage: "iphone.slash")
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isPerformingOperation)

                Button {
                    viewModel.scanTimeMachineSnapshots()
                } label: {
                    Label("Scan Snapshots", systemImage: "clock.arrow.2.circlepath")
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isScanningSnapshots)
            }

            if viewModel.isScanningSnapshots && viewModel.timeMachineSnapshots.isEmpty {
                ProgressView("Listing APFS Time Machine local snapshots...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.timeMachineSnapshots.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock.badge.checkmark")
                        .font(.system(size: 40))
                        .foregroundStyle(.green)
                    Text("No local Time Machine snapshots found")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(viewModel.timeMachineSnapshots) { snap in
                    HStack {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(.blue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(snap.dateLabel)
                                .font(.body.weight(.medium))
                            Text(snap.snapshotName)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            viewModel.requestDeleteTimeMachineSnapshot(snap)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(.red)
                        .disabled(viewModel.isPerformingOperation)
                    }
                    .padding(.vertical, 3)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(24)
        .onAppear {
            if viewModel.timeMachineSnapshots.isEmpty {
                viewModel.scanTimeMachineSnapshots()
            }
        }
    }
}
