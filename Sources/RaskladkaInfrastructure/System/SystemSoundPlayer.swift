import AudioToolbox
import Foundation
import RaskladkaApplication

/// Проигрывает звуки macOS по исходу операции: собственные для перевода,
/// системные — для остальных исходов и как запасной вариант.
public final class SystemSoundPlayer: SoundPlayer, @unchecked Sendable {
    private let bundledDirectory: URL?
    private let systemDirectory: URL
    private let lock = NSLock()
    /// Кэш созданных идентификаторов по случаю звука; `0` — создать не удалось.
    private var ids: [SoundCue: SystemSoundID] = [:]

    public init(
        bundledDirectory: URL? = Bundle.main.resourceURL?.appendingPathComponent("Sounds"),
        systemDirectory: URL = URL(fileURLWithPath: "/System/Library/Sounds")
    ) {
        self.bundledDirectory = bundledDirectory
        self.systemDirectory = systemDirectory
    }

    public static func bundledFileName(for cue: SoundCue) -> String? {
        switch cue {
        case .convertedToFirst:
            return "to-first.wav"
        case .convertedToSecond:
            return "to-second.wav"
        case .autoCorrected:
            return "auto.wav"
        case .undone, .refused, .nothing:
            return nil
        }
    }

    public static func fileName(for cue: SoundCue) -> String {
        switch cue {
        case .convertedToFirst:
            return "Tink.aiff"
        case .convertedToSecond:
            return "Bottle.aiff"
        case .undone:
            return "Pop.aiff"
        case .refused:
            return "Funk.aiff"
        case .nothing:
            return "Morse.aiff"
        case .autoCorrected:
            return "Purr.aiff"
        }
    }

    /// Сначала собственный файл из состава приложения, затем системный.
    static func resolveURL(
        for cue: SoundCue,
        bundledDirectory: URL?,
        systemDirectory: URL,
        exists: (URL) -> Bool
    ) -> URL? {
        if let name = bundledFileName(for: cue), let bundledDirectory {
            let bundled = bundledDirectory.appendingPathComponent(name)
            if exists(bundled) {
                return bundled
            }
        }
        let system = systemDirectory.appendingPathComponent(fileName(for: cue))
        if exists(system) {
            return system
        }
        return nil
    }

    public func play(_ cue: SoundCue) {
        lock.lock()
        let id: SystemSoundID
        if let cached = ids[cue] {
            id = cached
        } else {
            guard let url = Self.resolveURL(
                for: cue,
                bundledDirectory: bundledDirectory,
                systemDirectory: systemDirectory,
                exists: { FileManager.default.fileExists(atPath: $0.path) }
            ) else {
                ids[cue] = 0
                lock.unlock()
                return
            }
            var created: SystemSoundID = 0
            let status = AudioServicesCreateSystemSoundID(url as CFURL, &created)
            if status == noErr, created != 0 {
                id = created
                ids[cue] = created
            } else {
                ids[cue] = 0
                lock.unlock()
                return
            }
        }
        lock.unlock()

        guard id != 0 else { return }
        AudioServicesPlaySystemSound(id)
    }

    deinit {
        lock.lock()
        let created = ids.values.filter { $0 != 0 }
        ids.removeAll()
        lock.unlock()
        for id in created {
            AudioServicesDisposeSystemSoundID(id)
        }
    }
}
