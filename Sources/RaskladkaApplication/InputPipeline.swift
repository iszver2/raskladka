import Foundation
import RaskladkaDomain

/// Сценарий по клавише исправления. Протокол позволяет подменить сценарий в тестах.
public protocol HotkeyHandling: Sendable {
    func run(_ request: ConversionRequest, token: OperationToken) -> HotkeyOutcome
}

// Сценарий неизменяем, его зависимости — `Sendable`-порты, поэтому проверяемое `Sendable`.
extension HandleHotkey: HotkeyHandling {}

/// Оболочка автомата `PipelineCore` (FR-1.4, FR-2, FR-3.6, FR-6.4, FR-6.6).
/// Один замок: под ним вызывается только метод ядра, все порты — после выхода из замка.
public final class InputPipeline: @unchecked Sendable {
    private let handler: HotkeyHandling
    private let scheduler: ConversionScheduler
    private let watchdog: WatchdogScheduler
    private let log: EventLog
    private let sounds: SoundPlayer?
    private let auto: AutoSupport?
    private let systemLayout: SystemLayoutProbe?
    private let layoutProbeLimitMs: Int
    private let onStalled: @Sendable () -> Void
    private let onLayoutCorrected: @Sendable (_ from: LayoutID, _ to: LayoutID) -> Void
    private let lock = NSLock()

    // Ниже — состояние под `lock`.
    private var core: PipelineCore
    private var releaser: HeldInputReleaser?

    public init(
        handler: HotkeyHandling,
        scheduler: ConversionScheduler,
        watchdog: WatchdogScheduler,
        log: EventLog,
        sounds: SoundPlayer? = nil,
        auto: AutoSupport? = nil,
        holdLimitMs: Int = 1500,
        drainLimitMs: Int = 1000,
        systemLayout: SystemLayoutProbe? = nil,
        layoutProbeLimitMs: Int = 30,
        onStalled: @escaping @Sendable () -> Void = {},
        onLayoutCorrected: @escaping @Sendable (_ from: LayoutID, _ to: LayoutID) -> Void = {
            _, _ in
        }
    ) {
        self.handler = handler
        self.scheduler = scheduler
        self.watchdog = watchdog
        self.log = log
        self.sounds = sounds
        self.auto = auto
        self.systemLayout = systemLayout
        self.layoutProbeLimitMs = layoutProbeLimitMs
        self.onStalled = onStalled
        self.onLayoutCorrected = onLayoutCorrected
        self.core = PipelineCore(holdLimitMs: holdLimitMs, drainLimitMs: drainLimitMs)
    }

    /// Перехват создаётся позже координатора, поэтому адаптер возврата подключается отдельно.
    public func attach(releaser: HeldInputReleaser) {
        lock.lock()
        self.releaser = releaser
        lock.unlock()
    }

    // MARK: - События

    /// `makeHeld` вызывается под замком оболочки. Замыкание должно только сделать
    /// копию системного события: обращаться к координатору из него нельзя — это
    /// гарантированная взаимная блокировка на нерекурсивном замке.
    public func handle(
        _ event: InputEvent,
        origin: EventOrigin,
        makeHeld: () -> HeldEvent
    ) -> Disposition {
        lock.lock()
        var systemLayout: LayoutID?
        if core.beginLayoutArbitration(for: event, origin: origin) {
            // Замок отпускается только ради вопроса системе: обычное нажатие
            // обрабатывается за один захват, без окна для чужих изменений.
            lock.unlock()
            systemLayout = self.systemLayout?.currentLayout(
                waitingUpToMs: layoutProbeLimitMs
            )
            lock.lock()
        }
        let (disposition, effects) = core.handle(
            event,
            origin: origin,
            makeHeld: makeHeld,
            makeToken: { OperationToken() },
            systemLayout: systemLayout
        )
        lock.unlock()
        perform(effects)
        return disposition
    }

    public func takeHeldBatch() -> (generation: UInt64, events: [HeldEvent]) {
        lock.lock()
        let batch = core.takeHeldBatch()
        lock.unlock()
        return batch
    }

    public func stop() -> [HeldEvent] {
        lock.lock()
        let batch = core.stop()
        lock.unlock()
        return batch
    }

