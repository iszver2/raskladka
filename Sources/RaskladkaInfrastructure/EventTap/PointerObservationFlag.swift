import Foundation
import RaskladkaApplication

/// Флаг: создан ли перехват щелчков мыши и работает ли он.
public final class PointerObservationFlag: PointerObservationProbe, @unchecked Sendable {
    private let lock = NSLock()
    private var observed = false

    public init() {}

    public func set(_ value: Bool) {
        lock.lock()
        observed = value
        lock.unlock()
    }

    public func isPointerObserved() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return observed
    }
}
