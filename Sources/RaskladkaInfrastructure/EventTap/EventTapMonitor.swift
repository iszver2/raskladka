@preconcurrency import CoreFoundation
import CoreGraphics
import Foundation
import RaskladkaApplication

/// Активный перехват событий сессии. Работает в собственном потоке с собственным
/// циклом выполнения. `@unchecked Sendable`: состояние меняется только из
/// `start`/`stop` (оба под `lifecycleLock`) и обработчика перехвата, а
/// потокобезопасность держится на неизменяемых зависимостях и замках
/// координатора и кэша раскладки.
public final class EventTapMonitor: @unchecked Sendable, TapControlling, HeldInputReleaser {
    private let pipeline: InputPipeline
    private let layoutCache: CurrentLayoutCache
    private let onInterrupted: @Sendable (Int) -> Void
    private let log: EventLog
    private let pointerObservation: PointerObservationFlag?
    private let releaseQueue = DispatchQueue(
        label: "\(AppIdentity.bundleID).release",
        qos: .userInteractive
    )
    /// Сериализует `start` и `stop`: остановка не должна пересекаться с запуском.
    private let lifecycleLock = NSLock()
    /// Завершающая отправка остатка: `stop()` не ждёт её дольше секунды,
    /// а `start()` запрещён, пока она не закончена.
    private let stopGate = FinalReleaseGate()
    private let lock = NSLock()

    // Ниже — состояние под `lock`.
    private var keyboardTap: CFMachPort?
    private var mouseTap: CFMachPort?
    private var tapRunLoop: CFRunLoop?
    private var keyboardSource: CFRunLoopSource?
    private var mouseSource: CFRunLoopSource?
    private var thread: Thread?
    private var exitSemaphore: DispatchSemaphore?
    private var running = false
    private var starting = false
    private var stopping = false
    private var cancelled = false

    // Счётчик отключений меняется только в обработчике на потоке перехвата.
    private var interruptions = InterruptionCounter()

    public init(
        pipeline: InputPipeline,
        layoutCache: CurrentLayoutCache,
        onInterrupted: @escaping @Sendable (Int) -> Void,
        log: EventLog = OSLogEventLog(),
        pointerObservation: PointerObservationFlag? = nil
    ) {
        self.pipeline = pipeline
        self.layoutCache = layoutCache
        self.onInterrupted = onInterrupted
        self.log = log
        self.pointerObservation = pointerObservation
    }

    // MARK: - Запуск и остановка

    public func start() -> Bool {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }

        lock.lock()
        if running && !stopping {
            lock.unlock()
            return true
        }
        guard !starting && !stopping else {
            lock.unlock()
            return false
        }
        // Старый callback ещё может работать на очереди возврата: новый запуск
        // до завершения прежнего остановил бы его посреди отправки.
        guard stopGate.isComplete else {
            lock.unlock()
            return false
        }
        starting = true
        cancelled = false
        stopping = false
        lock.unlock()
        pointerObservation?.set(false)

