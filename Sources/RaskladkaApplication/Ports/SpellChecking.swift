import Foundation
import RaskladkaDomain

/// Язык проверки орфографии.
public enum SpellLanguage: String, Sendable, Equatable {
    case russian
    case english

    public static func of(_ script: WordScript) -> SpellLanguage {
        switch script {
        case .cyrillic:
            return .russian
        case .latin:
            return .english
        }
    }
}

/// Проверка орфографии средствами системы (локально, без сети).
public protocol SpellChecking: Sendable {
    /// Считает ли проверка орфографии всю строку верной (все слова в ней).
    func isWord(_ text: String, language: SpellLanguage) -> Bool
    /// Варианты исправления, не больше 10, в порядке проверки орфографии.
    func guesses(_ word: String, language: SpellLanguage) -> [String]
}
