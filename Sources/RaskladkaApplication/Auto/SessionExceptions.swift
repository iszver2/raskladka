import Foundation

/// Исключения сеанса: слова, которые советчик больше не трогает до перезапуска.
/// Хранит последние 500 добавленных слов (в нижнем регистре).
public final class SessionExceptions: @unchecked Sendable {
    private let lock = NSLock()
    private var order: [String] = []
    private var set: Set<String> = []
    private let capacity: Int

    public init(capacity: Int = 500) {
        self.capacity = max(1, capacity)
    }

    public func add(_ core: String) {
        let normalized = core.lowercased()
        lock.lock()
        defer { lock.unlock() }
        if set.contains(normalized) {
            if let index = order.firstIndex(of: normalized) {
                order.remove(at: index)
            }
        }
        order.append(normalized)
        set.insert(normalized)
        while order.count > capacity {
            let oldest = order.removeFirst()
            set.remove(oldest)
        }
    }

    public func contains(_ core: String) -> Bool {
        let normalized = core.lowercased()
        lock.lock()
        defer { lock.unlock() }
        return set.contains(normalized)
    }

    public var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return order.count
    }
}
