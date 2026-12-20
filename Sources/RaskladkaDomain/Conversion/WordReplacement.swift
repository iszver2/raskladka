import Foundation

/// Что сделать с последним словом и как это отменить (FR-3.4, FR-3.6).
public struct WordReplacement: Equatable, Sendable {
    /// Место слова в буфере набора.
    public let range: Range<Int>
    /// Что было: ключи с исходными раскладками.
    public let oldKeys: [TypedKey]
    /// Что станет.
    public let newKeys: [TypedKey]
    /// На какую раскладку переключить систему.
    public let targetLayout: LayoutID

    /// Создаёт запись только при согласованных длинах: одно нажатие — один `Character`
    /// и один Backspace с обеих сторон. Иначе замена опасна, и её нужно отклонить.
    public init?(
        range: Range<Int>,
        oldKeys: [TypedKey],
        newKeys: [TypedKey],
        targetLayout: LayoutID
    ) {
        let oldText = oldKeys.map(\.text).joined()
        let newText = newKeys.map(\.text).joined()
        guard !oldKeys.isEmpty,
              oldKeys.count == newKeys.count,
              range.count == oldKeys.count,
              oldText.count == oldKeys.count,
              newText.count == newKeys.count
        else {
            return nil
        }
        self.init(
            uncheckedRange: range,
            oldKeys: oldKeys,
            newKeys: newKeys,
            targetLayout: targetLayout
        )
    }

    /// Проверки не повторяются: используются проверенные при создании массивы.
    private init(
        uncheckedRange range: Range<Int>,
        oldKeys: [TypedKey],
        newKeys: [TypedKey],
        targetLayout: LayoutID
    ) {
        self.range = range
        self.oldKeys = oldKeys
        self.newKeys = newKeys
        self.targetLayout = targetLayout
    }

    /// Сколько символов убрать перед курсором.
    public var deleteCount: Int {
        oldKeys.count
    }

    /// Что сейчас должно стоять перед курсором.
    public var expectedText: String {
        oldKeys.map(\.text).joined()
    }

    /// Что будет напечатано после удаления.
    public var insertText: String {
        newKeys.map(\.text).joined()
    }

    /// Сегмент для `TypingBuffer.replace`: текущие ключи слова.
    public var oldSegment: WordSegment {
        WordSegment(range: range, keys: oldKeys)
    }

    /// Сегмент для `TypingBuffer.replace`: новые ключи слова.
    public var newSegment: WordSegment {
        WordSegment(range: range, keys: newKeys)
    }

    /// Обратная замена: ключи меняются местами, цель — указанная раскладка (FR-3.6).
    public func undo(restoring layout: LayoutID) -> WordReplacement {
        WordReplacement(
            uncheckedRange: range,
            oldKeys: newKeys,
            newKeys: oldKeys,
            targetLayout: layout
        )
    }
}

// Диагностика не должна раскрывать исходный и переведённый текст.
extension WordReplacement: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        "WordReplacement(keys: \(deleteCount), target: \(targetLayout.rawValue))"
    }

    public var debugDescription: String {
        description
    }
}
