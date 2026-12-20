import AppKit
import Foundation
import RaskladkaApplication
import RaskladkaInfrastructure

/// Подписки на события системы. Объект живёт всё время работы приложения
/// и только передаёт события супервизору: своей логики «что включить» здесь нет.
@MainActor
final class SystemEventsBridge {
    private let supervisor: ServiceSupervisor
    private let catalog: TISLayoutCatalog
    private let layoutCache: CurrentLayoutCache
    private let frontmostProbe: FrontmostAppProbe
    private let secureInputProbe: SecureInputProbe
    private let permissionWatcher: AccessibilityPermissionWatcher

    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var secureTimer: DispatchSourceTimer?
    private var started = false

    init(
        supervisor: ServiceSupervisor,
        catalog: TISLayoutCatalog,
        layoutCache: CurrentLayoutCache,
        frontmostProbe: FrontmostAppProbe,
        secureInputProbe: SecureInputProbe,
        permissionWatcher: AccessibilityPermissionWatcher
    ) {
        self.supervisor = supervisor
        self.catalog = catalog
        self.layoutCache = layoutCache
        self.frontmostProbe = frontmostProbe
        self.secureInputProbe = secureInputProbe
        self.permissionWatcher = permissionWatcher
    }

    /// Начальные значения передаются до первого `permissionChanged(true)`:
    /// перехват не должен стартовать с настройками по умолчанию.
    func start(settings: Settings) {
        guard !started else { return }
        started = true

        supervisor.settingsChanged(settings)
        supervisor.layoutsChanged(catalog.enabledLayouts(), current: catalog.currentLayoutID())
        supervisor.frontmostAppChanged(bundleID: frontmostProbe.frontmostBundleID())

        supervisor.secureInputChanged(secureInputProbe.isSecureInputActive())

        subscribeToLayouts()
        subscribeToWorkspace()
        startSecureInputTimer()
    }

    /// Наблюдатель разрешения запускается отдельно: сначала приложение
    /// успевает показать системный запрос.
    func startPermissionWatcher() {
        permissionWatcher.start()
    }

    func stop() {
        guard started else { return }
        started = false

        secureTimer?.setEventHandler {}
        secureTimer?.cancel()
        secureTimer = nil

        for observer in observers {
            observer.center.removeObserver(observer.token)
        }
        observers.removeAll()

        layoutCache.stop()
        permissionWatcher.stop()
    }

    // MARK: - Раскладки

    private func subscribeToLayouts() {
        layoutCache.start(
            catalog: catalog,
            onSelectedChanged: { [weak self] id in
                MainActor.assumeIsolated {
                    self?.supervisor.currentLayoutChanged(id)
                }
            },
            onEnabledChanged: { [weak self] in
                MainActor.assumeIsolated {
                    self?.layoutsChanged()
                }
            }
        )
    }

    private func layoutsChanged() {
        let current = catalog.currentLayoutID()
        if let current {
            // Запомненную раскладку могли выключить, а уведомление о выборе не прийти.
            layoutCache.set(current)
        }
        supervisor.layoutsChanged(catalog.enabledLayouts(), current: current)
    }

    // MARK: - Программы и пробуждение

    private func subscribeToWorkspace() {
        // Уведомления NSWorkspace публикуются собственным центром, а не
        // обычным центром приложения.
        let center = NSWorkspace.shared.notificationCenter

        let activation = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let bundleID = (
                notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication
            )?.bundleIdentifier
            MainActor.assumeIsolated {
                self?.supervisor.frontmostAppChanged(bundleID: bundleID)
            }
        }

        let wake = center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.supervisor.systemWoke()
            }
        }

        let sessionActive = center.addObserver(
            forName: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.supervisor.systemWoke()
            }
        }

        observers = [
            (center: center, token: activation),
            (center: center, token: wake),
            (center: center, token: sessionActive),
        ]
    }

    // MARK: - Защищённый ввод

    private func startSecureInputTimer() {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + .milliseconds(500), repeating: .milliseconds(500))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.pollSecureInput()
            }
        }
        secureTimer = timer
        timer.resume()
    }

    /// Каждый опрос передаётся супервизору без сравнения с прошлым значением:
    /// ядро само могло выставить защиту по исходу `.skipped(.secureInput)`,
    /// и тогда следующий реальный опрос обязан её снять.
    private func pollSecureInput() {
        supervisor.secureInputChanged(secureInputProbe.isSecureInputActive())
    }
}
