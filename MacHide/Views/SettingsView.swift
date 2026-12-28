import SwiftUI
import AppKit
import UniformTypeIdentifiers
import MacHideCore

struct SettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        Form {
            Section("Scan & Explorer") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Default Scan Directory")
                        Text(viewModel.settings.defaultScanDirectoryPath)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Choose...") {
                        let initial = URL(fileURLWithPath: viewModel.settings.defaultScanDirectoryPath)
                        if let url = FolderPicker.chooseFolder(initialURL: initial, title: "Default Scan Directory") {
                            viewModel.settings.defaultScanDirectoryPath = url.path
                            viewModel.saveSettings()
                        }
                    }
                }
            }

            Section("Safety & Confirmation") {
                Toggle("Confirm before bulk operations", isOn: $viewModel.settings.confirmBeforeBulkOperations)
                    .onChange(of: viewModel.settings.confirmBeforeBulkOperations) { _ in
                        viewModel.saveSettings()
                    }

                Toggle("Allow recursive operations by default", isOn: $viewModel.settings.allowRecursiveOperationsByDefault)
                    .onChange(of: viewModel.settings.allowRecursiveOperationsByDefault) { _ in
                        viewModel.saveSettings()
                    }

                Toggle("Follow symbolic links during recursive scans", isOn: $viewModel.settings.followSymbolicLinksRecursively)
                    .onChange(of: viewModel.settings.followSymbolicLinksRecursively) { _ in
                        viewModel.saveSettings()
                    }
            }

            Section("Finder Integration & Startup") {
                Toggle("Automatically refresh Finder on global visibility change", isOn: $viewModel.settings.autoRefreshFinderOnGlobalChange)
                    .onChange(of: viewModel.settings.autoRefreshFinderOnGlobalChange) { _ in
                        viewModel.saveSettings()
                    }

                Toggle("Auto-arrange Finder icons serially by name", isOn: $viewModel.settings.autoArrangeFinderIconsByName)
                    .onChange(of: viewModel.settings.autoArrangeFinderIconsByName) { _ in
                        viewModel.saveSettings()
                    }

                Toggle("Launch at Login", isOn: $viewModel.settings.launchAtLogin)
                    .onChange(of: viewModel.settings.launchAtLogin) { _ in
                        viewModel.saveSettings()
                    }
                    .disabled(!viewModel.launchAtLoginService.isAvailableInCurrentContext)

                Toggle("Global Hotkey (⌘⇧H to toggle Finder visibility)", isOn: $viewModel.settings.enableGlobalHotkey)
                    .onChange(of: viewModel.settings.enableGlobalHotkey) { _ in
                        viewModel.saveSettings()
                    }
            }

            Section("Auto-Clean Schedule (Runs on Launch)") {
                Picker("Auto-empty Trash items older than", selection: $viewModel.settings.autoCleanOldTrashDays) {
                    Text("Off").tag(0)
                    Text("14 Days").tag(14)
                    Text("30 Days").tag(30)
                }
                .onChange(of: viewModel.settings.autoCleanOldTrashDays) { _ in
                    viewModel.saveSettings()
                    viewModel.runAutoCleanIfEnabled()
                }

                Picker("Auto-trash Downloads installers older than", selection: $viewModel.settings.autoCleanOldInstallersDays) {
                    Text("Off").tag(0)
                    Text("14 Days").tag(14)
                    Text("30 Days").tag(30)
                }
                .onChange(of: viewModel.settings.autoCleanOldInstallersDays) { _ in
                    viewModel.saveSettings()
                    viewModel.runAutoCleanIfEnabled()
                }
            }

            Section("Storage & Trash Alerts") {
                Toggle("Warn on low disk space or large Trash", isOn: $viewModel.settings.enableStorageAlerts)
                    .onChange(of: viewModel.settings.enableStorageAlerts) { _ in
                        viewModel.saveSettings()
                    }

                Picker("Low disk space threshold", selection: $viewModel.settings.lowDiskAlertThresholdGB) {
                    Text("5 GB").tag(5)
                    Text("10 GB").tag(10)
                    Text("20 GB").tag(20)
                }
                .onChange(of: viewModel.settings.lowDiskAlertThresholdGB) { _ in
                    viewModel.saveSettings()
                }

                Picker("Large Trash threshold", selection: $viewModel.settings.largeTrashAlertThresholdGB) {
                    Text("2 GB").tag(2)
                    Text("5 GB").tag(5)
                    Text("10 GB").tag(10)
                }
                .onChange(of: viewModel.settings.largeTrashAlertThresholdGB) { _ in
                    viewModel.saveSettings()
                }
            }

            Section("Protected Directories") {
                ForEach(viewModel.settings.protectedDirectories, id: \.self) { path in
                    HStack {
                        Image(systemName: "lock.shield")
                            .foregroundStyle(.red)
                        Text(path)
                            .font(.system(.body, design: .monospaced))
                        Spacer()
                        Button {
                            viewModel.removeProtectedDirectory(path)
                        } label: {
                            Image(systemName: "minus.circle")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack {
                    Button("Add Protected Directory...") {
                        if let url = FolderPicker.chooseFolder(title: "Add Protected Directory") {
                            viewModel.addProtectedDirectory(url.path)
                        }
                    }
                    Spacer()
                    Button("Reset to Defaults") {
                        viewModel.resetProtectedDirectories()
                    }
                }
            }

            Section("Profiles & Backup") {
                HStack {
                    Button("Export Profile...") {
                        let panel = NSSavePanel()
                        panel.allowedContentTypes = [.json]
                        panel.nameFieldStringValue = "MacHide-Profile.json"
                        if panel.runModal() == .OK, let url = panel.url {
                            viewModel.exportProfile(to: url)
                        }
                    }

                    Button("Import Profile...") {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [.json]
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK, let url = panel.url {
                            viewModel.importProfile(from: url)
                        }
                    }
                }
            }

            Section("CLI Companion") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bundled CLI path:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("/Applications/MacHide.app/Contents/MacOS/machide-cli")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }

            Section("Operation History") {
                HStack {
                    Text("Stored history entries: \(viewModel.activityHistory.count)")
                    Spacer()
                    Button("Clear History", role: .destructive) {
                        viewModel.clearActivityHistory()
                    }
                    .disabled(viewModel.activityHistory.isEmpty)
                }
            }

            Section("About & Developer") {
                HStack {
                    Text("Application")
                    Spacer()
                    Text("MacHide v1.0.0")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("Developer")
                    Spacer()
                    Text("Khalequzzaman")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("Portfolio")
                    Spacer()
                    if let url = URL(string: "https://sysninja.net/") {
                        Link("https://sysninja.net/", destination: url)
                    }
                }
                HStack {
                    Text("Email")
                    Spacer()
                    if let emailURL = URL(string: "mailto:hello@sysninja.net") {
                        Link("hello@sysninja.net", destination: emailURL)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
