import Foundation
import RaskladkaApplication
import RaskladkaDomain
import RaskladkaInfrastructure

/// Собирает и связывает объекты приложения.
/// Бизнес-правил здесь нет: только создание адаптеров и сценариев.
@MainActor
final class CompositionRoot {
    let catalog: TISLayoutCatalog
    let layoutCache: CurrentLayoutCache
    let pipeline: InputPipeline
    let tapMonitor: EventTapMonitor
    let remapper: HidutilCapsLockRemapper
    let settingsStore: JSONSettingsStore
    let instanceLock: SingleInstanceLock
    let supervisor: ServiceSupervisor
    let permissionWatcher: AccessibilityPermissionWatcher
    let secureInputProbe: CarbonSecureInputProbe
    let journal: EventJournal
    let loginItem: SMAppServiceLoginItem
    let autoResources: AutoResources

    init(
        instanceLock: SingleInstanceLock,
        onSnapshot: @escaping @Sendable (ServiceSnapshot) -> Void
    ) {
        // 1. Порты.
        let catalog = TISLayoutCatalog()
        let layoutCache = CurrentLayoutCache()
        let switcher = TISInputSourceSwitcher(cache: layoutCache)
        let sleeper = ThreadSleeper()
        let clock = SystemClock()
        let synthesizer = CGEventKeySynthesizer(sleeper: sleeper)
        let reader = AXFocusedTextReader()
        let clipboard = PasteboardClipboardGateway()
        let secureInput = CarbonSecureInputProbe()
        let journal = EventJournal(next: OSLogEventLog())
        let scheduler = SerialConversionScheduler()
        let watchdog = DispatchWatchdogScheduler()
        let sounds = SystemSoundPlayer()
        let loginItem = SMAppServiceLoginItem()

        // 2. Сценарии.
        let replaceWord = ReplaceWord(
            reader: reader,
            switcher: switcher,
            synthesizer: synthesizer,
            eventLog: journal
        )
        let convertSelection = ConvertSelection(
            reader: reader,
            clipboard: clipboard,
            synthesizer: synthesizer,
            switcher: switcher,
            sleeper: sleeper,
            clock: clock,
            eventLog: journal
        )
        let handleHotkey = HandleHotkey(
            secureInput: secureInput,
            synthesizer: synthesizer,
            reader: reader,
            switcher: switcher,
            eventLog: journal,
            replaceWord: replaceWord,
            convertSelection: convertSelection
        )

        let autoResources = AutoResources()
        let exceptions = SessionExceptions()
        let pointerObservation = PointerObservationFlag()
        let autoAdvisor = AutoCorrectionAdvisor(
            spell: autoResources.spell,
            yo: { autoResources.yoLookup() },
            skipBeforeDot: autoResources.skipBeforeDot,
            shortWords: autoResources.shortWords,
            exceptions: exceptions
        )
        let applyAutoCorrection = ApplyAutoCorrection(
            secureInput: secureInput,
            frontmost: WorkspaceFrontmostAppProbe(),
            synthesizer: synthesizer,
            reader: reader,
            switcher: switcher,
            eventLog: journal,
            pointer: pointerObservation
        )
        let autoSupport = AutoSupport(
            advisor: autoAdvisor,
            applier: applyAutoCorrection,
            scheduler: LatestOnlyScheduler(),
            exceptions: exceptions,
            clock: clock
        )

        // 3. Координатор. Супервизор создаётся позже, поэтому аварийное
        // застревание возврата передаётся ему через контейнер.
        let supervisorBox = SupervisorBox()
        let pipeline = InputPipeline(
            handler: handleHotkey,
            scheduler: scheduler,
            watchdog: watchdog,
            log: journal,
            sounds: sounds,
            auto: autoSupport,
            systemLayout: TISSystemLayoutProbe(catalog: catalog, cache: layoutCache),
            onStalled: {
                guard let supervisor = supervisorBox.current else { return }
                DispatchQueue.global().async {
                    supervisor.tapInterrupted(countInLastMinute: 5)
                }
            },
            onLayoutCorrected: { from, to in
                // Кэш уже обновил сам `TISSystemLayoutProbe` — на главном потоке, в одной
                // очереди с уведомлениями системы. Здесь только журнал и супервизор.
                DispatchQueue.main.async {
                    journal.record(.layoutCorrected(from: from, to: to, system: to))
                    guard let supervisor = supervisorBox.current else { return }
                    supervisor.currentLayoutChanged(layoutCache.current)
                }
            }
        )

        // 4. Перехват. Супервизор создаётся позже, поэтому обработчик отключений
        // получает его через контейнер, заполняемый сразу после создания.
        // Уведомления из потока перехвата уходят на другую очередь: синхронный
        // вызов супервизора оттуда мог бы ждать собственный поток.
        let tapMonitor = EventTapMonitor(
            pipeline: pipeline,
            layoutCache: layoutCache,
            onInterrupted: { count in
                guard let supervisor = supervisorBox.current else { return }
                DispatchQueue.global().async {
                    supervisor.tapInterrupted(countInLastMinute: count)
                }
            },
            log: journal,
            pointerObservation: pointerObservation
        )
        pipeline.attach(releaser: tapMonitor)

        // 5. Служебные объекты.
        let remapper = HidutilCapsLockRemapper()
        let settingsStore = JSONSettingsStore()

        // 6. Супервизор.
        let supervisor = ServiceSupervisor(
            pipeline: pipeline,
            tap: tapMonitor,
            capsLock: remapper,
            onChange: onSnapshot
        )
        supervisorBox.set(supervisor)

        // 7. Наблюдатель разрешения: опрос идёт в фоновой очереди,
        // поэтому отзыв разрешения не зависит от главного потока.
        let permissionWatcher = AccessibilityPermissionWatcher(
            onChange: { granted in
                supervisor.permissionChanged(granted)
            }
        )

        self.catalog = catalog
        self.layoutCache = layoutCache
        self.pipeline = pipeline
        self.tapMonitor = tapMonitor
        self.remapper = remapper
        self.settingsStore = settingsStore
        self.instanceLock = instanceLock
        self.supervisor = supervisor
        self.permissionWatcher = permissionWatcher
        self.secureInputProbe = secureInput
        self.journal = journal
        self.loginItem = loginItem
        self.autoResources = autoResources
    }
}

/// Заполняется после создания супервизора; нужен только для замыкания
/// `EventTapMonitor.onInterrupted`, которое создаётся раньше.
private final class SupervisorBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: ServiceSupervisor?

    var current: ServiceSupervisor? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ supervisor: ServiceSupervisor) {
        lock.lock()
        value = supervisor
        lock.unlock()
    }
}
