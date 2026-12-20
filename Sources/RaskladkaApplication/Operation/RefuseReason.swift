import Foundation

/// Почему программа отказалась переводить выделение.
public enum RefuseReason: Equatable, Sendable {
    case disabledForApp
    case notEditable
    /// Нельзя подтвердить, что поле редактируемое, а в настройках это не разрешено.
    case unverifiedField
    /// Буфер обмена изменился между нашими шагами — там уже чужое содержимое.
    case clipboardChanged
    case clipboardUnavailable
    case unsafeClipboardText
    case tooLongForTyping
}
