import Foundation
import Testing
@testable import RaskladkaApplication
import RaskladkaDomain
import RaskladkaTestSupport

private let abc = Fixture.layout("ABC")
private let russianWin = Fixture.layout("RussianWin")

private func key(_ character: Character, in layout: KeyboardLayout = abc) -> InputEvent {
    guard let stroke = layout.stroke(for: character) else {
        preconditionFailure("В раскладке \(layout.name) нет символа «\(character)»")
    }
    let shift = stroke.level == .shift || stroke.level == .shiftCaps
    return .key(press(stroke.keyCode, layout: layout, shift: shift))
}

private let hotkeyDown = InputEvent.key(press(.f18, layout: abc))
private let hotkeyUp = InputEvent.keyUp(.f18)

/// Событие, которое «программа» доставила в поле ввода; в журнале — только метка.
private final class TapMarker: @unchecked Sendable {
    let label: String
    let event: InputEvent

    init(label: String, event: InputEvent) {
        self.label = label
        self.event = event
    }
}

private func makeHeld(_ marker: TapMarker) -> HeldEvent {
    HeldEvent(payload: marker)
}

private struct PipelineWorld {
    let pipeline: InputPipeline
    let scheduler: FakeScheduler
    let handler: FakeHandler
    let releaser: FakeReleaser
    let watchdog: FakeWatchdog
    let eventLog: FakeEventLog
}

private func makeWorld(
    immediate: Bool = true,
    outcome: HotkeyOutcome = .nothingSelected,
    settings: Settings = Settings(),
    pair: LayoutPair? = Fixture.abcWin,
    sounds: SoundPlayer? = nil,
    holdLimitMs: Int = 1500,
    drainLimitMs: Int = 1000
) -> PipelineWorld {
    let scheduler = FakeScheduler(immediate: immediate)
    let handler = FakeHandler(outcome: outcome)
    let releaser = FakeReleaser()
    let watchdog = FakeWatchdog()
    let eventLog = FakeEventLog()
    let pipeline = InputPipeline(
        handler: handler,
        scheduler: scheduler,
        watchdog: watchdog,
        log: eventLog,
        sounds: sounds,
        holdLimitMs: holdLimitMs,
        drainLimitMs: drainLimitMs
    )
    pipeline.update(settings: settings)
    pipeline.update(layouts: Fixture.layouts, pair: pair)
    pipeline.attach(releaser: releaser)
    _ = pipeline.resume()
    return PipelineWorld(
        pipeline: pipeline,
        scheduler: scheduler,
        handler: handler,
        releaser: releaser,
        watchdog: watchdog,
        eventLog: eventLog
    )
}

/// Модель адаптера перехвата: все callback проходят через одну последовательную
/// очередь, а очередь возврата лишь ставит в неё «отправленные» события. Так
/// журнал пишется в порядке фактического прохождения через перехват.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class ModelTap: HeldInputReleaser, @unchecked Sendable {
    private let pipeline: InputPipeline
    private let callbackQueue: DispatchQueue?
    private let lock = NSLock()
    private var journalStorage: [String] = []
    private var holdCountStorage = 0
    private var releasing = false
    private var needsAgain = false

    init(pipeline: InputPipeline, queue: DispatchQueue? = nil) {
        self.pipeline = pipeline
        self.callbackQueue = queue
    }

    var journal: [String] {
        lock.lock()
        defer { lock.unlock() }
        return journalStorage
    }

    var holdCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return holdCountStorage
    }

    @discardableResult
    func send(_ marker: TapMarker, origin: EventOrigin = .user) -> Disposition? {
        if let callbackQueue {
            callbackQueue.async { [self] in
                _ = deliver(marker, origin: origin)
            }
            return nil
        }
        return deliver(marker, origin: origin)
    }

    func requestRelease() {
        if let callbackQueue {
            callbackQueue.async { [self] in
                releaseAll()
            }
        } else {
            releaseAll()
        }
    }

    private func deliver(_ marker: TapMarker, origin: EventOrigin) -> Disposition {
        let disposition = pipeline.handle(
            marker.event,
            origin: origin,
            makeHeld: { makeHeld(marker) }
        )
        switch disposition {
        case .pass:
            record(marker.label)
        case .hold:
            countHold()
        case .swallow:
            break
        }
        return disposition
    }

    private func releaseAll() {
        lock.lock()
        if releasing {
            needsAgain = true
            lock.unlock()
            return
        }
        releasing = true
        lock.unlock()

        while true {
            let batch = pipeline.takeHeldBatch()
            if batch.events.isEmpty {
                lock.lock()
                if needsAgain {
                    needsAgain = false
                    lock.unlock()
                    continue
                }
                releasing = false
                lock.unlock()
                return
            }
            for held in batch.events {
                guard let marker = held.payload as? TapMarker else { continue }
                let disposition = pipeline.handle(
                    marker.event,
                    origin: .released(generation: batch.generation),
                    makeHeld: { makeHeld(marker) }
                )
                switch disposition {
                case .pass:
                    record(marker.label)
                case .hold:
                    countHold()
                case .swallow:
                    break
                }
            }
        }
    }

    private func record(_ label: String) {
        lock.lock()
        journalStorage.append(label)
        lock.unlock()
    }

    private func countHold() {
        lock.lock()
        holdCountStorage += 1
        lock.unlock()
    }
}

