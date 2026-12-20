import Foundation

/// Последние события в памяти; каждое событие передаётся дальше в `next`.
public final class EventJournal: EventLog, @unchecked Sendable {
    private let lock = NSLock()
    private let capacity: Int
    private let next: EventLog?
    private let now: @Sendable () -> Date
    private var storage: [JournalEntry] = []

    public init(
        next: EventLog?,
        capacity: Int = 500,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.next = next
        self.capacity = max(1, capacity)
        self.now = now
    }

    public func record(_ event: LogEvent) {
        let entry = JournalEntry(date: now(), event: event)
        lock.lock()
        storage.append(entry)
        if storage.count > capacity {
            storage.removeFirst(storage.count - capacity)
        }
        lock.unlock()
        next?.record(event)
    }

    public func entries() -> [JournalEntry] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    public func clear() {
        lock.lock()
        storage.removeAll()
        lock.unlock()
    }
}
