import Foundation

/// Persists `AppSettings` to `UserDefaults`.
public final class SettingsStore: @unchecked Sendable {
    private let userDefaults: UserDefaults
    private let key = "com.machide.appSettings"

    public init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    public func load() -> AppSettings {
        guard let data = userDefaults.data(forKey: key),
              var decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return .default
        }
        decoded.maxHistoryEntries = min(max(decoded.maxHistoryEntries, 10), 5000)
        return decoded
    }

    public func save(_ settings: AppSettings) {
        var sanitized = settings
        sanitized.maxHistoryEntries = min(max(sanitized.maxHistoryEntries, 10), 5000)
        if let data = try? JSONEncoder().encode(sanitized) {
            userDefaults.set(data, forKey: key)
        }
    }
}