private struct TapWorld {
    let pipeline: InputPipeline
    let scheduler: FakeScheduler
    let handler: FakeHandler
    let watchdog: FakeWatchdog
    let tap: ModelTap
}

private func makeTapWorld(
    immediate: Bool = false,
    releaseQueue: DispatchQueue? = nil
) -> TapWorld {
    let scheduler = FakeScheduler(immediate: immediate)
    let handler = FakeHandler(outcome: .nothingSelected)
    let watchdog = FakeWatchdog()
    let pipeline = InputPipeline(
        handler: handler,
        scheduler: scheduler,
        watchdog: watchdog,
        log: FakeEventLog()
    )
    pipeline.update(settings: Settings())
    pipeline.update(layouts: Fixture.layouts, pair: Fixture.abcWin)
    let tap = ModelTap(pipeline: pipeline, queue: releaseQueue)
    pipeline.attach(releaser: tap)
    _ = pipeline.resume()
    return TapWorld(
        pipeline: pipeline,
        scheduler: scheduler,
        handler: handler,
        watchdog: watchdog,
        tap: tap
    )
}

private func type(_ text: String, in world: PipelineWorld) {
    for character in text {
        let marker = TapMarker(label: String(character), event: key(character))
        _ = world.pipeline.handle(marker.event, origin: .user, makeHeld: { makeHeld(marker) })
    }
}

private func type(_ text: String, in world: TapWorld) {
    for character in text {
        _ = world.tap.send(TapMarker(label: String(character), event: key(character)))
    }
}

private func trigger(_ pipeline: InputPipeline) -> Disposition {
    let marker = TapMarker(label: "hotkey", event: hotkeyDown)
    return pipeline.handle(marker.event, origin: .user, makeHeld: { makeHeld(marker) })
}

/// Планировщик на настоящей последовательной очереди с задержкой 1–2 мс.
/// `@unchecked Sendable`: неизменяемое значение поверх `DispatchQueue`.
private final class DelayedScheduler: ConversionScheduler, @unchecked Sendable {
    private let queue: DispatchQueue

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    func schedule(_ work: @escaping @Sendable () -> Void) {
        let delay = Int.random(in: 1...2)
        queue.asyncAfter(deadline: .now() + .milliseconds(delay)) {
            work()
        }
    }
}

/// Планировщик, который при вызове входит в `isIdle`: под замком это была бы
/// гарантированная взаимная блокировка.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class LockProbeScheduler: ConversionScheduler, @unchecked Sendable {
    weak var pipeline: InputPipeline?
    private let lock = NSLock()
    private var pending: [@Sendable () -> Void] = []
    private var called = false

    var wasCalled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return called
    }

    func schedule(_ work: @escaping @Sendable () -> Void) {
        _ = pipeline?.isIdle
        lock.lock()
        called = true
        pending.append(work)
        lock.unlock()
    }

    func runPending() {
        while true {
            lock.lock()
            guard !pending.isEmpty else {
                lock.unlock()
                return
            }
            let work = pending.removeFirst()
            lock.unlock()
            work()
        }
    }
}

/// Сторож с той же проверкой повторного входа.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class LockProbeWatchdog: WatchdogScheduler, @unchecked Sendable {
    weak var pipeline: InputPipeline?
    private let lock = NSLock()
    private var called = false

    var wasCalled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return called
    }

    func schedule(afterMs: Int, _ work: @escaping @Sendable () -> Void) {
        _ = pipeline?.isIdle
        lock.lock()
        called = true
        lock.unlock()
    }
}

/// Адаптер возврата с той же проверкой повторного входа.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class LockProbeReleaser: HeldInputReleaser, @unchecked Sendable {
    weak var pipeline: InputPipeline?
    private let lock = NSLock()
    private var called = false

    var wasCalled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return called
    }

    func requestRelease() {
        _ = pipeline?.isIdle
        lock.lock()
        called = true
        lock.unlock()
    }
}

