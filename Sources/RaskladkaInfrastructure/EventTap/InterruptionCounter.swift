import Foundation

/// Сколько раз перехват отключался за последние 60 секунд.
public struct InterruptionCounter: Sendable {
    private static let windowMs: UInt64 = 60_000
    private var times: [UInt64] = []

    public init() {}

    /// Записывает отключение и возвращает число отключений в скользящем окне,
    /// включая текущее.
    public mutating func record(atMs: UInt64) -> Int {
        times.removeAll { $0 <= atMs && atMs - $0 >= Self.windowMs }
        times.append(atMs)
        return times.count
    }
}
