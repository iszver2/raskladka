import AppKit
import Foundation
import RaskladkaApplication

/// Проверка орфографии средствами macOS (`NSSpellChecker`, локально).
/// `@unchecked Sendable`: все вызовы к `NSSpellChecker` идут под одним замком.
public final class SystemSpellChecker: SpellChecking, @unchecked Sendable {
    // Ниже — состояние под `lock`; `NSSpellChecker` создаётся при первом обращении.
    private var state: (checker: NSSpellChecker, tag: Int)?
    private let lock = NSLock()

    public init() {}

    public func isWord(_ text: String, language: SpellLanguage) -> Bool {
        guard !text.isEmpty else { return false }
        lock.lock()
        defer { lock.unlock() }
        let current = spellState()
        let range = current.checker.checkSpelling(
            of: text,
            startingAt: 0,
            language: languageCode(language),
            wrap: false,
            inSpellDocumentWithTag: current.tag,
            wordCount: nil
        )
        return range.location == NSNotFound
    }

    public func guesses(_ word: String, language: SpellLanguage) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        let current = spellState()
        let range = NSRange(location: 0, length: (word as NSString).length)
        let result = current.checker.guesses(
            forWordRange: range,
            in: word,
            language: languageCode(language),
            inSpellDocumentWithTag: current.tag
        ) ?? []
        return Array(result.prefix(10))
    }

    /// Первый вызов `NSSpellChecker` занимает ~270 мс — прогреваем на обоих языках.
    public func warmUp() {
        _ = isWord("привет", language: .russian)
        _ = isWord("hello", language: .english)
    }

    /// Вызывается только под `lock`.
    private func spellState() -> (checker: NSSpellChecker, tag: Int) {
        if let state {
            return state
        }
        let created = (
            checker: NSSpellChecker.shared,
            tag: NSSpellChecker.uniqueSpellDocumentTag()
        )
        state = created
        return created
    }

    private func languageCode(_ language: SpellLanguage) -> String {
        switch language {
        case .russian:
            return "ru"
        case .english:
            return "en"
        }
    }
}
