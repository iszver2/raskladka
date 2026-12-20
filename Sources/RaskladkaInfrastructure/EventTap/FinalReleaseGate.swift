import Foundation

/// Завершающая отправка остатка при остановке перехвата. Задание ставится на
/// очередь возврата, но `stop()` ждёт его не дольше заданного срока и продолжает
/// работу. Пока задание не выполнено, повторный запуск перехвата запрещён:
/// новый callback не должен пересечься со старым.
///
/// Здесь нет системных вызовов: очередь и ожидание подставляются снаружи,
/// поэтому поведение «застрявшей» очереди проверяется тестом.
/// `@unchecked Sendable`: состояние под `NSLock`.
public final class FinalReleaseGate: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = true

    public init() {}

    /// Завершающее задание выполнено (или ещё ни разу не ставилось).
    public var isComplete: Bool {
        lock.lock()
        defer { lock.unlock() }
        return completed
    }

    /// Ставит `work` на `queue` и ждёт его не дольше `timeoutMs`.
    /// `true` — задание выполнено в срок.
    /// `false` — время вышло либо предыдущее задание ещё не выполнено; работа
    /// при этом не отменяется и продолжит выполняться на очереди.
    @discardableResult
    public func run(
        timeoutMs: Int,
        on queue: DispatchQueue,
        _ work: @escaping @Sendable () -> Void
    ) -> Bool {
        lock.lock()
        guard completed else {
            lock.unlock()
            return false
        }
        completed = false
        lock.unlock()

        let finished = DispatchSemaphore(value: 0)
        queue.async {
            work()
            self.finish()
            finished.signal()
        }
        return finished.wait(timeout: .now() + .milliseconds(timeoutMs)) == .success
    }

    private func finish() {
        lock.lock()
        completed = true
        lock.unlock()
    }
}
