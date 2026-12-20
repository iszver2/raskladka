import Foundation

/// Перевод текста между раскладками (FR-4.6).
public struct TextConverter: Equatable, Sendable {
    public init() {}

    /// Идёт по `Character`: если символ есть в исходной раскладке, подставляет текст того же
    /// нажатия в целевой; иначе оставляет символ как есть. Пробельные символы не переводятся.
    public func convert(
        _ text: String,
        from source: KeyboardLayout,
        to target: KeyboardLayout
    ) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for character in text {
            // Составной `Character` не имеет однозначного нажатия: оставляем как есть.
            if character.unicodeScalars.count != 1 {
                result.append(character)
                continue
            }
            if character.isWhitespace || character.isNewline {
                result.append(character)
                continue
            }
            if let stroke = source.stroke(for: character),
               let converted = target.text(for: stroke) {
                result.append(converted)
            } else {
                result.append(character)
            }
        }
        return result
    }
}
