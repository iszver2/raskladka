import Foundation
import RaskladkaApplication

/// Настройки в JSON-файле. Испорченный файл не роняет программу и не перезаписывается.
public struct JSONSettingsStore: Sendable {
    public let url: URL

    public init(url: URL = JSONSettingsStore.defaultURL()) {
        self.url = url
    }

    public static func defaultURL() -> URL {
        RaskladkaPaths.applicationSupport().appendingPathComponent("settings.json")
    }

    public func load() -> (settings: Settings, issues: [SettingsIssue], fileStatus: FileStatus) {
        let validator = SettingsValidator()

        guard FileManager.default.fileExists(atPath: url.path) else {
            let result = validator.validate(Settings())
            return (result.settings, result.issues, .missing)
        }

        guard let data = try? Data(contentsOf: url),
              let decoded = Settings.decode(from: data)
        else {
            let result = validator.validate(Settings())
            return (result.settings, result.issues, .corrupted)
        }

        let result = validator.validate(decoded)
        return (result.settings, result.issues, .ok)
    }

    public func save(_ settings: Settings) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try settings.encoded().write(to: url, options: .atomic)
    }
}
