import Foundation
import RaskladkaApplication

/// Очередь советчика: одна работа выполняется, следующая ждёт в одном слоте
/// и вытесняется более новой.
public final class LatestOnlyScheduler: LatestOnlyScheduling, @unchecked Sendable {
    private let queue = DispatchQueue(
        label: "\(AppIdentity.bundleID).auto.advisor",
        qos: .userInitiated
    )
    private let lock = NSLock()
    private var running = false
    private var pending: (@Sendable () -> Void)?

    public init() {}

    public func submitLatest(_ work: @escaping @Sendable () -> Void) {
        lock.lock()
        if running {
            pending = work
            lock.unlock()
            return
        }
        running = true
        lock.unlock()
        queue.async { [self] in
            run(work)
        }
    }

    private func run(_ first: @escaping @Sendable () -> Void) {
        var current: (@Sendable () -> Void)? = first
        while let work = current {
            work()
            lock.lock()
            let next = pending
            pending = nil
            if let next {
                current = next
                lock.unlock()
            } else {
                running = false
                current = nil
                lock.unlock()
            }
        }
    }
}
