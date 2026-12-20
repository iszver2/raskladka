import Foundation
import RaskladkaDomain

/// Приводит систему к выбранному состоянию в жёстком порядке (FR-7.1, NFR-2.3, NFR-2.4).
/// Не привязан к главному потоку: отзыв разрешения останавливает перехват,
/// даже если интерфейс завис.
/// `@unchecked Sendable`: всё состояние под одним `NSLock`, который сериализует `reconcile` целиком.
public final class ServiceSupervisor: @unchecked Sendable {
    private let pipeline: InputPipeline
    private let tap: TapControlling
    private let capsLock: CapsLockControlling
    private let onChange: @Sendable (ServiceSnapshot) -> Void
    private let lock = NSLock()

    // Ниже — состояние под `lock`.
    private var settings = Settings()
    private var validationIssues: [SettingsIssue] = []
    private var layouts: [KeyboardLayout] = []
    private var pair: LayoutPair?
    private var currentLayout: LayoutID?
    private var frontmostBundleID: String?
    private var secureInputActive = false
    private var permissionGranted = false
    private var tapHealthy = true
    private var capsLockStatus: CapsLockStatus = .unknown
    private var capsLockRemoveFailed = false
    private var shuttingDown = false
    /// Координатор уже запущен: повторный reconcile не дёргает resume/contextChanged.
    private var pipelineActive = false
    private var revision: UInt64 = 0
    private var lastSnapshot: ServiceSnapshot

    public init(
        pipeline: InputPipeline,
        tap: TapControlling,
        capsLock: CapsLockControlling,
        onChange: @escaping @Sendable (ServiceSnapshot) -> Void
    ) {
        self.pipeline = pipeline
        self.tap = tap
        self.capsLock = capsLock
        self.onChange = onChange
        // Разрешения ещё нет: до первого сообщения служба ждёт его.
        self.lastSnapshot = ServiceSnapshot(
            revision: 0,
            state: .waitingForPermission,
            capsLock: .unknown,
            capsLockRemoveFailed: false,
            pair: nil,
            settingsIssues: []
        )
    }

    // MARK: - Сообщения о мире

    /// Настройки проверяются до применения: неверные значения исправляются.
    public func settingsChanged(_ newSettings: Settings) {
        reconcileAfter {
            let validated = SettingsValidator().validate(newSettings)
            self.settings = validated.settings
            self.validationIssues = validated.issues
        }
    }

    public func layoutsChanged(_ newLayouts: [KeyboardLayout], current: LayoutID?) {
        reconcileAfter {
            self.layouts = newLayouts
            self.currentLayout = current
        }
    }

    public func permissionChanged(_ granted: Bool) {
        reconcileAfter {
            self.permissionGranted = granted
        }
    }

    /// Пятое отключение перехвата за минуту переводит службу в сбой.
    public func tapInterrupted(countInLastMinute: Int) {
        reconcileAfter {
            if countInLastMinute >= 5 {
                self.tapHealthy = false
            }
        }
    }

    /// Остаток задержанных нажатий не удалось передать адаптеру: служба
    /// не может продолжать работу. Асинхронно, чтобы не ждать собственный поток.
    public func pipelineStalled() {
        DispatchQueue.global().async { [weak self] in
            self?.tapInterrupted(countInLastMinute: 5)
        }
    }

    public func retryAfterDegraded() {
        reconcileAfter {
            self.tapHealthy = true
        }
    }

    /// Как пауза, но окончательно: последующие сообщения службу не поднимают.
    public func shutdown() {
        lock.lock()
        guard !shuttingDown else {
            lock.unlock()
            return
        }
        shuttingDown = true
        let (snapshot, changed) = commitLocked(reconcileLocked())
        lock.unlock()
        if changed {
            onChange(snapshot)
        }
    }

    // MARK: - Сообщения без reconcile

    public func currentLayoutChanged(_ id: LayoutID?) {
        lock.lock()
        guard !shuttingDown else {
            lock.unlock()
            return
        }
        currentLayout = id
        pipeline.update(currentLayout: id)
        lock.unlock()
    }

    /// Смена адресата — одним вызовом координатора: идентификатор, отмена операции
    /// и выброс задержанных нажатий идут атомарно, без окна для клавиши исправления.
    public func frontmostAppChanged(bundleID: String?) {
        lock.lock()
        guard !shuttingDown else {
            lock.unlock()
            return
        }
        frontmostBundleID = bundleID
        pipeline.contextChanged(frontmostBundleID: bundleID)
        lock.unlock()
    }

    public func secureInputChanged(_ active: Bool) {
        lock.lock()
        guard !shuttingDown else {
            lock.unlock()
            return
        }
        secureInputActive = active
        pipeline.update(secureInput: active)
        lock.unlock()
    }

    public func systemWoke() {
        lock.lock()
        guard !shuttingDown else {
            lock.unlock()
            return
        }
        _ = pipeline.handle(
            .observationInterrupted,
            origin: .user,
            makeHeld: { HeldEvent(payload: NSObject()) }
        )
        lock.unlock()
    }