/// Советчик с заданным ответом и журналом запросов.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class FakeAutoAdvisor: AutoAdvising, @unchecked Sendable {
    private let lock = NSLock()
    private var storedDecision: AutoDecision?
    private var storedQueries: [AutoQuery] = []
    private var storedOnAdvise: (@Sendable (AutoQuery) -> Void)?

    init(
        decision: AutoDecision? = nil,
        onAdvise: (@Sendable (AutoQuery) -> Void)? = nil
    ) {
        self.storedDecision = decision
        self.storedOnAdvise = onAdvise
    }

    var decision: AutoDecision? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storedDecision
        }
        set {
            lock.lock()
            storedDecision = newValue
            lock.unlock()
        }
    }

    var queries: [AutoQuery] {
        lock.lock()
        defer { lock.unlock() }
        return storedQueries
    }

    var onAdvise: (@Sendable (AutoQuery) -> Void)? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storedOnAdvise
        }
        set {
            lock.lock()
            storedOnAdvise = newValue
            lock.unlock()
        }
    }

    func advise(_ query: AutoQuery) -> AutoDecision? {
        lock.lock()
        storedQueries.append(query)
        let decision = storedDecision
        let callback = storedOnAdvise
        lock.unlock()
        callback?(query)
        return decision
    }
}

/// Исполнитель автоисправлений, записывающий запросы.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class FakeAutoApplier: AutoApplying, @unchecked Sendable {
    private let lock = NSLock()
    private var storedRequests: [AutoApplyRequest] = []
    private var storedOutcome: HotkeyOutcome = .autoSkipped(.cancelled)
    private var storedHandler: (@Sendable (AutoApplyRequest) -> HotkeyOutcome)?

    var outcome: HotkeyOutcome {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storedOutcome
        }
        set {
            lock.lock()
            storedOutcome = newValue
            lock.unlock()
        }
    }

    var handler: (@Sendable (AutoApplyRequest) -> HotkeyOutcome)? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storedHandler
        }
        set {
            lock.lock()
            storedHandler = newValue
            lock.unlock()
        }
    }

    var requests: [AutoApplyRequest] {
        lock.lock()
        defer { lock.unlock() }
        return storedRequests
    }

    func run(_ request: AutoApplyRequest, token: OperationToken) -> HotkeyOutcome {
        lock.lock()
        storedRequests.append(request)
        let handler = storedHandler
        let outcome = storedOutcome
        lock.unlock()
        return handler?(request) ?? outcome
    }
}

/// Немедленный планировщик советчика.
private struct ImmediateLatestScheduler: LatestOnlyScheduling, Sendable {
    func submitLatest(_ work: @escaping @Sendable () -> Void) {
        work()
    }
}

/// Планировщик советчика с ручным запуском: копит работу до `runPending()`.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class ManualLatestScheduler: LatestOnlyScheduling, @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [@Sendable () -> Void] = []

    var pendingCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return pending.count
    }

    func submitLatest(_ work: @escaping @Sendable () -> Void) {
        lock.lock()
        pending.append(work)
        lock.unlock()
    }

    func runPending() {
        while true {
            lock.lock()
            guard !pending.isEmpty else {
                lock.unlock()
                return
            }
            let work = pending.removeFirst()
            lock.unlock()
            work()
        }
    }
}

private struct AutoPipelineWorld {
    let pipeline: InputPipeline
    let advisor: FakeAutoAdvisor
    let applier: FakeAutoApplier
    let clock: FakeClock
    let exceptions: SessionExceptions
    let scheduler: FakeScheduler
    let watchdog: FakeWatchdog
}

private func makeAutoWorld(
    settings: Settings,
    decision: AutoDecision? = nil,
    clock: FakeClock = FakeClock(),
    onAdvise: (@Sendable (AutoQuery) -> Void)? = nil
) -> AutoPipelineWorld {
    let scheduler = FakeScheduler(immediate: true)
    let watchdog = FakeWatchdog()
    let exceptions = SessionExceptions()
    let advisor = FakeAutoAdvisor(decision: decision, onAdvise: onAdvise)
    let applier = FakeAutoApplier()
    let pipeline = InputPipeline(
        handler: FakeHandler(),
        scheduler: scheduler,
        watchdog: watchdog,
        log: FakeEventLog(),
        auto: AutoSupport(
            advisor: advisor,
            applier: applier,
            scheduler: ImmediateLatestScheduler(),
            exceptions: exceptions,
            clock: clock
        )
    )
    pipeline.update(settings: settings)
    pipeline.update(layouts: Fixture.layouts, pair: Fixture.abcWin)
    pipeline.contextChanged(frontmostBundleID: "com.example.app")
    pipeline.attach(releaser: FakeReleaser())
    _ = pipeline.resume()
    return AutoPipelineWorld(
        pipeline: pipeline,
        advisor: advisor,
        applier: applier,
        clock: clock,
        exceptions: exceptions,
        scheduler: scheduler,
        watchdog: watchdog
    )
}

