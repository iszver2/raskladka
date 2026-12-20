import Foundation

/// Чем закончилась условная запись в буфер обмена.
public enum ClipboardWrite: Equatable, Sendable {
    /// Запись удалась; счётчик после неё.
    case written(changeCount: Int)
    /// Счётчик не совпал с ожидаемым — ничего не меняли.
    case conflict
    /// Запись не удалась; счётчик — текущий, он мог измениться.
    case failed(changeCount: Int)
}
