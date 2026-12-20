import Foundation
import RaskladkaApplication
import RaskladkaInfrastructure
import Testing

@Test("И-6: файл настроек — отсутствует, испорчен, запись и чтение")
func settingsStore() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    let url = directory.appendingPathComponent("settings.json")
    let store = JSONSettingsStore(url: url)

    let missing = store.load()
    #expect(missing.fileStatus == .missing)
    #expect(missing.settings == Settings())
    #expect(missing.issues.isEmpty)

    var custom = Settings()
    custom.directTypingLimit = 100
    custom.enabled = false
    try store.save(custom)

    let loaded = store.load()
    #expect(loaded.fileStatus == .ok)
    #expect(loaded.settings == custom)
    #expect(loaded.issues.isEmpty)

    try Data("не json".utf8).write(to: url)
    let corrupted = store.load()
    #expect(corrupted.fileStatus == .corrupted)
    #expect(corrupted.settings == Settings())
    let raw = try String(contentsOf: url, encoding: .utf8)
    #expect(raw == "не json")
}

@Test("И-6: настройки проходят проверку")
func settingsStoreValidates() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    let url = directory.appendingPathComponent("settings.json")
    try Data(#"{"directTypingLimit":999999}"#.utf8).write(to: url)

    let loaded = JSONSettingsStore(url: url).load()
    #expect(loaded.fileStatus == .ok)
    #expect(loaded.settings.directTypingLimit == 300)
    #expect(loaded.issues.contains(.directTypingLimitClamped))
}
