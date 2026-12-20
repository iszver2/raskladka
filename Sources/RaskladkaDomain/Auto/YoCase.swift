import Foundation

/// Перенос регистра с набранного слова на восстановленное.
public enum YoCase {
    /// Переносит регистр с исходного слова на восстановленное: «Еще» + «ещё» → «Ещё», «ЕЩЕ» + «ещё» → «ЕЩЁ».
    /// Длины (в Character) разные → возвращает restored без изменений.
    public static func apply(caseOf original: String, to restored: String) -> String {
        let originalCharacters = Array(original)
        let restoredCharacters = Array(restored)
        guard originalCharacters.count == restoredCharacters.count else {
            return restored
        }

        var result = ""
        for (originalCharacter, restoredCharacter) in zip(originalCharacters, restoredCharacters) {
            if originalCharacter.isUppercase {
                result += String(restoredCharacter).uppercased()
            } else {
                result += String(restoredCharacter).lowercased()
            }
        }
        return result
    }
}
