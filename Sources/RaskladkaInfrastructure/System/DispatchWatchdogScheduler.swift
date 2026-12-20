import Foundation
import RaskladkaApplication

/// Одноразовый сторож на глобальной очереди: не зависит от очереди перевода и главного потока.
public struct DispatchWatchdogScheduler: WatchdogScheduler {
    public init() {}

    public func schedule(afterMs: Int, _ work: @escaping @Sendable () -> Void) {
        DispatchQueue.global(qos: .userInteractive).asyncAfter(
            deadline: .now() + .milliseconds(afterMs),
            execute: work
        )
    }
}
