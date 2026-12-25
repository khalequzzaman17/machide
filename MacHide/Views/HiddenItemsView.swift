import SwiftUI
import AppKit
import MacHideCore

private final class HiddenItemsState: ObservableObject {
    @Published var mechanismFilter: HiddenItemsView.MechanismFilter = .all
}

struct HiddenItemsView: View {
    @ObservedObject var viewModel: AppViewModel
    @StateObject private var state = HiddenItemsState()

    enum MechanismFilter: String, CaseIterable, Identifiable {
        case all = "All Hidden"
        case bsdFlag = "BSD Flag"
        case dotPrefixed = "Dot-Prefixed"
        case both = "Both"

        var id: String { rawValue }
    }

    private var hiddenItems: [FileItem] {
        viewModel.scannedItems.filter { item in
            guard item.isHidden else { return false }
            switch state.mechanismFilter {
            case .all:
                return true
            case .bsdFlag:
                return item.visibilityStatus == .hiddenByFlag
            case .dotPrefixed:
                return item.visibilityStatus == .hiddenByDotPrefix
            case .both:
                return item.visibilityStatus == .hiddenByBoth
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Hidden Items")
                        .font(.largeTitle.weight(.bold))
                    Text("\(hiddenItems.count) hidden item(s) in \(viewModel.currentDirectoryURL.lastPathComponent)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Picker("Mechanism", selection: $state.mechanismFilter) {
                    ForEach(MechanismFilter.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }

            SafetyBannerView(
                title: "BSD Hidden Flag vs. Dot-Prefixed Filenames",
                message: "macOS hides items in two ways: (1) BSD UF_HIDDEN flag (chflags hidden), which preserves the original filename, and (2) dot-prefixed filenames like .env, .git, .ssh, or .config. MacHide never renames dot-prefixed items automatically; use 'Rename to Unhide' only when you intentionally want to remove the leading dot.",
                systemImage: "info.circle.fill",
                tint: .blue
            )

            if hiddenItems.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "eye")
                        .font(.system(size: 42))
                        .foregroundStyle(.secondary)
                    Text("No hidden items match this filter")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(hiddenItems) { item in
                    HStack(spacing: 12) {
                        Image(systemName: item.isFolder ? "folder.fill" : "doc.fill")
                            .foregroundStyle(item.visibilityStatus.isDotPrefixed ? .purple : .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.body.weight(.medium))
                            Text(item.url.path)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer()

                        VisibilityBadgeView(status: item.visibilityStatus)

                        if item.visibilityStatus.hasBSDFlag {
                            Button("Clear BSD Flag") {
                                viewModel.executeVisibilityChange(urls: [item.url], hide: false, recursive: false)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        if item.visibilityStatus.isDotPrefixed {
                            Button("Rename to Unhide...") {
                                viewModel.requestRenameToUnhide(item: item)
                            }
                            .buttonStyle(.bordered)
                            .tint(.purple)
                            .controlSize(.small)
                            .disabled(item.isSystemManaged || item.isProtectedLocation)
                        }

                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([item.url])
                        } label: {
                            Image(systemName: "magnifyingglass")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Reveal in Finder")
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(24)
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
