import Foundation
import RaskladkaDomain

extension AutoCorrectionAdvisor: AutoAdvising {}

/// Советчик автоисправлений: чистая оценка набранного куска (п. 2–5 проекта).
public final class AutoCorrectionAdvisor: @unchecked Sendable {
    private let spell: SpellChecking
    private let yo: @Sendable () -> YoLookup?
    private let skipBeforeDot: Set<String>
    private let shortWords: Set<String>
    private let exceptions: SessionExceptions

    public init(
        spell: SpellChecking,
        yo: @escaping @Sendable () -> YoLookup?,
        skipBeforeDot: Set<String>,
        shortWords: Set<String>,
        exceptions: SessionExceptions
    ) {
        self.spell = spell
        self.yo = yo
        self.skipBeforeDot = Set(skipBeforeDot.map { $0.lowercased() })
        self.shortWords = Set(shortWords.map { $0.lowercased() })
        self.exceptions = exceptions
    }

    public func advise(_ query: AutoQuery) -> AutoDecision? {
        let segment = query.segment
        guard let tailKey = segment.keys.last, tailKey.isSpace else { return nil }
        let wordKeys = Array(segment.keys.dropLast())
        guard (1...40).contains(wordKeys.count) else { return nil }
        guard !wordKeys.contains(where: \.isSpace) else { return nil }
        guard let firstKey = wordKeys.first else { return nil }

        let layoutID = firstKey.layout
        guard query.pair.contains(layoutID) else { return nil }
        guard segment.keys.allSatisfy({ $0.origin == .verified && $0.layout == layoutID }) else {
            return nil
        }

        let tail = tailKey.text
        let token = wordKeys.map(\.text).joined()

        // 1. Автопереключение.
        if query.settings.autoSwitchLayout,
           let replacement = TypedWordConversion().replacement(for: segment, pair: query.pair),
           replacement.insertText.hasSuffix(tail) {
            let convertedToken = String(replacement.insertText.dropLast(tail.count))
            if let gate = TokenGate.core(of: convertedToken) {
                let convertedCore = gate.core
                let typedCore = TokenCore(token: token).core
                let normalizedTyped = typedCore.lowercased()
                if !exceptions.contains(normalizedTyped),
                   let convertedScript = WordScript.of(convertedCore) {
                    let convertedLanguage = SpellLanguage.of(convertedScript)
                    let typedLanguage: SpellLanguage =
                        convertedLanguage == .russian ? .english : .russian
                    let typedIsWord = spell.isWord(typedCore, language: typedLanguage)
                    let convertedIsWord = spell.isWord(convertedCore, language: convertedLanguage)
                    if AutoSwitchRule.shouldSwitch(
                        typedCore: typedCore,
                        convertedCore: convertedCore,
                        typedIsWord: typedIsWord,
                        convertedIsWord: convertedIsWord,
                        convertedIsCommonShort: shortWords.contains(convertedCore.lowercased())
                    ) {
                        return .switchLayout(replacement, originalCore: normalizedTyped)
                    }
                }
            }
        }

        // 2. Проверки куска по его собственному тексту.
        guard let gate = TokenGate.core(of: token) else { return nil }
        let core = gate.core
        guard let script = WordScript.of(core) else { return nil }
        guard !core.contains("-") else { return nil }
        let originalCore = core.lowercased()
        guard !exceptions.contains(originalCore) else { return nil }

        let language = SpellLanguage.of(script)

        // 3. Опечатка.
        if query.settings.autoFixTypos,
           !spell.isWord(core, language: language),
           let fixed = TypoRule.choose(
               word: core,
               candidates: spell.guesses(core, language: language)
           ),
           spell.isWord(fixed, language: language),
           let correction = TextCorrection(
               expectedText: token + tail,
               insertText: gate.rebuilt(withCore: fixed) + tail,
               switchTo: nil,
               restoreLayout: nil,
               kinds: [.typo]
           ) {
            return .text(correction, kind: .typo, originalCore: originalCore)
        }

        // 4. Ёфикация.
        if query.settings.autoYo, script == .cyrillic {
            if gate.trailing.first == ".", skipBeforeDot.contains(originalCore) {
                return nil
            }
            if let lookup = yo(),
               let restored = lookup.restore(core),
               let correction = TextCorrection(
                   expectedText: token + tail,
                   insertText: gate.rebuilt(withCore: restored) + tail,
                   switchTo: nil,
                   restoreLayout: nil,
                   kinds: [.yo]
               ) {
                return .text(correction, kind: .yo, originalCore: originalCore)
            }
        }

        return nil
    }
}
