import Foundation

/// Определение исходной раскладки текста для перевода выделения (FR-4.5).
public struct SourceLayoutDetector: Equatable, Sendable {
    public init() {}

    /// Собственные символы раскладки — те, что есть на уровнях без Option только у неё.
    /// Чьих собственных символов в тексте больше, та раскладка и исходная; при равенстве
    /// (в том числе нулевом) — текущая, если она в паре, иначе первая раскладка пары.
    public func detect(text: String, pair: LayoutPair, current: LayoutID?) -> KeyboardLayout {
        let firstOwn = pair.first.ownCharacters.subtracting(pair.second.ownCharacters)
        let secondOwn = pair.second.ownCharacters.subtracting(pair.first.ownCharacters)

        var firstCount = 0
        var secondCount = 0
        for character in text {
            // Составной `Character` не относится однозначно ни к одной раскладке.
            guard character.unicodeScalars.count == 1 else { continue }
            if firstOwn.contains(character) {
                firstCount += 1
            }
            if secondOwn.contains(character) {
                secondCount += 1
            }
        }

        if firstCount > secondCount {
            return pair.first
        }
        if secondCount > firstCount {
            return pair.second
        }
        if let current, let layout = pair.layout(current) {
            return layout
        }
        return pair.first
    }
}