private func typeAuto(
    _ text: String,
    in world: AutoPipelineWorld,
    layout: KeyboardLayout = abc
) {
    for character in text {
        let event: InputEvent
        if character == " " {
            event = .key(press(.space, layout: layout))
        } else {
            event = key(character, in: layout)
        }
        let marker = TapMarker(label: String(character), event: event)
        _ = world.pipeline.handle(
            marker.event,
            origin: .user,
            makeHeld: { makeHeld(marker) }
        )
    }
}

/// Счётчик вызовов `onLayoutCorrected`; внутри входа проверяет `isIdle`,
/// чтобы поймать вызов под замком.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class LayoutCorrectedProbe: @unchecked Sendable {
    private let lock = NSLock()
    weak var pipeline: InputPipeline?
    private var storage: [(from: LayoutID, to: LayoutID)] = []
    private var idleChecks = 0

    var calls: [(from: LayoutID, to: LayoutID)] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    var idleCheckCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return idleChecks
    }

    func record(from: LayoutID, to: LayoutID) {
        _ = pipeline?.isIdle
        lock.lock()
        idleChecks += 1
        storage.append((from: from, to: to))
        lock.unlock()
    }
}

/// Поддельный ответ системы о раскладке; внутри вызова проверяет `isIdle`,
/// чтобы поймать обращение под замком.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class FakeSystemLayoutProbe: SystemLayoutProbe, @unchecked Sendable {
    private let lock = NSLock()
    weak var pipeline: InputPipeline?
    private var response: LayoutID?
    private var storage: [Int] = []
    private var idleChecks = 0
    private var storedOnCall: (@Sendable () -> Void)?

    init(response: LayoutID?) {
        self.response = response
    }

    var calls: [Int] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    var idleCheckCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return idleChecks
    }

    var onCall: (@Sendable () -> Void)? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storedOnCall
        }
        set {
            lock.lock()
            storedOnCall = newValue
            lock.unlock()
        }
    }

    func currentLayout(waitingUpToMs limit: Int) -> LayoutID? {
        _ = pipeline?.isIdle
        lock.lock()
        storage.append(limit)
        idleChecks += 1
        let value = response
        let callback = storedOnCall
        lock.unlock()
        callback?()
        return value
    }
}

/// Счётчик вызовов `onStalled`.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class StallProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var calls: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func record() {
        lock.lock()
        value += 1
        lock.unlock()
    }
}

@Suite("InputPipeline")
struct InputPipelineTests {
    @Test("оболочка выполняет эффекты: очередь, сторож и возврат")
    func performsEffects() throws {
        let world = makeWorld(immediate: false)
        type("ghbdtn", in: world)

        #expect(trigger(world.pipeline) == .swallow)
        #expect(world.scheduler.scheduledCount == 1)
        #expect(world.scheduler.pendingCount == 1)
        #expect(world.watchdog.delays == [1500])

        let held = TapMarker(label: "x", event: key("x"))
        #expect(world.pipeline.handle(held.event, origin: .user, makeHeld: { makeHeld(held) }) == .hold)

        world.scheduler.runPending()

        #expect(world.handler.requests.count == 1)
        let request = try #require(world.handler.requests.first)
        #expect(request.buffer.keys.map(\.text).joined() == "ghbdtn")
        #expect(request.pair == Fixture.abcWin)
        #expect(world.releaser.calls == 1)
        #expect(world.watchdog.delays.contains(1000))
        #expect(world.pipeline.takeHeldBatch().events.count == 1)
    }

    @Test("сторож с ручным запуском освобождает зависшую операцию")
    func manualWatchdogReleasesHeld() {
        let world = makeTapWorld()
        type("ghbdtn", in: world)
        _ = world.tap.send(TapMarker(label: "hotkey", event: hotkeyDown))

        let held = TapMarker(label: "a", event: key("a"))
        #expect(world.tap.send(held) == .hold)
        #expect(world.watchdog.delays == [1500])

        world.watchdog.fireNext()

        #expect(world.tap.journal.last == "a")
        #expect(world.pipeline.isIdle)
        #expect(world.pipeline.takeHeldBatch().events.isEmpty)
    }

