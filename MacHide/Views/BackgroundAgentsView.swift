import SwiftUI
import AppKit
import MacHideCore

private final class BackgroundAgentsUIState: ObservableObject {
    @Published var searchText: String = ""
    @Published var scopeFilter: ScopeFilter = .all

    enum ScopeFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case userAgent = "User Agents"
        case globalAgent = "Global Agents"
        case systemDaemon = "System Daemons"
        var id: String { rawValue }
    }
}

struct BackgroundAgentsView: View {
    @ObservedObject var viewModel: AppViewModel
    @StateObject private var uiState = BackgroundAgentsUIState()

    private var filteredAgents: [BackgroundAgentItem] {
        let query = uiState.searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return viewModel.backgroundAgents.filter { agent in
            let matchesScope: Bool = switch uiState.scopeFilter {
            case .all: true
            case .userAgent: agent.scope == .userAgent
            case .globalAgent: agent.scope == .globalAgent
            case .systemDaemon: agent.scope == .systemDaemon
            }
            guard matchesScope else { return false }
            if query.isEmpty { return true }
            return agent.label.lowercased().contains(query)
                || (agent.programPath?.lowercased().contains(query) ?? false)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Background Agents & Startup Items")
                        .font(.largeTitle.weight(.bold))
                    Text("\(filteredAgents.count) LaunchAgent/LaunchDaemon plist(s) discovered")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    viewModel.scanBackgroundAgents()
                } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isScanningAgents)
            }

            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search label or executable...", text: $uiState.searchText)
                        .textFieldStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .frame(maxWidth: 280)

                Picker("Scope", selection: $uiState.scopeFilter) {
                    ForEach(BackgroundAgentsUIState.ScopeFilter.allCases) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()

                Spacer()
            }

            if viewModel.isScanningAgents && viewModel.backgroundAgents.isEmpty {
                ProgressView("Scanning LaunchAgents and LaunchDaemons...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredAgents.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "cpu")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("No matching background agents")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredAgents) { agent in
                    HStack(spacing: 12) {
                        Circle()
                            .fill(agent.isLoaded ? Color.green : Color.gray.opacity(0.4))
                            .frame(width: 9, height: 9)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(agent.label)
                                    .font(.body.weight(.medium))
                                Text(agent.scope.rawValue)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(
                                        (agent.scope.requiresAdmin ? Color.orange : Color.blue).opacity(0.16),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(agent.scope.requiresAdmin ? .orange : .blue)
                                if agent.runAtLoad {
                                    Text("RunAtLoad")
                                        .font(.caption2)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.secondary.opacity(0.18), in: Capsule())
                                }
                            }

                            Text(agent.programPath ?? agent.plistURL.path)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer()

                        Button(agent.isLoaded ? "Disable" : "Enable") {
                            viewModel.toggleBackgroundAgent(agent)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(agent.isLoaded ? .orange : .green)
                        .disabled(viewModel.isPerformingOperation)

                        Button {
                            viewModel.requestRemoveBackgroundAgent(agent)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(.red)
                        .disabled(viewModel.isPerformingOperation)

                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([agent.plistURL])
                        } label: {
                            Image(systemName: "magnifyingglass")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Reveal plist in Finder")
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(24)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            if viewModel.backgroundAgents.isEmpty {
                viewModel.scanBackgroundAgents()
            }
        }
    }
}
