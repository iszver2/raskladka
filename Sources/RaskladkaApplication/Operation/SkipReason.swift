import Foundation

/// Почему операция не началась.
public enum SkipReason: Equatable, Sendable {
    case secureInput
    case noLayoutPair
    case modifiersHeld
    case cancelled
}