        // Клавиатурный перехват — активный и только клавиши: если системе не
        // разрешено наблюдать клавиатуру, маска станет пустой и `tapCreate`
        // вернёт `nil` вместо успешно созданного «только мышиного» перехвата.
        let keyboardContext = TapContext(monitor: self)
        guard let keyboard = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.mask(for: [.keyDown, .keyUp]),
            callback: eventTapCallback,
            userInfo: Unmanaged.passUnretained(keyboardContext).toOpaque()
        ) else {
            lock.lock()
            starting = false
            lock.unlock()
            return false
        }
        keyboardContext.attach(tap: keyboard)

        guard CGEvent.tapIsEnabled(tap: keyboard),
              AccessibilityPermission.status().axTrusted
        else {
            CGEvent.tapEnable(tap: keyboard, enable: false)
            CFMachPortInvalidate(keyboard)
            lock.lock()
            starting = false
            lock.unlock()
            return false
        }

        // Мышиный перехват только слушает: щелчок нужен лишь для сброса буфера.
        // Без него служба продолжает работать — смену программы сообщает NSWorkspace.
        let mouseContext = TapContext(monitor: self)
        let mouse = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: Self.mask(for: [.leftMouseDown, .rightMouseDown, .otherMouseDown]),
            callback: eventTapCallback,
            userInfo: Unmanaged.passUnretained(mouseContext).toOpaque()
        )
        if let mouse {
            mouseContext.attach(tap: mouse)
        } else {
            log.record(.mouseTapUnavailable)
            pointerObservation?.set(false)
        }

        let ready = DispatchSemaphore(value: 0)
        let exited = DispatchSemaphore(value: 0)
        let thread = Thread { [self, keyboardContext, mouseContext] in
            // Контексты должны жить, пока идёт цикл: по их указателям приходят
            // обработчики. `exited` сигналится после выхода из `CFRunLoopRun`.
            _ = (keyboardContext, mouseContext)
            defer { exited.signal() }

            guard let keyboardSource = CFMachPortCreateRunLoopSource(
                kCFAllocatorDefault,
                keyboard,
                0
            ) else {
                ready.signal()
                return
            }
            let mouseSource = mouse.flatMap {
                CFMachPortCreateRunLoopSource(kCFAllocatorDefault, $0, 0)
            }
            if mouse != nil, mouseSource == nil {
                log.record(.mouseTapUnavailable)
                pointerObservation?.set(false)
            }

            let runLoop = CFRunLoopGetCurrent()
            lock.lock()
            tapRunLoop = runLoop
            self.keyboardSource = keyboardSource
            self.mouseSource = mouseSource
            lock.unlock()

            CFRunLoopAddSource(runLoop, keyboardSource, .commonModes)
            if let mouseSource, let mouse {
                CFRunLoopAddSource(runLoop, mouseSource, .commonModes)
                CGEvent.tapEnable(tap: mouse, enable: true)
                if CGEvent.tapIsEnabled(tap: mouse) {
                    lock.lock()
                    if !cancelled && !stopping {
                        pointerObservation?.set(true)
                    }
                    lock.unlock()
                } else {
                    log.record(.mouseTapUnavailable)
                    pointerObservation?.set(false)
                }
            }
            CGEvent.tapEnable(tap: keyboard, enable: true)
            ready.signal()

            lock.lock()
            let isCancelled = cancelled
            lock.unlock()
            guard !isCancelled else { return }
            CFRunLoopRun()
        }
        thread.name = "\(AppIdentity.bundleID).tap"

        lock.lock()
        keyboardTap = keyboard
        mouseTap = mouse
        self.thread = thread
        exitSemaphore = exited
        lock.unlock()
        thread.start()

        guard ready.wait(timeout: .now() + 2) == .success else {
            teardownAfterFailedStart(keyboard: keyboard, mouse: mouse, exited: exited)
            return false
        }

        lock.lock()
        let started = tapRunLoop != nil && !cancelled && !stopping
        if started {
            running = true
            starting = false
        }
        lock.unlock()
        guard started else {
            teardownAfterFailedStart(keyboard: keyboard, mouse: mouse, exited: exited)
            return false
        }
        return true
    }

    /// `stop()` нельзя вызывать с очереди возврата и из обработчика перехвата:
    /// он ждёт выхода потока и завершающей отправки остатка.
    public func stop() {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        pointerObservation?.set(false)

        lock.lock()
        stopping = true
        cancelled = true
        let keyboard = keyboardTap
        let mouse = mouseTap
        let runLoop = tapRunLoop
        let exited = exitSemaphore
        lock.unlock()
        pointerObservation?.set(false)

        if let keyboard {
            CGEvent.tapEnable(tap: keyboard, enable: false)
        }
        if let mouse {
            CGEvent.tapEnable(tap: mouse, enable: false)
        }
        if let runLoop {
            CFRunLoopStop(runLoop)
        }
        if let exited,
           exited.wait(timeout: .now() + 2) == .timedOut {
            log.record(.tapStopTimedOut)
        }
        if let keyboard {
            CFMachPortInvalidate(keyboard)
        }
        if let mouse {
            CFMachPortInvalidate(mouse)
        }

        // Координатор останавливаем сразу, не на очереди возврата: служба
        // должна перейти в `stopped` немедленно, даже если очередь застряла.
        let held = pipeline.stop()

        // Завершающая отправка остатка идёт на очереди возврата, но ждём её
        // не дольше секунды: аварийная остановка не должна зависеть от
        // работоспособности отказавшего исполнителя. Порядок между остатком
        // очереди и клавишами, физически нажатыми в момент остановки, на этом
        // аварийном пути не гарантируется: такие клавиши могут пройти раньше.
        let finished = stopGate.run(timeoutMs: 1000, on: releaseQueue) {
            for item in held {
                Self.post(item, marker: EventMarker.typedByUs)
            }
        }
        if !finished {
            log.record(.finalReleaseTimedOut)
        }

        lock.lock()
        keyboardTap = nil
        mouseTap = nil
        tapRunLoop = nil
        keyboardSource = nil
        mouseSource = nil
        thread = nil
        exitSemaphore = nil
        running = false
        starting = false
        stopping = false
        lock.unlock()
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running && !starting && !stopping && !cancelled
    }

    private func teardownAfterFailedStart(
        keyboard: CFMachPort,
        mouse: CFMachPort?,
        exited: DispatchSemaphore
    ) {
        lock.lock()
        cancelled = true
        lock.unlock()
        pointerObservation?.set(false)

        CGEvent.tapEnable(tap: keyboard, enable: false)
        if let mouse {
            CGEvent.tapEnable(tap: mouse, enable: false)
        }
        lock.lock()
        let runLoop = tapRunLoop
        lock.unlock()
        if let runLoop {
            CFRunLoopStop(runLoop)
        }
        _ = exited.wait(timeout: .now() + 2)
        CFMachPortInvalidate(keyboard)
        if let mouse {
            CFMachPortInvalidate(mouse)
        }

        lock.lock()
        keyboardTap = nil
        mouseTap = nil
        tapRunLoop = nil
        keyboardSource = nil
        mouseSource = nil
        thread = nil
        exitSemaphore = nil
        running = false
        starting = false
        stopping = false
        lock.unlock()
    }

    // MARK: - Возврат задержанных нажатий

    public func requestRelease() {
        releaseQueue.async { [self] in
            releaseHeld()
        }
    }

    private func releaseHeld() {
        while true {
            let (generation, events) = pipeline.takeHeldBatch()
            if events.isEmpty {
                return
            }
            for item in events {
                // Смена программы могла обезвредить порцию, пока она ждала
                // очереди: остаток не отправляем, иначе он попадёт чужому
                // адресату.
                if pipeline.isDiscarded(generation: generation) {
                    return
                }
                // Раскладка при возврате берётся та же, что сейчас в кэше:
                // если она успела смениться, правило достоверности сбросит
                // буфер — это ожидаемо и безопасно.
                Self.post(item, marker: EventMarker.released(generation: generation))
            }
        }
    }

    private static func post(_ item: HeldEvent, marker: Int64) {
        guard CFGetTypeID(item.payload) == CGEvent.typeID else {
            return
        }
        let event = item.payload as! CGEvent
        event.setIntegerValueField(.eventSourceUserData, value: marker)
        event.post(tap: .cgSessionEventTap)
    }

    // MARK: - Обработчик

    fileprivate func handle(
        type: CGEventType,
        event: CGEvent,
        context: TapContext
    ) -> Unmanaged<CGEvent>? {
        lock.lock()
        let active = running && !stopping && !cancelled
        let disabledMouseTap = (type == .tapDisabledByTimeout || type == .tapDisabledByUserInput)
            && context.tap != nil && context.tap === mouseTap
        lock.unlock()
        guard active else {
            // Перехват мыши отключён, пока служба не работает (запуск или остановка):
            // включать его здесь некому, поэтому наблюдения за щелчками нет.
            if disabledMouseTap {
                pointerObservation?.set(false)
            }
            // Останавливаемся или уже остановлены: событие идёт как есть,
            // координатор не вызывается.
            return Unmanaged.passUnretained(event)
        }

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock()
            let stillActive = running && !stopping && !cancelled
            let isMouseTap = context.tap != nil && mouseTap != nil && context.tap === mouseTap
            lock.unlock()
            guard stillActive else {
                return Unmanaged.passUnretained(event)
            }
            if isMouseTap {
                pointerObservation?.set(false)
            }
            if let tap = context.tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            _ = pipeline.handle(
                .observationInterrupted,
                origin: .user,
                makeHeld: { HeldEvent(payload: NSObject()) }
            )
            let count = interruptions.record(atMs: Self.nowMs())
            onInterrupted(count)
            if isMouseTap {
                let enabled = context.tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false
                lock.lock()
                let activeNow = running && !stopping && !cancelled
                let restored = enabled && activeNow
                if restored {
                    pointerObservation?.set(true)
                }
                lock.unlock()
                if !restored {
                    log.record(.mouseTapUnavailable)
                }
            }
            return Unmanaged.passUnretained(event)
        }

        let origin = EventMarker.origin(of: event)
        if origin == .typedByUs {
            return Unmanaged.passUnretained(event)
        }

        let currentLayout = layoutCache.current
        guard let input = CGEventTranslator.translate(
            type: type,
            event: event,
            currentLayout: currentLayout
        ) else {
            return Unmanaged.passUnretained(event)
        }

        // Состояние могло смениться, пока событие разбиралось: после остановки
        // координатор больше не вызывается.
        lock.lock()
        let stillActive = running && !stopping && !cancelled
        lock.unlock()
        guard stillActive else {
            return Unmanaged.passUnretained(event)
        }

        let eventOrigin: EventOrigin
        switch origin {
        case .released(let releasedGeneration):
            // Раскладка для возвращённого события — текущая из кэша; при её
            // смене буфер сбросится по правилу достоверности.
            eventOrigin = .released(generation: releasedGeneration)
        case .user, .typedByUs:
            eventOrigin = .user
        }

        let disposition = pipeline.handle(
            input,
            origin: eventOrigin,
            makeHeld: {
                // Копию забирает координатор; исходное событие остаётся за перехватом.
                HeldEvent(payload: event.copy() ?? event)
            }
        )

        // Событие мышиного перехвата всегда возвращается как есть: щелчок
        // нужен только для сброса буфера координатором.
        if Self.isMouse(type) {
            return Unmanaged.passUnretained(event)
        }

        switch disposition {
        case .pass:
            return Unmanaged.passUnretained(event)
        case .swallow, .hold:
            return nil
        }
    }

    private static func mask(for types: [CGEventType]) -> CGEventMask {
        types.reduce(CGEventMask(0)) { mask, type in
            mask | (CGEventMask(1) << CGEventMask(type.rawValue))
        }
    }

    private static func isMouse(_ type: CGEventType) -> Bool {
        type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown
    }

    private static func nowMs() -> UInt64 {
        DispatchTime.now().uptimeNanoseconds / 1_000_000
    }
}

/// Контекст обработчика: тап создаётся до того, как известен порт, поэтому
/// порт кладётся сюда сразу после создания и до включения перехвата.
/// `@unchecked Sendable`: меняется только до старта потока перехвата.
private final class TapContext: @unchecked Sendable {
    unowned let monitor: EventTapMonitor
    private(set) var tap: CFMachPort?

    init(monitor: EventTapMonitor) {
        self.monitor = monitor
    }

    func attach(tap: CFMachPort) {
        self.tap = tap
    }
}

/// Функция C без захвата контекста: объект приходит через `userInfo`.
private func eventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else {
        return Unmanaged.passUnretained(event)
    }
    let context = Unmanaged<TapContext>
        .fromOpaque(userInfo)
        .takeUnretainedValue()
    return context.monitor.handle(type: type, event: event, context: context)
}
