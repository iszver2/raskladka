import Foundation

/// Почему буфер набора сброшен. Без символов и кодов клавиш.
public enum BufferResetReason: String, Sendable, Equatable, CaseIterable {
    /// Нажатие с Cmd или Ctrl.
    case shortcut
    /// Option+Backspace, стрелки, Enter, Tab, Esc и другие клавиши перемещения.
    case navigation
    case deadKey
    /// Пробел дал не U+0020.
    case unusualSpace
    /// Буква не совпала с запомненной раскладкой, но совпала с другой известной.
    case otherLayout
    /// Буква не совпала ни с одной известной раскладкой.
    case unknownText
    /// Соседние символы слились в один.
    case mergedCharacters
    case mouse
    case appChanged
    case secureInput
    case observationInterrupted
    /// Сброс после операции, остановки, смены настроек или списка раскладок.
    case service

    /// Потеря буквы мимо буфера делает начало текущего слова неизвестным.
    public var losesWordStart: Bool {
        switch self {
        case .otherLayout, .unknownText, .mergedCharacters, .deadKey:
            return true
        case .shortcut, .navigation, .unusualSpace, .mouse, .appChanged, .secureInput,
             .observationInterrupted, .service:
            return false
        }
    }
}
