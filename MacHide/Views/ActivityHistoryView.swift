import SwiftUI
import AppKit
import UniformTypeIdentifiers
import MacHideCore

struct ActivityHistoryView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Activity History")
                        .font(.largeTitle.weight(.bold))
                    Text("Every visibility change is logged with exact state for safe Undo.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    let panel = NSSavePanel()
                    panel.allowedContentTypes = [.commaSeparatedText]
                    panel.nameFieldStringValue = "MacHide-History.csv"
                    if panel.runModal() == .OK, let url = panel.url {
                        viewModel.exportHistoryCSV(to: url)
                    }
                } label: {
                    Label("Export CSV", systemImage: "tablecells")
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.activityHistory.isEmpty)

                Button {
                    let panel = NSSavePanel()
                    panel.allowedContentTypes = [.json]
                    panel.nameFieldStringValue = "MacHide-History.json"
                    if panel.runModal() == .OK, let url = panel.url {
                        viewModel.exportHistoryJSON(to: url)
                    }
                } label: {
                    Label("Export JSON", systemImage: "curlybraces")
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.activityHistory.isEmpty)

                Button(role: .destructive) {
                    viewModel.clearActivityHistory()
                } label: {
                    Label("Clear History", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.activityHistory.isEmpty)
            }

            if viewModel.activityHistory.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 42))
                        .foregroundStyle(.secondary)
                    Text("No activity recorded yet")
                        .font(.headline)
                    Text("Operations performed from Dashboard, File Explorer, or Bulk Operations will appear here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(viewModel.activityHistory) { record in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            outcomeBadge(record.outcome)
                            Text(record.operationType.rawValue)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(record.timestamp, style: .relative)
                                .font(.caption2)
                                .foregroundStyle(.secondary)

                            if record.canUndo {
                                Button("Undo") {
                                    viewModel.undoRecord(record)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            } else if record.isUndone {
                                Text("Undone")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.secondary.opacity(0.15), in: Capsule())
                            }
                        }

                        Text(record.summary)
                            .font(.body.weight(.medium))

                        if !record.errorDetails.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(record.errorDetails, id: \.self) { err in
                                    Text(err)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.red)
                                }
                            }
                            .padding(8)
                            .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding(.vertical, 6)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(24)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func outcomeBadge(_ outcome: ActivityRecord.OperationOutcome) -> some View {
        let color: Color = switch outcome {
        case .succeeded: .green
        case .partialFailure: .orange
        case .failed: .red
        }
        return Text(outcome.rawValue)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.16), in: Capsule())
    }
}
