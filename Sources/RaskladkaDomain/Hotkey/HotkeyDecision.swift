import Foundation

/// Что делать с событием, увидевшим клавишу исправления.
public enum HotkeyDecision: Sendable, Equatable {
    /// Запустить перевод.
    case trigger
    /// Не пропускать событие в активную программу.
    case swallow
    /// Пропустить событие как обычное.
    case pass
}
