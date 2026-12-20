import Foundation

/// Одноразовый таймер, не зависящий от очереди перевода и главного потока.
public protocol WatchdogScheduler: Sendable {
    func schedule(afterMs: Int, _ work: @escaping @Sendable () -> Void)
}
