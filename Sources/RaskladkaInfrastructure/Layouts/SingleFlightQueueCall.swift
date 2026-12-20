import Foundation

/// Выполнить работу на очереди и дождаться результата не дольше предела.
/// Предел отсчитывается от входа в `run`. Одновременно в очереди не больше одной
/// работы: пока предыдущая не выполнилась, новые вызовы сразу возвращают `nil`.
/// Результат работы, чей вызов уже вернулся по пределу, отбрасывается.
public final class SingleFlightQueueCall<T: Sendable>: @unchecked Sendable {
    private let queue: DispatchQueue
    private let lock = NSLock()
    private var inFlight = false

    public init(queue: DispatchQueue) {
        self.queue = queue
    }

    public func run(limitMs: Int, _ work: @escaping @Sendable () -> T) -> T? {
        let deadline = DispatchTime.now() + .milliseconds(max(0, limitMs))
        let box = Box<T>()

        lock.lock()
        if inFlight {
            lock.unlock()
            return nil
        }
        inFlight = true
        lock.unlock()

        queue.async { [self] in
            let value = work()
            // Сначала освобождаем место: вызывающий, разбуженный результатом, может
            // сразу прийти со следующим нажатием и не должен получить ложный отказ.
            lock.lock()
            inFlight = false
            lock.unlock()
            box.store(value)
        }

        // Ящик принадлежит одному вызову: после предела его просто никто не читает.
        guard box.wait(until: deadline) else { return nil }
        return box.take()
    }

    /// `@unchecked Sendable`: всё состояние под замком.
    private final class Box<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private let semaphore = DispatchSemaphore(value: 0)
        private var value: Value?

        func store(_ newValue: Value) {
            lock.lock()
            value = newValue
            lock.unlock()
            semaphore.signal()
        }

        func wait(until deadline: DispatchTime) -> Bool {
            semaphore.wait(timeout: deadline) == .success
        }

        func take() -> Value? {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }
}
