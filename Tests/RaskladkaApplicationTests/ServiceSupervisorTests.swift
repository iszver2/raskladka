import Foundation
import RaskladkaApplication
import RaskladkaDomain
import RaskladkaTestSupport
import Testing

private let abc = Fixture.layout("ABC")

private enum ServiceCall: Equatable, Sendable {
    case tapStart
    case tapStop
    case capsStatus
    case capsInstall
    case capsUninstall
}

/// Общий журнал вызовов подставных перехвата и Caps Lock.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class ServiceJournal: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [ServiceCall] = []

    func record(_ call: ServiceCall) {
        lock.lock()
        storage.append(call)
        lock.unlock()
    }

    var calls: [ServiceCall] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func reset() {
        lock.lock()
        storage.removeAll()
        lock.unlock()
    }

    /// Только запуск и остановка перехвата.
    var tapEvents: [ServiceCall] {
        calls.filter { $0 == .tapStart || $0 == .tapStop }
    }
}

/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class FakeTap: TapControlling, HeldInputReleaser, @unchecked Sendable {
    private let lock = NSLock()
    private let journal: ServiceJournal
    private var running = false
    private var startSucceeds = true
    /// Подставной `start` сам проверяет, что координатор уже принял настройки.
    var onStart: (@Sendable () -> Void)?

    /// Как настоящий перехват: после снятия собственных событий отдаёт остаток.
    var pipeline: InputPipeline?

    init(journal: ServiceJournal) {
        self.journal = journal
    }

    var startResult: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return startSucceeds
        }
        set {
            lock.lock()
            startSucceeds = newValue
            lock.unlock()
        }
    }

    func start() -> Bool {
        journal.record(.tapStart)
        lock.lock()
        let succeeds = startSucceeds
        let callback = onStart
        lock.unlock()
        guard succeeds else {
            return false
        }
        _ = callback?()
        lock.lock()
        running = true
        lock.unlock()
        return true
    }

    func stop() {
        journal.record(.tapStop)
        lock.lock()
        running = false
        lock.unlock()
        // Настоящий перехват внутри `stop` останавливает координатор и отправляет
        // задержанное. Супервизор затем вызывает `pipeline.stop()` ещё раз.
        _ = pipeline?.stop()
    }

    func requestRelease() {
        // В тестах супервизора задержанных, которые нужно возвращать, нет.
    }

    var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }
}

/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class FakeCapsLock: CapsLockControlling, @unchecked Sendable {
    private let lock = NSLock()
    private let journal: ServiceJournal
    private var statusValue: CapsLockStatus = .notInstalled
    private var uninstallSucceeds = true
    /// Вызывается до снятия: медленный `hidutil` не должен задерживать остановку.
    var beforeUninstall: (@Sendable () -> Void)?
    /// Вызывается внутри `status()`: проверка, что остановка уже произошла.
    var onStatus: (@Sendable () -> Void)?

    init(journal: ServiceJournal) {
        self.journal = journal
    }

    var currentStatus: CapsLockStatus {
        get {
            lock.lock()
            defer { lock.unlock() }
            return statusValue
        }
        set {
            lock.lock()
            statusValue = newValue
            lock.unlock()
        }
    }

    var uninstallResult: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return uninstallSucceeds
        }
        set {
            lock.lock()
            uninstallSucceeds = newValue
            lock.unlock()
        }
    }

    func status() -> CapsLockStatus {
        journal.record(.capsStatus)
        let callback = onStatus
        callback?()
        return currentStatus
    }

    func install() -> CapsLockStatus {
        journal.record(.capsInstall)
        currentStatus = .installedByUs
        return .installedByUs
    }

    func uninstall() -> Bool {
        journal.record(.capsUninstall)
        let callback = beforeUninstall
        let succeeds = uninstallResult
        callback?()
        // Снимается только наша запись; чужую или конфликтующую `uninstall` не трогает.
        if succeeds && currentStatus == .installedByUs {
            currentStatus = .notInstalled
        }
        return succeeds
    }
}

/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class DispositionBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Disposition?

    var value: Disposition? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func set(_ value: Disposition?) {
        lock.lock()
        stored = value
        lock.unlock()
    }
}