    public var snapshot: ServiceSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return lastSnapshot
    }

    // MARK: - Порядок действий

    private func reconcileAfter(_ change: () -> Void) {
        lock.lock()
        guard !shuttingDown else {
            lock.unlock()
            return
        }
        change()
        let (snapshot, changed) = commitLocked(reconcileLocked())
        lock.unlock()
        if changed {
            onChange(snapshot)
        }
    }

    private func reconcileLocked() -> ServiceSnapshot {
        // Нужен ли перехват, решается без обращения к Caps Lock: остановка
        // не должна ждать hidutil. Конфликт Caps Lock на это решение не влияет.
        var plan = ServiceState.resolve(inputsLocked())

        if !plan.tapEnabled {
            // Сначала снимаем перехват и координатор, и только потом трогаем
            // Caps Lock, включая `status()` для снимка.
            stopLocked()
            capsLockStatus = capsLock.status()
            uninstallLocked()
        } else if pipelineActive {
            // Служба уже работает: только идемпотентные обновления входа.
            capsLockStatus = capsLock.status()
            plan = ServiceState.resolve(inputsLocked())
            pushPipelineStateLocked()
            if plan.capsLockRemapped {
                capsLockStatus = capsLock.install()
            } else {
                uninstallLocked()
            }
        } else {
            // Включение: сначала состояние координатора, затем явный запуск
            // перехвата, и только потом Caps Lock.
            pushPipelineStateLocked()
            pipeline.contextChanged(frontmostBundleID: frontmostBundleID)
            if !pipeline.resume() {
                // Без адаптера возврата задержанные нажатия были бы потеряны.
                tapHealthy = false
                stopLocked()
                capsLockStatus = capsLock.status()
                uninstallLocked()
                plan = ServiceState.resolve(inputsLocked())
            } else if !tap.start() {
                tapHealthy = false
                stopLocked()
                capsLockStatus = capsLock.status()
                plan = ServiceState.resolve(inputsLocked())
            } else {
                pipelineActive = true
                // Caps Lock — последним: иначе клавиша была бы мертва.
                capsLockStatus = capsLock.status()
                plan = ServiceState.resolve(inputsLocked())
                if plan.capsLockRemapped {
                    capsLockStatus = capsLock.install()
                } else {
                    uninstallLocked()
                }
            }
        }

        return ServiceSnapshot(
            revision: lastSnapshot.revision,
            state: plan.state,
            capsLock: capsLockStatus,
            capsLockRemoveFailed: capsLockRemoveFailed,
            pair: pair,
            settingsIssues: settingsIssuesLocked()
        )
    }

    /// Немедленная остановка важнее аккуратного возврата Caps Lock: перехват и
    /// координатор снимаются первыми, без обращения к hidutil.
    private func stopLocked() {
        if tap.isRunning {
            tap.stop()
        }
        _ = pipeline.stop()
        pipelineActive = false
    }

    private func uninstallLocked() {
        let removed = capsLock.uninstall()
        capsLockRemoveFailed = !removed
        // Снятая нами запись больше не установлена. Чужую или конфликтующую
        // запись `uninstall()` не трогает — её состояние остаётся прежним.
        if removed, capsLockStatus == .installedByUs {
            capsLockStatus = .notInstalled
        }
    }

    private func pushPipelineStateLocked() {
        pair = makePairLocked()
        pipeline.update(settings: settings)
        pipeline.update(layouts: layouts, pair: pair)
        pipeline.update(currentLayout: currentLayout)
        pipeline.update(secureInput: secureInputActive)
    }

    private func inputsLocked() -> ServiceInputs {
        pair = makePairLocked()
        return ServiceInputs(
            enabled: settings.enabled && !shuttingDown,
            hasAccessibilityPermission: permissionGranted,
            hasLayoutPair: pair != nil,
            tapHealthy: tapHealthy,
            captureCapsLock: settings.captureCapsLock,
            capsLockConflict: isConflict(capsLockStatus)
        )
    }

    private func makePairLocked() -> LayoutPair? {
        if let ids = settings.manualPair,
           let manual = LayoutPair.manual(ids: ids, from: layouts) {
            return manual
        }
        return LayoutPair.automatic(from: layouts)
    }

    private func settingsIssuesLocked() -> [SettingsIssue] {
        var issues = validationIssues
        if let ids = settings.manualPair,
           !layouts.isEmpty,
           LayoutPair.manual(ids: ids, from: layouts) == nil,
           !issues.contains(.invalidManualPair) {
            issues.append(.invalidManualPair)
        }
        return issues
    }

    private func isConflict(_ status: CapsLockStatus) -> Bool {
        if case .conflict = status {
            return true
        }
        return false
    }

    /// Снимок получает новый номер только при изменении содержимого; сравнение
    /// идёт без учёта номера, поэтому повтор того же состояния не публикуется.
    private func commitLocked(_ content: ServiceSnapshot) -> (ServiceSnapshot, Bool) {
        guard content != lastSnapshot else {
            return (lastSnapshot, false)
        }
        revision &+= 1
        let published = ServiceSnapshot(
            revision: revision,
            state: content.state,
            capsLock: content.capsLock,
            capsLockRemoveFailed: content.capsLockRemoveFailed,
            pair: content.pair,
            settingsIssues: content.settingsIssues
        )
        lastSnapshot = published
        return (published, true)
    }
}
