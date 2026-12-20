import Foundation

/// Очередь советчика: одна работа выполняется, не больше одной ждёт —
/// новая вытесняет ждущую.
public protocol LatestOnlyScheduling: Sendable {
    func submitLatest(_ work: @escaping @Sendable () -> Void)
}
