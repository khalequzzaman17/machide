import Foundation

/// Portable configuration profile containing settings, protected directories, and folder rules.
public struct MacHideProfile: Codable, Equatable, Sendable {
    public let version: Int
    public let exportedAt: Date
    public let settings: AppSettings
    public let folderRules: [FolderVisibilityRule]

    public init(
        version: Int = 1,
        exportedAt: Date = Date(),
        settings: AppSettings,
        folderRules: [FolderVisibilityRule]
    ) {
        self.version = version
        self.exportedAt = exportedAt
        self.settings = settings
        self.folderRules = folderRules
    }
}

/// Handles exporting/importing MacHide profiles and exporting activity logs as JSON or CSV.
public struct ExportImportService: Sendable {
    public init() {}

    public func exportProfile(_ profile: MacHideProfile, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(profile)
        try data.write(to: url, options: .atomic)
    }

    public func importProfile(from url: URL) throws -> MacHideProfile {
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(MacHideProfile.self, from: data)
    }

    public func exportActivityHistoryAsJSON(_ records: [ActivityRecord], to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(records)
        try data.write(to: url, options: .atomic)
    }

    public func exportActivityHistoryAsCSV(_ records: [ActivityRecord], to url: URL) throws {
        let iso = ISO8601DateFormatter()
        var lines = ["Timestamp,Operation,Outcome,Summary,Targets,Errors,Undone"]
        for record in records {
            let row = [
                iso.string(from: record.timestamp),
                record.operationType.rawValue,
                record.outcome.rawValue,
                record.summary,
                record.targetPaths.joined(separator: "; "),
                record.errorDetails.joined(separator: "; "),
                record.isUndone ? "Yes" : "No"
            ]
            .map { escapeCSV($0) }
            .joined(separator: ",")
            lines.append(row)
        }
        let csv = lines.joined(separator: "\n") + "\n"
        try csv.write(to: url, atomically: true, encoding: .utf8)
    }

    private func escapeCSV(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }
}
