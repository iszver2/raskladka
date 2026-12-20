import Foundation

/// Монотонное время в миллисекундах: для сроков, которые не зависят от календаря.
public protocol Clock: Sendable {
    func nowMs() -> UInt64
}