    @Test("сохранность и порядок: задержанные x, y, z возвращаются ровно один раз")
    func deterministicOrdering() {
        let world = makeTapWorld()
        type("ghbdtn", in: world)
        _ = world.tap.send(TapMarker(label: "hotkey", event: hotkeyDown))

        #expect(world.tap.send(TapMarker(label: "x", event: key("x"))) == .hold)
        #expect(world.tap.send(TapMarker(label: "y", event: key("y"))) == .hold)
        #expect(world.tap.send(TapMarker(label: "z", event: key("z"))) == .hold)
        #expect(!world.tap.journal.contains("x"))

        world.scheduler.runPending()

        let delivered = world.tap.journal.filter { ["x", "y", "z"].contains($0) }
        #expect(delivered == ["x", "y", "z"])
        #expect(world.pipeline.isIdle)
    }

    @Test("под замком не вызываются порты: планировщик, сторож и возврат входят в isIdle")
    func portsAreCalledOutsideLock() {
        let scheduler = LockProbeScheduler()
        let watchdog = LockProbeWatchdog()
        let releaser = LockProbeReleaser()
        let pipeline = InputPipeline(
            handler: FakeHandler(outcome: .nothingSelected),
            scheduler: scheduler,
            watchdog: watchdog,
            log: FakeEventLog()
        )
        pipeline.update(layouts: Fixture.layouts, pair: Fixture.abcWin)
        pipeline.attach(releaser: releaser)
        _ = pipeline.resume()
        scheduler.pipeline = pipeline
        watchdog.pipeline = pipeline
        releaser.pipeline = pipeline

        let semaphore = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            for character in "ghbdtn" {
                let marker = TapMarker(label: String(character), event: key(character))
                _ = pipeline.handle(marker.event, origin: .user, makeHeld: { makeHeld(marker) })
            }
            _ = pipeline.handle(
                hotkeyDown,
                origin: .user,
                makeHeld: { HeldEvent(payload: NSObject()) }
            )
            let held = TapMarker(label: "a", event: key("a"))
            _ = pipeline.handle(held.event, origin: .user, makeHeld: { makeHeld(held) })
            scheduler.runPending()
            semaphore.signal()
        }

