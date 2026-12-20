import ApplicationServices
import CoreGraphics
import Foundation

/// Проверки разрешений, которые показывает `doctor`, и запрос «Универсального доступа».
public enum AccessibilityPermission {
    public static func status() -> (axTrusted: Bool, listenAccess: Bool, postAccess: Bool) {
        (
            AXIsProcessTrusted(),
            CGPreflightListenEventAccess(),
            CGPreflightPostEventAccess()
        )
    }

    /// Просит разрешение. Система показывает запрос асинхронно; результат сразу
    /// не меняется, поэтому отдельной проверки состояния здесь нет.
    public static func requestPrompt() {
        // Значение ключа стабильно; константа из SDK объявлена как изменяемая
        // глобальная переменная и в Swift 6 недоступна без обхода проверки конкурентности.
        let key = "AXTrustedCheckOptionPrompt"
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
}

/// Опрос «Универсального доступа» раз в секунду не на главном потоке:
/// отзыв разрешения должен останавливать перехват, даже если интерфейс завис.
/// `@unchecked Sendable`: состояние таймера под `NSLock`.
public final class AccessibilityPermissionWatcher: @unchecked Sendable {
    private let queue = DispatchQueue(
        label: "\(AppIdentity.bundleID).permission",
        qos: .utility
    )
    private let onChange: @Sendable (Bool) -> Void
    private let lock = NSLock()
    private var timer: DispatchSourceTimer?
    private var lastValue: Bool?

    public init(onChange: @escaping @Sendable (Bool) -> Void) {
        self.onChange = onChange
    }

    public func start() {
        lock.lock()
        guard timer == nil else {
            lock.unlock()
            return
        }
        lastValue = nil
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1.0)
        timer.setEventHandler { [weak self] in
            self?.poll()
        }
        self.timer = timer
        lock.unlock()
        timer.resume()
    }

    public func stop() {
        lock.lock()
        let timer = self.timer
        self.timer = nil
        lastValue = nil
        lock.unlock()

        timer?.setEventHandler {}
        timer?.cancel()
    }

    private func poll() {
        let trusted = AXIsProcessTrusted()

        lock.lock()
        let changed = lastValue != trusted
        lastValue = trusted
        lock.unlock()

        if changed {
            onChange(trusted)
        }
    }

    deinit {
        stop()
    }
}