/// Заполняется после создания супервизора: `onStalled` координатора создаётся раньше.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class SupervisorRef: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: ServiceSupervisor?

    var current: ServiceSupervisor? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func set(_ supervisor: ServiceSupervisor) {
        lock.lock()
        stored = supervisor
        lock.unlock()
    }
}

/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class SnapshotLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [ServiceSnapshot] = []

    func append(_ snapshot: ServiceSnapshot) {
        lock.lock()
        storage.append(snapshot)
        lock.unlock()
    }

    var snapshots: [ServiceSnapshot] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

/// Журнал, который в `onChange` читает `supervisor.snapshot`.
/// Такой вызов под замком супервизора привёл бы к взаимной блокировке.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class SnapshotProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [ServiceSnapshot] = []
    private weak var supervisor: ServiceSupervisor?

    func attach(_ supervisor: ServiceSupervisor) {
        lock.lock()
        self.supervisor = supervisor
        lock.unlock()
    }

    var onChange: @Sendable (ServiceSnapshot) -> Void {
        { [weak self] snapshot in
            guard let self else { return }
            let current = self.supervisor?.snapshot
            self.lock.lock()
            self.values.append(snapshot)
            if let current {
                _ = current.state
            }
            self.lock.unlock()
        }
    }

    var snapshots: [ServiceSnapshot] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }

    func reset() {
        lock.lock()
        values.removeAll()
        lock.unlock()
    }
}

private struct SupervisorWorld {
    let supervisor: ServiceSupervisor
    let pipeline: InputPipeline
    let tap: FakeTap
    let caps: FakeCapsLock
    let journal: ServiceJournal
    let log: SnapshotLog
    let scheduler: FakeScheduler
    let handler: FakeHandler
    let watchdog: FakeWatchdog
}

private func makeWorld(
    onChange: (@Sendable (ServiceSnapshot) -> Void)? = nil,
    immediate: Bool = true,
    stalledRef: SupervisorRef? = nil
) -> SupervisorWorld {
    let journal = ServiceJournal()
    let tap = FakeTap(journal: journal)
    let caps = FakeCapsLock(journal: journal)
    let log = SnapshotLog()
    let scheduler = FakeScheduler(immediate: immediate)
    let handler = FakeHandler()
    let watchdog = FakeWatchdog()
    let pipeline = InputPipeline(
        handler: handler,
        scheduler: scheduler,
        watchdog: watchdog,
        log: FakeEventLog(),
        onStalled: {
            stalledRef?.current?.pipelineStalled()
        }
    )
    tap.pipeline = pipeline
    pipeline.attach(releaser: tap)
    let supervisor = ServiceSupervisor(
        pipeline: pipeline,
        tap: tap,
        capsLock: caps,
        onChange: onChange ?? { log.append($0) }
    )
    return SupervisorWorld(
        supervisor: supervisor,
        pipeline: pipeline,
        tap: tap,
        caps: caps,
        journal: journal,
        log: log,
        scheduler: scheduler,
        handler: handler,
        watchdog: watchdog
    )
}

@discardableResult
private func goRunning(
    _ world: SupervisorWorld,
    settings: Settings = Settings()
) -> ServiceSnapshot {
    world.supervisor.settingsChanged(settings)
    world.supervisor.layoutsChanged(Fixture.layouts, current: abc.id)
    world.supervisor.permissionChanged(true)
    return world.supervisor.snapshot
}

private func send(_ event: InputEvent, to pipeline: InputPipeline) -> Disposition {
    pipeline.handle(event, origin: .user, makeHeld: { HeldEvent(payload: NSObject()) })
}

private func type(_ text: String, into pipeline: InputPipeline) {
    for character in text {
        guard let stroke = abc.stroke(for: character) else { continue }
        let shift = stroke.level == .shift || stroke.level == .shiftCaps
        _ = send(
            .key(press(stroke.keyCode, layout: abc, shift: shift)),
            to: pipeline
        )
    }
}

private func keyEvent(_ character: Character) -> InputEvent? {
    guard let stroke = abc.stroke(for: character) else { return nil }
    let shift = stroke.level == .shift || stroke.level == .shiftCaps
    return .key(press(stroke.keyCode, layout: abc, shift: shift))
}

