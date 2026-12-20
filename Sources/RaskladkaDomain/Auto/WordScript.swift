import Foundation

/// Алфавит слова: кириллица или латиница.
public enum WordScript: Sendable, Equatable {
    case cyrillic
    case latin

    /// Алфавит слова: все буквы кириллические (скаляры U+0400…U+04FF) или все латинские ASCII.
    /// Внутри допустим дефис `-`. Пустая строка, другие символы, смесь алфавитов → nil.
    public static func of(_ text: String) -> WordScript? {
        guard !text.isEmpty else { return nil }

        var script: WordScript?
        var hasLetter = false
        var lastWasHyphen = false

        for character in text {
            if character == "-" {
                if !hasLetter || lastWasHyphen { return nil }
                lastWasHyphen = true
                continue
            }

            let scalars = character.unicodeScalars
            guard scalars.count == 1, let scalar = scalars.first else { return nil }
            let value = scalar.value

            let current: WordScript
            if (0x0400...0x04FF).contains(value) {
                current = .cyrillic
            } else if (0x41...0x5A).contains(value) || (0x61...0x7A).contains(value) {
                current = .latin
            } else {
                return nil
            }

            if let script, script != current { return nil }
            script = current
            hasLetter = true
            lastWasHyphen = false
        }

        guard hasLetter, !lastWasHyphen else { return nil }
        return script
    }
}
