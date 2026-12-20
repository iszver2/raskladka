import Foundation

/// Замена текста перед курсором, у которой длина может измениться.
public struct TextCorrection: Sendable, Equatable {
    /// Что сейчас стоит перед курсором (кусок с пробелом).
    public let expectedText: String
    /// Что напечатать вместо него.
    public let insertText: String
    /// На какую раскладку переключить систему (nil — не трогать).
    public let switchTo: LayoutID?
    /// Раскладка для отмены.
    public let restoreLayout: LayoutID?
    public let kinds: Set<AutoKind>

    public static let maxLength = 41

    public init?(
        expectedText: String,
        insertText: String,
        switchTo: LayoutID?,
        restoreLayout: LayoutID?,
        kinds: Set<AutoKind>
    ) {
        guard !expectedText.isEmpty,
              !insertText.isEmpty,
              expectedText != insertText,
              expectedText.count <= TextCorrection.maxLength,
              insertText.count <= TextCorrection.maxLength,
              !kinds.isEmpty
        else {
            return nil
        }
        self.init(
            uncheckedExpectedText: expectedText,
            insertText: insertText,
            switchTo: switchTo,
            restoreLayout: restoreLayout,
            kinds: kinds
        )
    }

    private init(
        uncheckedExpectedText expectedText: String,
        insertText: String,
        switchTo: LayoutID?,
        restoreLayout: LayoutID?,
        kinds: Set<AutoKind>
    ) {
        self.expectedText = expectedText
        self.insertText = insertText
        self.switchTo = switchTo
        self.restoreLayout = restoreLayout
        self.kinds = kinds
    }

    /// Сколько символов убрать перед курсором.
    public var deleteCount: Int {
        expectedText.count
    }

    /// Обратная замена: тексты меняются местами, `switchTo` ↔ `restoreLayout`.
    public var inverse: TextCorrection {
        TextCorrection(
            uncheckedExpectedText: insertText,
            insertText: expectedText,
            switchTo: restoreLayout,
            restoreLayout: switchTo,
            kinds: kinds
        )
    }
}

// Диагностика не должна раскрывать исходный и вставленный текст.
extension TextCorrection: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        let kindNames = kinds.map(\.rawValue).sorted().joined(separator: ",")
        return "TextCorrection(delete: \(expectedText.count), insert: \(insertText.count), kinds: \(kindNames))"
    }

    public var debugDescription: String {
        description
    }
}
