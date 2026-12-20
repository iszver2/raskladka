import Foundation

/// Проверки куска между пробелами по его тексту (п. 1.1 проекта).
public enum TokenGate {
    public static let leadingPunctuation: Set<Character> = [
        "\u{00AB}", "\"", "'", "(", "[", "\u{201E}", "\u{201C}",
    ]
    public static let trailingPunctuation: Set<Character> = [
        ".", ",", "!", "?", ";", ":", "\u{2026}", "\u{00BB}",
        "\"", "'", ")", "]", "\u{201C}", "\u{201D}",
    ]
    public static let maxCoreLength = 30

    /// Ядро куска, если кусок годится: нет цифр, края только из списков пунктуации,
    /// ядро непустое и не длиннее maxCoreLength. Иначе nil.
    public static func core(of token: String) -> TokenCore? {
        guard !token.contains(where: { $0.isNumber }) else { return nil }

        let parsed = TokenCore(token: token)
        guard !parsed.core.isEmpty,
              parsed.core.count <= maxCoreLength,
              parsed.leading.allSatisfy({ leadingPunctuation.contains($0) }),
              parsed.trailing.allSatisfy({ trailingPunctuation.contains($0) }),
              parsed.core.allSatisfy({ $0.isLetter || $0 == "-" })
        else {
            return nil
        }
        return parsed
    }
}
