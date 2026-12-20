import Foundation

/// Перевод последнего набранного слова по известным нажатиям (FR-3.3, FR-3.4).
public struct TypedWordConversion: Equatable, Sendable {
    public init() {}

    /// `nil`, если сегмент пуст или состоит из одних пробелов.
    public func replacement(for segment: WordSegment, pair: LayoutPair) -> WordReplacement? {
        guard let sourceID = sourceLayout(of: segment) else { return nil }

        let target = pair.other(than: sourceID)
        let newKeys = segment.keys.map { key -> TypedKey in
            if key.isSpace {
                return TypedKey(stroke: key.stroke, text: " ", layout: target.id)
            }
            if key.origin == .literal {
                // Текст не подтверждён таблицей — он остаётся собой и не переводится (FR-3.4).
                return TypedKey(
                    stroke: key.stroke,
                    text: key.text,
                    layout: target.id,
                    origin: .literal
                )
            }
            let text: String
            if let candidate = target.text(for: key.stroke), TypedText.isSingleVisibleScalar(candidate) {
                text = candidate
            } else {
                // Нажатие не даёт символа в целевой раскладке — печатается исходный (FR-3.4).
                text = key.text
            }
            return TypedKey(stroke: key.stroke, text: text, layout: target.id)
        }

        return WordReplacement(
            range: segment.range,
            oldKeys: segment.keys,
            newKeys: newKeys,
            targetLayout: target.id
        )
    }

    /// Раскладка последней непробельной клавиши (FR-3.3); `nil` — непробельных клавиш нет.
    public func sourceLayout(of segment: WordSegment) -> LayoutID? {
        for key in segment.keys.reversed() where !key.isSpace {
            return key.layout
        }
        return nil
    }
}