@Suite("ServiceSupervisor")
struct ServiceSupervisorTests {
    @Test("П-5.1 Запуск: настройки и раскладки в pipeline, затем перехват, последним Caps Lock")
    func startOrder() {
        let world = makeWorld()
        // Pipeline стартует с другой клавишей исправления: только update(settings:) её заменит.
        var wrong = Settings()
        wrong.hotkey = Hotkey(keyCode: .f17)
        wrong.captureCapsLock = false
        world.pipeline.update(settings: wrong)

        // Проверка изнутри tap.start: к этому моменту настройки уже в координаторе.
        let box = DispositionBox()
        let pipeline = world.pipeline
        world.tap.onStart = {
            box.set(send(.key(press(.f18, layout: abc)), to: pipeline))
        }

        let snapshot = goRunning(world)

        #expect(snapshot.state == .running)
        #expect(box.value == .swallow)
        #expect(world.journal.calls.filter {
            $0 == .tapStart || $0 == .capsInstall
        } == [.tapStart, .capsInstall])
        #expect(
            send(.key(press(.f18, layout: abc)), to: world.pipeline) == .swallow
        )
        #expect(
            send(.key(press(.f17, layout: abc)), to: world.pipeline) == .pass
        )
    }

    @Test("П-5.2 Нет разрешения: перехват и Caps Lock не включались")
    func noPermission() {
        let world = makeWorld()
        world.supervisor.settingsChanged(Settings())
        world.supervisor.layoutsChanged(Fixture.layouts, current: nil)

        #expect(world.supervisor.snapshot.state == .waitingForPermission)
        #expect(!world.journal.calls.contains(.tapStart))
        #expect(!world.journal.calls.contains(.capsInstall))
    }

    @Test("П-5.3 Разрешение отозвано: сначала Caps Lock, затем перехват")
    func permissionRevoked() {
        let world = makeWorld()
        goRunning(world)
        world.journal.reset()

        world.supervisor.permissionChanged(false)

        #expect(world.supervisor.snapshot.state == .waitingForPermission)
        let relevant = world.journal.calls.filter {
            $0 == .capsUninstall || $0 == .tapStop
        }
        #expect(relevant == [.tapStop, .capsUninstall])
    }

    @Test("П-5.4 Пауза и возобновление сохраняют порядок остановки и запуска")
    func pauseAndResume() {
        let world = makeWorld()
        goRunning(world)
        world.journal.reset()

        var paused = Settings()
        paused.enabled = false
        world.supervisor.settingsChanged(paused)

        #expect(world.supervisor.snapshot.state == .paused)
        #expect(
            world.journal.calls.filter { $0 == .capsUninstall || $0 == .tapStop }
                == [.tapStop, .capsUninstall]
        )

        world.journal.reset()
        world.supervisor.settingsChanged(Settings())

        #expect(world.supervisor.snapshot.state == .running)
        #expect(
            world.journal.calls.filter { $0 == .tapStart || $0 == .capsInstall }
                == [.tapStart, .capsInstall]
        )
    }

    @Test("П-5.5 Перехват не создался: degraded, Caps Lock не переназначается")
    func tapStartFails() {
        let world = makeWorld()
        world.tap.startResult = false

        let snapshot = goRunning(world)

        #expect(snapshot.state == .degraded)
        #expect(!world.journal.calls.contains(.capsInstall))
        #expect(world.journal.calls.contains(.tapStart))
    }

    @Test("П-5.6 Конфликт Caps Lock: перехват работает, запись не трогается")
    func capsLockConflict() {
        let world = makeWorld()
        world.caps.currentStatus = .conflict(existingDst: 0x700000029)

        let snapshot = goRunning(world)

        #expect(snapshot.state == .running)
        #expect(snapshot.capsLock == .conflict(existingDst: 0x700000029))
        #expect(!world.journal.calls.contains(.capsInstall))
        #expect(world.journal.calls.contains(.tapStart))
        #expect(world.journal.calls.contains(.capsUninstall))
    }

    @Test("П-5.7 captureCapsLock выключен: перехват работает, Caps Lock снимается")
    func captureCapsLockDisabled() {
        let world = makeWorld()
        var settings = Settings()
        settings.captureCapsLock = false
        settings.hotkey = .f18

        let snapshot = goRunning(world, settings: settings)

        #expect(snapshot.state == .running)
        #expect(world.journal.calls.contains(.tapStart))
        #expect(world.journal.calls.contains(.capsUninstall))
        #expect(!world.journal.calls.contains(.capsInstall))
    }

    @Test("П-5.8 Пять отключений перехвата за минуту: degraded, затем retry снова запускает")
    func fiveInterruptions() {
        let world = makeWorld()
        goRunning(world)

        for count in 1...4 {
            world.supervisor.tapInterrupted(countInLastMinute: count)
        }
        #expect(world.supervisor.snapshot.state == .running)

        world.journal.reset()
        world.supervisor.tapInterrupted(countInLastMinute: 5)

        #expect(world.supervisor.snapshot.state == .degraded)
        #expect(
            world.journal.calls.filter { $0 == .capsUninstall || $0 == .tapStop }
                == [.tapStop, .capsUninstall]
        )

        world.journal.reset()
        world.supervisor.retryAfterDegraded()

        #expect(world.supervisor.snapshot.state == .running)
        #expect(
            world.journal.calls.filter { $0 == .tapStart || $0 == .capsInstall }
                == [.tapStart, .capsInstall]
        )
    }

    @Test("П-5.9 Снятие Caps Lock не удалось: перехват всё равно снимается")
    func uninstallFailureIsReported() {
        let world = makeWorld()
        goRunning(world)
        world.caps.uninstallResult = false
        world.journal.reset()

        world.supervisor.permissionChanged(false)

        let snapshot = world.supervisor.snapshot
        #expect(snapshot.state == .waitingForPermission)
        #expect(snapshot.capsLockRemoveFailed)
        #expect(world.journal.calls.contains(.tapStop))
    }

    @Test("П-5.10 Нет пары раскладок: noLayoutPair, после добавления — running")
    func noLayoutPair() {
        let world = makeWorld()
        let single = [abc]

        world.supervisor.settingsChanged(Settings())
        world.supervisor.layoutsChanged(single, current: abc.id)
        world.supervisor.permissionChanged(true)

        #expect(world.supervisor.snapshot.state == .noLayoutPair)
        #expect(!world.journal.calls.contains(.tapStart))

        world.supervisor.layoutsChanged(Fixture.layouts, current: nil)

        #expect(world.supervisor.snapshot.state == .running)
        #expect(world.journal.calls.contains(.tapStart))
        #expect(world.journal.calls.contains(.capsInstall))
    }

    @Test("П-5.11 Неверная ручная пара: берётся автоматическая, есть замечание")
    func invalidManualPair() {
        let world = makeWorld()
        var settings = Settings()
        settings.manualPair = [abc.id]

        goRunning(world, settings: settings)

        let snapshot = world.supervisor.snapshot
        #expect(snapshot.state == .running)
        #expect(snapshot.pair == Fixture.abcWin)
        #expect(snapshot.settingsIssues.contains(.invalidManualPair))
    }

    @Test("П-5.12 shutdown: остановка один раз, повторный вызов ничего не делает")
    func shutdownIsFinal() {
        let world = makeWorld()
        goRunning(world)
        world.journal.reset()

        world.supervisor.shutdown()

        #expect(world.supervisor.snapshot.state == .paused)
        #expect(
            world.journal.calls.filter { $0 == .capsUninstall || $0 == .tapStop }
                == [.tapStop, .capsUninstall]
        )

        world.journal.reset()
        world.supervisor.shutdown()
        #expect(world.journal.calls.isEmpty)

        world.supervisor.settingsChanged(Settings())
        #expect(world.supervisor.snapshot.state == .paused)
        #expect(world.journal.calls.isEmpty)
    }

    @Test("П-5.13 onChange только при изменении снимка и не под замком")
    func onChangeOnlyWhenChanged() {
        let probe = SnapshotProbe()
        let world = makeWorld(onChange: probe.onChange)
        probe.attach(world.supervisor)

        goRunning(world)
        probe.reset()

        // Повтор того же значения ничего не меняет — обратного вызова нет.
        world.supervisor.permissionChanged(true)
        #expect(probe.snapshots.isEmpty)

        // Изменение снимка — ровно один вызов; чтение `snapshot` внутри не блокируется.
        world.supervisor.permissionChanged(false)
        #expect(probe.snapshots.count == 1)
        #expect(probe.snapshots.last?.state == .waitingForPermission)

        world.supervisor.permissionChanged(false)
        #expect(probe.snapshots.count == 1)
    }

    @Test("П-5.14 reconcile из двух потоков: перехват включается и выключается строго по очереди")
    func concurrentReconcile() {
        let world = makeWorld()
        goRunning(world)
        world.journal.reset()

        let group = DispatchGroup()
        for thread in 0..<2 {
            DispatchQueue.global().async(group: group) {
                for index in 0..<50 {
                    world.supervisor.permissionChanged((index + thread) % 2 == 0)
                }
            }
        }
        #expect(group.wait(timeout: .now() + 30) == .success)

        var events = world.journal.tapEvents
        while events.first == .tapStop {
            events.removeFirst()
        }
        if events.count > 1 {
            for index in 1..<events.count {
                #expect(events[index] != events[index - 1])
            }
        }

        world.supervisor.permissionChanged(true)
        #expect(world.supervisor.snapshot.state == .running)
        world.supervisor.permissionChanged(false)
        #expect(world.supervisor.snapshot.state == .waitingForPermission)
    }

    @Test("П-5.15 frontmostAppChanged: идентификатор обновлён, затем фокус сбросил буфер")
    func frontmostAppChangedResetsBuffer() {
        let world = makeWorld()
        var settings = Settings()
        settings.excludedBundleIDs = ["com.test.Excluded"]
        goRunning(world, settings: settings)

        world.supervisor.frontmostAppChanged(bundleID: "com.test.Allowed")
        type("ghbdtn", into: world.pipeline)
        #expect(!world.pipeline.bufferSnapshot.isEmpty)

        world.supervisor.frontmostAppChanged(bundleID: "com.test.Excluded")
        #expect(world.pipeline.bufferSnapshot.isEmpty)

        type("ghbdtn", into: world.pipeline)
        #expect(world.pipeline.bufferSnapshot.isEmpty)
    }

    @Test("П-5.16 выключение: tap.stop раньше capsLock.uninstall, остановка не ждёт uninstall")
    func disableStopsPipelineBeforeCapsLock() {
        let world = makeWorld()
        goRunning(world)
        world.journal.reset()

        // Проверка внутри медленного uninstall: координатор уже остановлен.
        let box = DispositionBox()
        let pipeline = world.pipeline
        world.caps.beforeUninstall = {
            box.set(send(.key(press(.f18, layout: abc)), to: pipeline))
        }

        world.supervisor.permissionChanged(false)

        let calls = world.journal.calls
        let stopIndex = calls.firstIndex(of: .tapStop)
        let uninstallIndex = calls.firstIndex(of: .capsUninstall)
        #expect(stopIndex != nil)
        #expect(uninstallIndex != nil)
        if let stopIndex, let uninstallIndex {
            #expect(stopIndex < uninstallIndex)
        }
        #expect(box.value == .pass)
    }

    @Test("П-5.17 включение: tap.start видит уже принятые настройки")
    func enableAppliesSettingsBeforeTapStart() {
        let world = makeWorld()
        var wrong = Settings()
        wrong.hotkey = Hotkey(keyCode: .f17)
        wrong.captureCapsLock = false
        world.pipeline.update(settings: wrong)

        let box = DispositionBox()
        let pipeline = world.pipeline
        world.tap.onStart = {
            box.set(send(.key(press(.f18, layout: abc)), to: pipeline))
        }

        let snapshot = goRunning(world)

        #expect(snapshot.state == .running)
        #expect(box.value == .swallow)
    }

    @Test("П-5.18 повторное разрешение не сбрасывает буфер и не перезапускает перехват")
    func repeatedPermissionKeepsBuffer() {
        let world = makeWorld()
        goRunning(world)
        world.journal.reset()

        type("ghbdtn", into: world.pipeline)
        #expect(!world.pipeline.bufferSnapshot.isEmpty)

        world.supervisor.permissionChanged(true)

        #expect(!world.pipeline.bufferSnapshot.isEmpty)
        #expect(!world.journal.tapEvents.contains(.tapStart))
    }

    @Test("П-5.19 frontmostAppChanged во время busy выбрасывает задержанные и отменяет токен")
    func frontmostAppChangedDuringBusyDiscardsHeld() throws {
        let world = makeWorld(immediate: false)
        goRunning(world)
        type("ghbdtn", into: world.pipeline)

        #expect(send(.key(press(.f18, layout: abc)), to: world.pipeline) == .swallow)
        let held = try #require(keyEvent("a"))
        #expect(send(held, to: world.pipeline) == .hold)

        world.supervisor.frontmostAppChanged(bundleID: "com.example.other")
        #expect(world.pipeline.takeHeldBatch().events.isEmpty)

        world.scheduler.runPending()
        let token = try #require(world.handler.tokens.first)
        #expect(token.isCancelled)
    }

    @Test("П-5.20 onStalled переводит службу в degraded и снимает перехват")
    func stalledDegradesService() throws {
        let ref = SupervisorRef()
        let world = makeWorld(immediate: false, stalledRef: ref)
        ref.set(world.supervisor)
        goRunning(world)
        type("ghbdtn", into: world.pipeline)

        #expect(send(.key(press(.f18, layout: abc)), to: world.pipeline) == .swallow)
        let first = try #require(keyEvent("a"))
        #expect(send(first, to: world.pipeline) == .hold)

        world.scheduler.runPending()
        let second = try #require(keyEvent("b"))
        #expect(send(second, to: world.pipeline) == .hold)

        world.watchdog.fireAll()

        let deadline = Date().addingTimeInterval(5)
        while world.supervisor.snapshot.state != .degraded, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.005)
        }

        #expect(world.supervisor.snapshot.state == .degraded)
        #expect(world.journal.tapEvents.contains(.tapStop))
    }

    @Test("П-5.21 ревизия снимка растёт монотонно")
    func snapshotRevisionGrows() {
        let log = SnapshotLog()
        let world = makeWorld(onChange: { log.append($0) })

        goRunning(world)
        world.supervisor.permissionChanged(false)
        world.supervisor.permissionChanged(true)

        let revisions = log.snapshots.map(\.revision)
        #expect(!revisions.isEmpty)
        if revisions.count > 1 {
            for index in 1..<revisions.count {
                #expect(revisions[index] > revisions[index - 1])
            }
        }
        #expect(world.supervisor.snapshot.revision == revisions.last)
    }

    @Test("П-5.22 отзыв разрешения снимает перехват раньше, чем спрашивает Caps Lock")
    func permissionRevokedStopsTapBeforeCapsLock() {
        let world = makeWorld()
        goRunning(world)
        world.journal.reset()

        let statusStarted = DispatchSemaphore(value: 0)
        let statusGate = DispatchSemaphore(value: 0)
        world.caps.onStatus = {
            statusStarted.signal()
            _ = statusGate.wait(timeout: .now() + 5)
        }

        let supervisor = world.supervisor
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            supervisor.permissionChanged(false)
            group.leave()
        }

        // `status()` уже висит, но перехват к этому моменту обязан быть снят.
        #expect(statusStarted.wait(timeout: .now() + 2) == .success)
        let calls = world.journal.calls
        #expect(calls.first == .tapStop)
        if let stopIndex = calls.firstIndex(of: .tapStop),
           let capsIndex = calls.firstIndex(where: {
               $0 == .capsStatus || $0 == .capsInstall || $0 == .capsUninstall
           }) {
            #expect(stopIndex < capsIndex)
        }

        statusGate.signal()
        #expect(group.wait(timeout: .now() + 5) == .success)
        #expect(world.supervisor.snapshot.state == .waitingForPermission)
    }

    @Test("П-5.23 повтор secureInputChanged(false) не сбрасывает буфер")
    func repeatedSecureInputKeepsBuffer() {
        let world = makeWorld()
        goRunning(world)
        type("ghbdtn", into: world.pipeline)
        #expect(!world.pipeline.bufferSnapshot.isEmpty)

        world.supervisor.secureInputChanged(false)
        world.supervisor.secureInputChanged(false)

        #expect(!world.pipeline.bufferSnapshot.isEmpty)
    }
}
