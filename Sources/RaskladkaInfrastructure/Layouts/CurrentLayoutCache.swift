import Carbon
import Foundation
import RaskladkaDomain

/// Раскладка, которая, по мнению программы, сейчас выбрана в системе.
/// Читается из потока перехвата, поэтому значение хранится под собственным замком.
/// `@unchecked Sendable`: всё изменяемое состояние под `NSLock`.
public final class CurrentLayoutCache: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: LayoutID
    private var observers: [NSObjectProtocol] = []

    public init(current: LayoutID = LayoutID(rawValue: "")) {
        self.stored = current
    }

    public var current: LayoutID {
        get {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
        set {
            set(newValue)
        }
    }

    /// Немедленно после собственного переключения раскладки.
    public func set(_ id: LayoutID) {
        lock.lock()
        stored = id
        lock.unlock()
    }

    /// Подписка на изменения выбранного и включённых источников ввода.
    /// Уведомления приходят на главный поток; текущая раскладка читается через TIS.
    public func start(
        catalog: TISLayoutCatalog,
        onSelectedChanged: @escaping @Sendable (LayoutID) -> Void,
        onEnabledChanged: @escaping @Sendable () -> Void
    ) {
        stop()
        if let id = catalog.currentLayoutID() {
            set(id)
        }
        let center = DistributedNotificationCenter.default()
        let selectedName = Notification.Name(
            kTISNotifySelectedKeyboardInputSourceChanged as String
        )
        let enabledName = Notification.Name(
            kTISNotifyEnabledKeyboardInputSourcesChanged as String
        )

        let selected = center.addObserver(
            forName: selectedName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let id = catalog.currentLayoutID() else { return }
            self?.set(id)
            onSelectedChanged(id)
        }
        let enabled = center.addObserver(
            forName: enabledName,
            object: nil,
            queue: .main
        ) { _ in
            onEnabledChanged()
        }

        lock.lock()
        observers = [selected, enabled]
        lock.unlock()
    }

    public func stop() {
        lock.lock()
        let current = observers
        observers.removeAll()
        lock.unlock()

        let center = DistributedNotificationCenter.default()
        for observer in current {
            center.removeObserver(observer)
        }
    }

    deinit {
        stop()
    }
}