    /// Запуск возможен только с подключённым адаптером возврата: без него
    /// задержанные нажатия были бы потеряны молча.
    @discardableResult
    public func resume() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard releaser != nil else { return false }
        core.resume()
        return true
    }

    // MARK: - Обновление состояния

    /// Атомарная смена адресата: идентификатор, отмена операции и выброс задержанных
    /// нажатий делаются за один вызов ядра.
    public func contextChanged(frontmostBundleID: String?) {
        lock.lock()
        let effects = core.contextChanged(frontmostBundleID: frontmostBundleID)
        lock.unlock()
        perform(effects)
    }

    public func update(settings: Settings) {
        lock.lock()
        core.update(settings: settings)
        lock.unlock()
    }

    public func update(layouts: [KeyboardLayout], pair: LayoutPair?) {
        lock.lock()
        core.update(layouts: layouts, pair: pair)
        lock.unlock()
    }

    public func update(currentLayout: LayoutID?) {
        lock.lock()
        core.update(currentLayout: currentLayout)
        lock.unlock()
    }

    public func update(secureInput: Bool) {
        lock.lock()
        core.update(secureInput: secureInput)
        lock.unlock()
    }

    public var bufferSnapshot: TypingBuffer {
        lock.lock()
        defer { lock.unlock() }
        return core.buffer
    }

    public var isIdle: Bool {
        lock.lock()
        defer { lock.unlock() }
        return core.isIdle
    }

    /// Возврат этого поколения обезврежен сменой программы: отправлять его нельзя.
    public func isDiscarded(generation: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return core.isDiscarded(generation: generation)
    }

    // MARK: - Результат операции и сторож

    private func operationFinished(_ generation: UInt64, _ outcome: HotkeyOutcome) {
        lock.lock()
        let effects = core.operationFinished(generation: generation, outcome: outcome)
        lock.unlock()
        perform(effects)
    }

    private func watchdogFired(_ generation: UInt64, _ phase: WatchdogPhase) {
        lock.lock()
        let effects = core.watchdogFired(generation: generation, phase: phase)
        lock.unlock()
        perform(effects)
    }

    // MARK: - Эффекты

    private func perform(_ effects: [PipelineEffect]) {
        for effect in effects {
            perform(effect)
        }
    }

    private func perform(_ effect: PipelineEffect) {
        switch effect {
        case .startOperation(let request, let token, let generation):
            scheduler.schedule { [self] in
                let outcome = handler.run(request, token: token)
                operationFinished(generation, outcome)
            }

        case .evaluateAuto(let query):
            guard let auto else { return }
            let started = auto.clock.nowMs()
            auto.scheduler.submitLatest { [self] in
                let decision = auto.advisor.advise(query)
                let now = auto.clock.nowMs()
                let elapsed = now >= started ? now - started : UInt64.max
                if elapsed > UInt64(Timing.autoAdviceTtlMs) {
                    return
                }
                lock.lock()
                let effects = core.autoEvaluated(
                    query: query,
                    decision: decision,
                    makeToken: { OperationToken() }
                )
                lock.unlock()
                perform(effects)
            }

        case .startAutoOperation(let request, let token, let generation):
            guard let auto else {
                operationFinished(generation, .autoSkipped(.cancelled))
                return
            }
            scheduler.schedule { [self] in
                let outcome = auto.applier.run(request, token: token)
                operationFinished(generation, outcome)
            }

        case .rememberException(let core):
            auto?.exceptions.add(core)

        case .requestRelease:
            // Сам вызов порта — вне замка; под ним только чтение подключённого адаптера.
            lock.lock()
            let releaser = self.releaser
            lock.unlock()
            releaser?.requestRelease()

        case .scheduleWatchdog(let generation, let phase, let afterMs):
            watchdog.schedule(afterMs: afterMs) { [self] in
                watchdogFired(generation, phase)
            }

        case .log(let event):
            log.record(event)

        case .layoutCorrected(let from, let to):
            onLayoutCorrected(from, to)

        case .stalled:
            onStalled()

        case .playSound(let cue):
            sounds?.play(cue)
        }
    }
}
