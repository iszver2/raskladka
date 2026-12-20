import Foundation

/// Чтение контекста ввода через Accessibility API.
public protocol FocusedTextReader: Sendable {
    func readSelection() -> SelectionRead
    func textBeforeCaret(length: Int) -> CaretRead
    func selectBeforeCaret(length: Int) -> Bool
    /// Роль элемента в фокусе; `nil` — элемента нет или роль не прочиталась.
    func focusedRole() -> String?
}
