import Foundation

/// Замечание к настройкам: значение было исправлено.
public enum SettingsIssue: Equatable, Sendable {
    /// Недопустимая клавиша исправления — заменена клавишей по умолчанию.
    case invalidHotkey
    /// Caps Lock переназначается только при клавише F18 — настройка выключена.
    case capsLockNeedsF18
    /// Предел прямой печати прижат к допустимому диапазону.
    case directTypingLimitClamped
    /// Ручная пара не из двух разных раскладок — сброшена.
    case invalidManualPair
}
