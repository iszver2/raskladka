import Foundation

/// Последнее слово в буфере: само слово и хвостовые пробелы (FR-3.1).
public struct WordSegment: Sendable, Equatable {
    /// Индексы в `TypingBuffer.keys`.
    public let range: Range<Int>
    public let keys: [TypedKey]

    public init(range: Range<Int>, keys: [TypedKey]) {
        self.range = range
        self.keys = keys
    }

    /// Текст сегмента: одно нажатие — всегда один символ.
    public var text: String {
        keys.map(\.text).joined()
    }

    /// Склейка текстов не уменьшила число графем: одно нажатие действительно одно.
    public var isGraphemeSafe: Bool {
        text.count == keys.count
    }
}

extension WordSegment: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        "WordSegment(keys: \(keys.count))"
    }

    public var debugDescription: String {
        description
    }
}
