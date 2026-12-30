import Foundation

public final class PersistenceStore {
    public let baseDirectory: URL

    public var studyDataURL: URL {
        baseDirectory.appendingPathComponent("study-data.json", isDirectory: false)
    }

    public var dailySettingsURL: URL {
        baseDirectory.appendingPathComponent("daily-settings.json", isDirectory: false)
    }

    public var backupsDirectoryURL: URL {
        baseDirectory.appendingPathComponent("backups", isDirectory: true)
    }

    private let fileManager: FileManager
    private let maxDailyBackups = 7

    public init(baseDirectory: URL? = nil) {
        self.fileManager = FileManager.default
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else if let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            self.baseDirectory = appSupport.appendingPathComponent("CatchMoon", isDirectory: true)
        } else {
            self.baseDirectory = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Application Support", isDirectory: true)
                .appendingPathComponent("CatchMoon", isDirectory: true)
        }
    }

    public func loadRawStudyData() -> String? {
        guard fileManager.fileExists(atPath: studyDataURL.path) else {
            return nil
        }
        return try? String(contentsOf: studyDataURL, encoding: .utf8)
    }

    public func saveRawStudyData(_ rawJSON: String) throws {
        try ensureDirectoryExists(baseDirectory)
        guard let data = rawJSON.data(using: .utf8) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        try data.write(to: studyDataURL, options: [.atomic])
        createRollingDailyBackupIfNeeded(rawJSON: rawJSON, today: StudyDateUtils.dayKey())
    }

    public func removeStudyData() throws {
        guard fileManager.fileExists(atPath: studyDataURL.path) else {
            return
        }
        try fileManager.removeItem(at: studyDataURL)
    }

    public func loadStudyData() -> StudyData? {
        guard let raw = loadRawStudyData(), let data = raw.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(StudyData.self, from: data)
    }

    public func loadDailySettings() -> DailySettings {
        guard fileManager.fileExists(atPath: dailySettingsURL.path),
              let data = try? Data(contentsOf: dailySettingsURL),
              let settings = try? JSONDecoder().decode(DailySettings.self, from: data) else {
            return DailySettings()
        }
        return settings
    }

    public func saveDailyTime(_ time: String) throws {
        var settings = loadDailySettings()
        settings.time = time
        try saveDailySettings(settings)
    }

    public func saveDailyShownDate(_ date: String) throws {
        var settings = loadDailySettings()
        settings.shownDate = date
        try saveDailySettings(settings)
    }

    public func createRollingDailyBackupIfNeeded(rawJSON: String, today: String) {
        guard let data = rawJSON.data(using: .utf8) else { return }
        do {
            try ensureDirectoryExists(backupsDirectoryURL)
            let backupFileURL = backupsDirectoryURL.appendingPathComponent("CatchMoon-\(today).json", isDirectory: false)
            if let existing = try? Data(contentsOf: backupFileURL), existing == data {
                pruneOldBackups()
                return
            }
            try data.write(to: backupFileURL, options: [.atomic])
            pruneOldBackups()
        } catch {
            // Rolling backups are best-effort and must never interrupt primary study saves.
        }
    }

    private func saveDailySettings(_ settings: DailySettings) throws {
        try ensureDirectoryExists(baseDirectory)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(settings)
        try data.write(to: dailySettingsURL, options: [.atomic])
    }

    private func ensureDirectoryExists(_ url: URL) throws {
        if !fileManager.fileExists(atPath: url.path) {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    private func pruneOldBackups() {
        guard let contents = try? fileManager.contentsOfDirectory(
            at: backupsDirectoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let dailyBackups = contents
            .filter { url in
                let name = url.lastPathComponent
                return name.hasPrefix("CatchMoon-") && name.hasSuffix(".json")
            }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }

        guard dailyBackups.count > maxDailyBackups else { return }
        for obsoleteURL in dailyBackups.dropFirst(maxDailyBackups) {
            try? fileManager.removeItem(at: obsoleteURL)
        }
    }
}
