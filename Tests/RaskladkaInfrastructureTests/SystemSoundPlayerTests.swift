import Foundation
import RaskladkaApplication
@testable import RaskladkaInfrastructure
import Testing

@Suite("SystemSoundPlayer")
struct SystemSoundPlayerTests {
    @Test("таблица имён собственных и системных звуков")
    func fileNames() {
        #expect(SystemSoundPlayer.bundledFileName(for: .convertedToFirst) == "to-first.wav")
        #expect(SystemSoundPlayer.bundledFileName(for: .convertedToSecond) == "to-second.wav")
        #expect(SystemSoundPlayer.bundledFileName(for: .autoCorrected) == "auto.wav")
        #expect(SystemSoundPlayer.bundledFileName(for: .undone) == nil)
        #expect(SystemSoundPlayer.bundledFileName(for: .refused) == nil)
        #expect(SystemSoundPlayer.bundledFileName(for: .nothing) == nil)

        #expect(SystemSoundPlayer.fileName(for: .convertedToFirst) == "Tink.aiff")
        #expect(SystemSoundPlayer.fileName(for: .convertedToSecond) == "Bottle.aiff")
        #expect(SystemSoundPlayer.fileName(for: .undone) == "Pop.aiff")
        #expect(SystemSoundPlayer.fileName(for: .refused) == "Funk.aiff")
        #expect(SystemSoundPlayer.fileName(for: .nothing) == "Morse.aiff")
        #expect(SystemSoundPlayer.fileName(for: .autoCorrected) == "Purr.aiff")
        let names = SoundCue.allCases.map { SystemSoundPlayer.fileName(for: $0) }
        #expect(Set(names).count == SoundCue.allCases.count)
    }

    @Test("resolveURL: собственный файл существует — выбран он")
    func resolvePrefersBundled() {
        let bundled = URL(fileURLWithPath: "/app/Contents/Resources/Sounds")
        let system = URL(fileURLWithPath: "/System/Library/Sounds")
        let first = bundled.appendingPathComponent("to-first.wav")
        let second = bundled.appendingPathComponent("to-second.wav")

        #expect(SystemSoundPlayer.resolveURL(
            for: .convertedToFirst,
            bundledDirectory: bundled,
            systemDirectory: system,
            exists: { $0 == first }
        ) == first)
        #expect(SystemSoundPlayer.resolveURL(
            for: .convertedToSecond,
            bundledDirectory: bundled,
            systemDirectory: system,
            exists: { $0 == second }
        ) == second)
    }

    @Test("resolveURL: собственного файла нет — берётся системный")
    func resolveFallsBackToSystem() {
        let bundled = URL(fileURLWithPath: "/app/Contents/Resources/Sounds")
        let system = URL(fileURLWithPath: "/System/Library/Sounds")
        let systemFirst = system.appendingPathComponent("Tink.aiff")
        let systemSecond = system.appendingPathComponent("Bottle.aiff")

        #expect(SystemSoundPlayer.resolveURL(
            for: .convertedToFirst,
            bundledDirectory: bundled,
            systemDirectory: system,
            exists: { $0 == systemFirst }
        ) == systemFirst)
        #expect(SystemSoundPlayer.resolveURL(
            for: .convertedToSecond,
            bundledDirectory: bundled,
            systemDirectory: system,
            exists: { $0 == systemSecond }
        ) == systemSecond)
    }

    @Test("resolveURL: каталога собственных звуков нет — берётся системный")
    func resolveWithoutBundledDirectory() {
        let system = URL(fileURLWithPath: "/System/Library/Sounds")
        let systemFirst = system.appendingPathComponent("Tink.aiff")

        #expect(SystemSoundPlayer.resolveURL(
            for: .convertedToFirst,
            bundledDirectory: nil,
            systemDirectory: system,
            exists: { $0 == systemFirst }
        ) == systemFirst)
    }

    @Test("resolveURL: нет ни одного файла — nil")
    func resolveWithoutAnyFile() {
        let bundled = URL(fileURLWithPath: "/app/Contents/Resources/Sounds")
        let system = URL(fileURLWithPath: "/System/Library/Sounds")

        #expect(SystemSoundPlayer.resolveURL(
            for: .convertedToFirst,
            bundledDirectory: bundled,
            systemDirectory: system,
            exists: { _ in false }
        ) == nil)
    }

    @Test("resolveURL: для отказа собственный каталог не проверяется")
    func resolveRefusedSkipsBundledDirectory() {
        let bundled = URL(fileURLWithPath: "/app/Contents/Resources/Sounds")
        let system = URL(fileURLWithPath: "/System/Library/Sounds")
        let systemFunk = system.appendingPathComponent("Funk.aiff")
        var checked: [URL] = []

        let url = SystemSoundPlayer.resolveURL(
            for: .refused,
            bundledDirectory: bundled,
            systemDirectory: system,
            exists: { candidate in
                checked.append(candidate)
                return candidate == systemFunk
            }
        )

        #expect(url == systemFunk)
        #expect(checked == [systemFunk])
    }

    @Test("отсутствующий файл звука — молча ничего не делает")
    func missingFileIsSilent() throws {
        let directory = try TestFiles.makeTemporaryDirectory()
        defer { TestFiles.remove(directory) }

        let player = SystemSoundPlayer(bundledDirectory: directory, systemDirectory: directory)
        player.play(.convertedToFirst)
        player.play(.convertedToFirst)
    }
}
