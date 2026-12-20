import Foundation

/// Допустим ли текст нажатия для буфера набора (FR-2.2).
public enum TypedText {
    /// Ровно один `Character` из одного видимого скаляра Unicode. Одно такое нажатие
    /// равно одному Backspace. Прилипающие к соседям скаляры (комбинируемые знаки,
    /// модификаторы эмодзи, региональные индикаторы, U+200D) недопустимы: сами по себе
    /// они не дают отдельного символа на экране.
    ///
    /// Область частного использования U+F700…U+F8FF здесь разрешена: её допустимость
    /// зависит от подтверждения таблицей раскладки, это решает `BufferPolicy`.
    public static func isSingleVisibleScalar(_ text: String) -> Bool {
        guard text.count == 1,
              let character = text.first,
              character.unicodeScalars.count == 1,
              let scalar = character.unicodeScalars.first
        else {
            return false
        }

        let value = scalar.value
        if value < 0x20
            || value == 0x7F
            || (0x80...0x9F).contains(value)
            || value == 0x2028
            || value == 0x2029
        {
            return false
        }

        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark, .format, .surrogate, .unassigned:
            return false
        default:
            break
        }

        if scalar.properties.isVariationSelector || scalar.properties.isEmojiModifier {
            return false
        }
        if (0x1F1E6...0x1F1FF).contains(value) || value == 0x200D {
            return false
        }

        return true
    }
}