        #expect(semaphore.wait(timeout: .now() + 5) == .success)
        #expect(scheduler.wasCalled)
        #expect(watchdog.wasCalled)
        #expect(releaser.wasCalled)
    }

    @Test("система спрашивается на спорном нажатии, onLayoutCorrected вне замка")
    func layoutCorrectedCallbackRunsOutsideLock() throws {
        let systemProbe = FakeSystemLayoutProbe(response: russianWin.id)
        let corrected = LayoutCorrectedProbe()
        let pipeline = InputPipeline(
            handler: FakeHandler(outcome: .nothingSelected),
            scheduler: FakeScheduler(immediate: true),
            watchdog: FakeWatchdog(),
            log: FakeEventLog(),
            systemLayout: systemProbe,
            onLayoutCorrected: { from, to in
                corrected.record(from: from, to: to)
            }
        )
        pipeline.update(settings: Settings())
        pipeline.update(layouts: Fixture.layouts, pair: Fixture.abcWin)
        pipeline.update(currentLayout: abc.id)
        pipeline.attach(releaser: FakeReleaser())
        _ = pipeline.resume()
        systemProbe.pipeline = pipeline
        corrected.pipeline = pipeline

        // Нажатие без спора систему не спрашивает.
        let plain = key("a", in: abc)
        let plainMarker = TapMarker(label: "a", event: plain)
        _ = pipeline.handle(plain, origin: .user, makeHeld: { makeHeld(plainMarker) })
        #expect(systemProbe.calls.isEmpty)
        #expect(corrected.calls.isEmpty)

        let stroke = try #require(russianWin.stroke(for: "е"))
        let event = InputEvent.key(press(stroke.keyCode, text: "е", layout: abc))
        let marker = TapMarker(label: "е", event: event)
        _ = pipeline.handle(event, origin: .user, makeHeld: { makeHeld(marker) })

        #expect(systemProbe.calls == [30])
        #expect(systemProbe.idleCheckCount == 1)
        #expect(corrected.calls.count == 1)
        #expect(corrected.calls.first?.from == abc.id)
        #expect(corrected.calls.first?.to == russianWin.id)
        #expect(corrected.idleCheckCount == 1)
        #expect(pipeline.bufferSnapshot.keys.last?.layout == russianWin.id)
        #expect(pipeline.bufferSnapshot.keys.last?.text == "е")

        // Следующее нажатие без спора снова не спрашивает систему.
        let russian = key("р", in: russianWin)
        let russianMarker = TapMarker(label: "р", event: russian)
        _ = pipeline.handle(russian, origin: .user, makeHeld: { makeHeld(russianMarker) })
        #expect(systemProbe.calls.count == 1)
    }

    @Test("probe завершает автооценку во время ожидания: старая эпоха отвергается")
    func probeCompletesStaleAutoEvaluation() throws {
        var settings = Settings()
        settings.autoYo = true
        let keys = typed("ghbdtn ", in: abc)
        let replacement = try #require(
            TypedWordConversion().replacement(
                for: WordSegment(range: 0..<keys.count, keys: keys),
                pair: Fixture.abcWin
            )
        )
        let decision = AutoDecision.switchLayout(replacement, originalCore: "ghbdtn")
        let autoScheduler = ManualLatestScheduler()
        let autoAdvisor = FakeAutoAdvisor(decision: decision)
        let autoApplier = FakeAutoApplier()
        let systemProbe = FakeSystemLayoutProbe(response: abc.id)
        let pipeline = InputPipeline(
            handler: FakeHandler(outcome: .nothingSelected),
            scheduler: FakeScheduler(immediate: true),
            watchdog: FakeWatchdog(),
            log: FakeEventLog(),
            auto: AutoSupport(
                advisor: autoAdvisor,
                applier: autoApplier,
                scheduler: autoScheduler,
                exceptions: SessionExceptions(),
                clock: FakeClock()
            ),
            systemLayout: systemProbe
        )
        pipeline.update(settings: settings)
        pipeline.update(layouts: Fixture.layouts, pair: Fixture.abcWin)
        pipeline.update(currentLayout: abc.id)
        pipeline.contextChanged(frontmostBundleID: "com.example.app")
        pipeline.attach(releaser: FakeReleaser())
        #expect(pipeline.resume())

        for character in "ghbdtn " {
            let event: InputEvent = character == " "
                ? .key(press(.space, layout: abc))
                : key(character, in: abc)
            let marker = TapMarker(label: String(character), event: event)
            _ = pipeline.handle(event, origin: .user, makeHeld: { makeHeld(marker) })
        }
        #expect(autoScheduler.pendingCount == 1)
        #expect(autoAdvisor.queries.isEmpty)

        systemProbe.onCall = { autoScheduler.runPending() }
        let stroke = try #require(russianWin.stroke(for: "е"))
        let disputed = InputEvent.key(press(stroke.keyCode, text: "е", layout: abc))
        let marker = TapMarker(label: "е", event: disputed)
        let disposition = pipeline.handle(
            disputed,
            origin: .user,
            makeHeld: { makeHeld(marker) }
        )

        #expect(disposition == .pass)
        #expect(systemProbe.calls == [30])
        #expect(autoAdvisor.queries.count == 1)
        #expect(autoApplier.requests.isEmpty)
        #expect(pipeline.isIdle)
        #expect(pipeline.bufferSnapshot.keys.map(\.text).joined() == "ghbdtn t")
    }

    @Test("resume без подключённого адаптера возврата невозможен")
    func resumeRequiresReleaser() {
        let pipeline = InputPipeline(
            handler: FakeHandler(),
            scheduler: FakeScheduler(immediate: true),
            watchdog: FakeWatchdog(),
            log: FakeEventLog()
        )
        pipeline.update(settings: Settings())
        pipeline.update(layouts: Fixture.layouts, pair: Fixture.abcWin)

        #expect(pipeline.resume() == false)
        #expect(!pipeline.isIdle)

        pipeline.attach(releaser: FakeReleaser())
        #expect(pipeline.resume() == true)
        #expect(pipeline.isIdle)
    }

    @Test("эффект stalled вызывает onStalled")
    func stalledEffectCallsHandler() {
        let scheduler = FakeScheduler(immediate: false)
        let watchdog = FakeWatchdog()
        let probe = StallProbe()
        let pipeline = InputPipeline(
            handler: FakeHandler(outcome: .nothingSelected),
            scheduler: scheduler,
            watchdog: watchdog,
            log: FakeEventLog(),
            onStalled: { probe.record() }
        )
        pipeline.update(settings: Settings())
        pipeline.update(layouts: Fixture.layouts, pair: Fixture.abcWin)
        pipeline.attach(releaser: FakeReleaser())
        _ = pipeline.resume()

        for character in "ghbdtn" {
            let marker = TapMarker(label: String(character), event: key(character))
            _ = pipeline.handle(marker.event, origin: .user, makeHeld: { makeHeld(marker) })
        }
        #expect(trigger(pipeline) == .swallow)

        let held = TapMarker(label: "a", event: key("a"))
        _ = pipeline.handle(held.event, origin: .user, makeHeld: { makeHeld(held) })
        scheduler.runPending()

        let second = TapMarker(label: "b", event: key("b"))
        _ = pipeline.handle(second.event, origin: .user, makeHeld: { makeHeld(second) })

        // Сначала просроченный сторож операции (безвреден), затем сторож возврата
        // переводит в flushing и сторож передачи остатка даёт `.stalled`.
        watchdog.fireAll()

        #expect(probe.calls == 1)
    }

    @Test("сохранность под нагрузкой: не меньше 50 операций и 20 с задержанными")
    func loadPreservesEveryKey() {
        for _ in 0..<3 {
            let conversionQueue = DispatchQueue(label: "raskladka.test.conversion")
            let callbackQueue = DispatchQueue(label: "raskladka.test.callback")
            let handler = FakeHandler(outcome: .nothingSelected)
            let pipeline = InputPipeline(
                handler: handler,
                scheduler: DelayedScheduler(queue: conversionQueue),
                watchdog: FakeWatchdog(),
                log: FakeEventLog()
            )
            pipeline.update(settings: Settings())
            pipeline.update(layouts: Fixture.layouts, pair: Fixture.abcWin)
            let tap = ModelTap(pipeline: pipeline, queue: callbackQueue)
            pipeline.attach(releaser: tap)
            #expect(pipeline.resume())

            let expected = (0..<5_000)
                .filter { $0 % 50 != 0 }
                .map { "k\($0)" }

            // Поток-«клавиатура» сдаёт группу нажатий и ненадолго уступает
            // очереди перевода, иначе все события попали бы в одну операцию.
            let keyboardDone = DispatchSemaphore(value: 0)
            DispatchQueue.global().async {
                for index in 0..<5_000 {
                    if index % 50 == 0 {
                        tap.send(TapMarker(label: "hotkey\(index)", event: hotkeyDown))
                    } else {
                        tap.send(TapMarker(label: "k\(index)", event: key("a")))
                    }
                    if index % 50 == 49 {
                        Thread.sleep(forTimeInterval: 0.003)
                    }
                }
                keyboardDone.signal()
            }
            #expect(keyboardDone.wait(timeout: .now() + 30) == .success)

            // Ждём не только `isIdle`, но и опустошения последовательной очереди
            // callback: журнал последнего события тоже должен быть записан.
            let deadline = Date().addingTimeInterval(20)
            while Date() < deadline {
                if pipeline.isIdle {
                    callbackQueue.sync {}
                    if pipeline.isIdle {
                        break
                    }
                }
                Thread.sleep(forTimeInterval: 0.005)
            }
            callbackQueue.sync {}

            #expect(pipeline.isIdle)
            #expect(tap.journal == expected)
            #expect(handler.requests.count >= 50)
            #expect(tap.holdCount >= 20)
        }
    }

    @Test("stop() возвращает задержанное и отменяет операцию")
    func stopReturnsHeld() {
        let world = makeWorld(immediate: false)
        type("ghbdtn", in: world)
        _ = trigger(world.pipeline)

        let held = TapMarker(label: "a", event: key("a"))
        #expect(world.pipeline.handle(held.event, origin: .user, makeHeld: { makeHeld(held) }) == .hold)

        let batch = world.pipeline.stop()
        #expect(batch.count == 1)
        #expect(!world.pipeline.isIdle)
        #expect(world.pipeline.takeHeldBatch().events.isEmpty)
        #expect(world.pipeline.resume())
        #expect(world.pipeline.isIdle)
    }

    @Test("эффект звука доходит до порта вне замка: отказ звучит один раз")
    func playsRefusedSound() {
        let sounds = FakeSoundPlayer()
        let world = makeWorld(outcome: .selectionRefused(.unverifiedField), sounds: sounds)
        type("ghbdtn", in: world)

        #expect(trigger(world.pipeline) == .swallow)
        #expect(sounds.cues == [.refused])
    }

    @Test("отпускание клавиши исправления проглатывается и без операции")
    func hotkeyReleaseSwallowed() {
        let world = makeWorld()
        #expect(world.pipeline.handle(hotkeyDown, origin: .user, makeHeld: { HeldEvent(payload: NSObject()) }) == .swallow)
        #expect(world.pipeline.handle(hotkeyUp, origin: .user, makeHeld: { HeldEvent(payload: NSObject()) }) == .swallow)
        #expect(world.pipeline.isIdle)
    }

    @Test("автоисправления: слово и пробел вызывают советчика и исполнителя")
    func autoEvaluationRunsAdvisorAndApplier() throws {
        var settings = Settings()
        settings.autoYo = true
        let keys = typed("ghbdtn ", in: abc)
        let replacement = try #require(
            TypedWordConversion().replacement(
                for: WordSegment(range: 0..<keys.count, keys: keys),
                pair: Fixture.abcWin
            )
        )
        let decision = AutoDecision.switchLayout(replacement, originalCore: "ghbdtn")
        let world = makeAutoWorld(settings: settings, decision: decision)

        typeAuto("ghbdtn ", in: world)

        #expect(world.advisor.queries.count == 1)
        #expect(world.applier.requests.count == 1)
        #expect(world.applier.requests.first?.action == .apply(decision))
        #expect(world.pipeline.isIdle)
    }

    @Test("автоисправления при auto == nil: ничего не вызывается и не падает")
    func autoNilDoesNothing() {
        var settings = Settings()
        settings.autoYo = true
        let pipeline = InputPipeline(
            handler: FakeHandler(),
            scheduler: FakeScheduler(immediate: true),
            watchdog: FakeWatchdog(),
            log: FakeEventLog()
        )
        pipeline.update(settings: settings)
        pipeline.update(layouts: Fixture.layouts, pair: Fixture.abcWin)
        pipeline.contextChanged(frontmostBundleID: "com.example.app")
        pipeline.attach(releaser: FakeReleaser())
        #expect(pipeline.resume())

        for character in "ghbdtn " {
            let event: InputEvent
            if character == " " {
                event = .key(press(.space, layout: abc))
            } else {
                event = key(character)
            }
            let marker = TapMarker(label: String(character), event: event)
            _ = pipeline.handle(
                marker.event,
                origin: .user,
                makeHeld: { makeHeld(marker) }
            )
        }

        #expect(pipeline.bufferSnapshot.keys.map(\.text).joined() == "ghbdtn ")
        #expect(pipeline.isIdle)
    }

    @Test("советчик позже 400 мс: решение не применяется")
    func staleAdviceIsDropped() throws {
        var settings = Settings()
        settings.autoYo = true
        let clock = FakeClock()
        let keys = typed("ghbdtn ", in: abc)
        let replacement = try #require(
            TypedWordConversion().replacement(
                for: WordSegment(range: 0..<keys.count, keys: keys),
                pair: Fixture.abcWin
            )
        )
        let decision = AutoDecision.switchLayout(replacement, originalCore: "ghbdtn")
        let world = makeAutoWorld(
            settings: settings,
            decision: decision,
            clock: clock,
            onAdvise: { _ in clock.advance(milliseconds: 401) }
        )

        typeAuto("ghbdtn ", in: world)

        #expect(world.advisor.queries.count == 1)
        #expect(world.applier.requests.isEmpty)
        #expect(world.pipeline.isIdle)
    }

    @Test("после autoTextUndone слово попадает в исключения сеанса")
    func autoTextUndoneAddsException() throws {
        var settings = Settings()
        settings.autoYo = true
        let correction = try #require(
            TextCorrection(
                expectedText: "еще ",
                insertText: "ещё ",
                switchTo: nil,
                restoreLayout: nil,
                kinds: [.yo]
            )
        )
        let decision = AutoDecision.text(correction, kind: .yo, originalCore: "еще")
        let world = makeAutoWorld(settings: settings, decision: decision)
        world.applier.handler = { request in
            switch request.action {
            case .apply(let decision):
                switch decision {
                case .text(let correction, let kind, let originalCore):
                    return .autoTextCorrected(
                        correction,
                        kind: kind,
                        originalCore: originalCore
                    )
                case .switchLayout:
                    return .autoSkipped(.cancelled)
                }
            case .undoText(let correction, let kind, let originalCore):
                return .autoTextUndone(kind: kind, originalCore: originalCore)
            }
        }

        typeAuto("еще ", in: world, layout: russianWin)
        #expect(world.applier.requests.count == 1)
        #expect(trigger(world.pipeline) == .swallow)
        #expect(world.applier.requests.count == 2)
        if world.applier.requests.count > 1,
           case .undoText = world.applier.requests[1].action {
            // Ожидаемая ветка отмены.
        } else {
            Issue.record("Вторая операция должна быть отменой текста")
        }
        #expect(world.exceptions.contains("еще"))
        #expect(world.exceptions.count == 1)
    }
}
