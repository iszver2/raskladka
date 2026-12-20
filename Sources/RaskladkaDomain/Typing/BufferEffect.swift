import Foundation

/// Что событие ввода делает с буфером набора (FR-2).
public enum BufferEffect: Sendable, Equatable {
    case append(TypedKey)
    case removeLast
    case reset
    case none
}
