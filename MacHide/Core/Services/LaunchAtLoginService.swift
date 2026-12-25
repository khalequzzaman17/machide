import Foundation
import ServiceManagement

/// Manages Launch at Login using macOS 13+ `SMAppService.mainApp`.
public struct LaunchAtLoginService: Sendable {
    public init() {}

    public var isAvailableInCurrentContext: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    public func isEnabled() -> Bool {
        guard isAvailableInCurrentContext else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    public func setEnabled(_ enabled: Bool) throws {
        guard isAvailableInCurrentContext else { return }
        if enabled {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        }
    }
}
