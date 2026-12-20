import Foundation
import RaskladkaApplication

/// Ресурсы автоисправлений: проверка орфографии, словарь ёфикации и список
/// слов, которые не ёфицируются перед точкой. Тяжёлое грузится лениво в фоне.
public final class AutoResources: @unchecked Sendable {
    public let spell: SystemSpellChecker

    private let resourceDirectory: URL?
    private let skipBeforeDotStorage: Set<String>
    private let shortWordsStorage: Set<String>
    private let queue = DispatchQueue(
        label: "\(AppIdentity.bundleID).auto.resources",
        qos: .utility
    )
    private let lock = NSLock()
    // Ниже — состояние под `lock`.
    private var loadedYo: YoLookup?
    private var yoLoadStarted = false
    private var warmUpStarted = false

    public init(resourceDirectory: URL? = nil) {
        self.resourceDirectory = resourceDirectory
        self.spell = SystemSpellChecker()
        if let url = Self.locate("skip-before-dot.txt", in: resourceDirectory) {
            self.skipBeforeDotStorage = YoResources.loadSkipBeforeDot(url: url)
        } else {
            self.skipBeforeDotStorage = []
        }
        if let url = Self.locate("short-words.txt", in: resourceDirectory) {
            self.shortWordsStorage = YoResources.loadWordList(url: url)
        } else {
            self.shortWordsStorage = []
        }
    }

    public var skipBeforeDot: Set<String> {
        skipBeforeDotStorage
    }

    public var shortWords: Set<String> {
        shortWordsStorage
    }

    /// `nil`, пока словарь не загружен или не найден.
    public func yoLookup() -> YoLookup? {
        lock.lock()
        defer { lock.unlock() }
        return loadedYo
    }

    public func prepare(for settings: Settings) {
        let needYo = settings.autoYo
        let needSpell = settings.autoFixTypos || settings.autoSwitchLayout
        guard needYo || needSpell else { return }

        lock.lock()
        let startYo = needYo && !yoLoadStarted
        if startYo {
            yoLoadStarted = true
        }
        let startWarmUp = needSpell && !warmUpStarted
        if startWarmUp {
            warmUpStarted = true
        }
        lock.unlock()

        if startYo {
            queue.async { [self] in
                loadYo()
            }
        }
        if startWarmUp {
            queue.async { [self] in
                spell.warmUp()
            }
        }
    }

    private func loadYo() {
        guard let url = Self.locate("safe.txt", in: resourceDirectory),
              let dictionary = EyoDictionary(contentsOf: url)
        else {
            return
        }
        lock.lock()
        loadedYo = dictionary
        lock.unlock()
    }

    private static func locate(_ name: String, in directory: URL?) -> URL? {
        guard let directory else {
            return YoResources.locate(name)
        }
        let fileManager = FileManager.default
        let direct = directory.appendingPathComponent(name)
        if fileManager.fileExists(atPath: direct.path) {
            return direct
        }
        for folder in ["Yo", "Auto"] {
            let nested = directory
                .appendingPathComponent(folder, isDirectory: true)
                .appendingPathComponent(name)
            if fileManager.fileExists(atPath: nested.path) {
                return nested
            }
        }
        return nil
    }
}
