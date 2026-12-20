import Foundation

/// Почему автоисправление не выполнено.
public enum AutoSkipReason: Equatable, Sendable {
    case cancelled
    case secureInput
    case appChanged
    case modifiersHeld
    case selectionPresent
    case textMismatch
    case unverified
}
