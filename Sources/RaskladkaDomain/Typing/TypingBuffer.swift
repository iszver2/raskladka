import Foundation

/// Буфер набора: последние нажатия, давшие текст. Инварианты — длина не больше `capacity`,
/// в буфере только клавиши с текстом.
public struct TypingBuffer: Sendable, Equatable {
    public private(set) var keys: [TypedKey]
    /// Растёт при каждом изменении содержимого.
    public private(set) var revision: UInt64
    /// Переполнение вытеснило начало буфера: начало текущего слова могло быть потеряно.
    public private(set) var hasUnknownPrefix: Bool

    private let capacity: Int

    public init(capacity: Int = 512) {
        self.capacity = max(1, capacity)
        self.keys = []
        self.revision = 0
        self.hasUnknownPrefix = false
    }

    public var isEmpty: Bool {
        keys.isEmpty
    }

    public mutating func append(_ key: TypedKey) {
        if let last = keys.last, (last.text + key.text).count != 2 {
            // Соседние тексты слились в одну графему: в редакторе один Backspace
            // уберёт оба нажатия, и буфер перестаёт соответствовать экрану.
            reset()
            return
        }
        keys.append(key)
        let overflow = keys.count - capacity
        if overflow > 0 {
            keys.removeFirst(overflow)
            hasUnknownPrefix = true
        }
        revision &+= 1
    }

    public mutating func removeLast() {
        guard !keys.isEmpty else { return }
        keys.removeLast()
        revision &+= 1
    }

    public mutating func reset() {
        guard !keys.isEmpty || hasUnknownPrefix else { return }
        keys.removeAll()
        hasUnknownPrefix = false
        revision &+= 1
    }

    /// Неизвестно начало именно того слова, которое сейчас набирается: начало буфера
    /// потеряно и после потери не было пробела. После пробела следующее слово начинается
    /// с известной границы, хотя сам `hasUnknownPrefix` остаётся поднятым.
    public var currentWordStartUnknown: Bool {
        hasUnknownPrefix && !keys.contains(where: \.isSpace)
    }

    /// Буква ушла в программу мимо буфера: начало текущего слова больше неизвестно.
    /// Содержимое не меняется, растёт ревизия.
    public mutating func markUnknownPrefix() {
        hasUnknownPrefix = true
        revision &+= 1
    }

    public mutating func apply(_ effect: BufferEffect) {
        switch effect {
        case .append(let key):
            append(key)
        case .removeLast:
            removeLast()
        case .reset:
            reset()
        case .none:
            break
        }
    }

    /// Заменяет ключи сегмента (FR-3.6): единственный способ переписать ключи.
    /// Проверяет ревизию, границы, длину и совпадение текущих ключей. Возвращает `false`,
    /// если замену сделать нельзя; в этом случае буфер не меняется.
    @discardableResult
    public mutating func replace(
        _ segment: WordSegment,
        with newKeys: [TypedKey],
        ifRevision expected: UInt64
    ) -> Bool {
        guard revision == expected,
              !segment.keys.isEmpty,
              segment.range.lowerBound >= 0,
              segment.range.upperBound == keys.count,
              newKeys.count == segment.range.count,
              Array(keys[segment.range]) == segment.keys
        else {
            return false
        }
        keys.replaceSubrange(segment.range, with: newKeys)
        revision &+= 1
        return true
    }

    /// Последнее слово с хвостовыми пробелами (FR-3.1); `nil`, если буфер пуст, в нём одни
    /// пробелы или начало слова вытеснено переполнением (FR-2.6).
    public func lastWord() -> WordSegment? {
        var wordEnd = keys.count
        while wordEnd > 0, keys[wordEnd - 1].isSpace {
            wordEnd -= 1
        }
        guard wordEnd > 0 else { return nil }

        var wordStart = wordEnd
        while wordStart > 0, !keys[wordStart - 1].isSpace {
            wordStart -= 1
        }
        if wordStart == 0, hasUnknownPrefix {
            return nil
        }

        let range = wordStart..<keys.count
        return WordSegment(range: range, keys: Array(keys[range]))
    }
}

extension TypingBuffer: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        "TypingBuffer(keys: \(keys.count), revision: \(revision))"
    }

    public var debugDescription: String {
        description
    }
}
