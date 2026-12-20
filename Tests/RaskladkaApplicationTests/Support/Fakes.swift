import Foundation
import RaskladkaApplication
import RaskladkaDomain
import RaskladkaTestSupport

/// Вызов порта или синтезатора в том порядке, в каком его увидел журнал.
enum Call: Equatable, Sendable {
    case waitModifiers(Int)
    case backspace(Int)
    case type(String)
    case copy
    case paste
    case select(LayoutID)
    case axReadSelection
    case axTextBeforeCaret(Int)
    case axSelectBeforeCaret(Int)
    case clipboardSnapshot
    case clipboardRead
    case clipboardChangeCount
    case clipboardWriteTransient(String, expected: Int)
    case clipboardRestore(expected: Int)
    case sleep(Int)
    case secureInputCheck
}

/// Потокобезопасный журнал вызовов.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
final class CallLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Call] = []

    func record(_ call: Call) {
        lock.lock()
        storage.append(call)
        lock.unlock()
    }

    var calls: [Call] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func reset() {
        lock.lock()
        storage.removeAll()
        lock.unlock()
    }
}

/// Буфер обмена в памяти: версия, содержимое и программируемые вмешательства.
/// `@unchecked Sendable`: всё изменяемое состояние под одним `NSLock`.
final class FakeClipboard: ClipboardGateway, @unchecked Sendable {
    private static let textType = "public.utf8-plain-text"

    private struct Config {
        var snapshotReturnsNil = false
        var readReturnsNil = false
        var writeFailsAfterClear = false
        var writeFailsWithoutChange = false
        var onBeforeChangeCountRead: (@Sendable (Int) -> Void)?
        var onReadString: (@Sendable () -> Void)?
        var onAfterSnapshot: (@Sendable () -> Void)?
        var onAfterWrite: (@Sendable () -> Void)?
    }

    private struct DeferredCopy {
        let text: String
        let afterPolls: Int
        var pollsSeen: Int
    }

    private let lock = NSLock()
    private let log: CallLog
    private var items: [[String: Data]]
    private var storedChangeCount: Int
    private var changeReads = 0
    private var deferredCopy: DeferredCopy?
    private var config = Config()

    init(log: CallLog, initialText: String? = nil, initialChangeCount: Int = 41) {
        self.log = log
        if let initialText {
            self.items = [[Self.textType: Data(initialText.utf8)]]
        } else {
            self.items = []
        }
        self.storedChangeCount = initialChangeCount
    }

    var snapshotReturnsNil: Bool {
        get { read { $0.snapshotReturnsNil } }
        set { write { $0.snapshotReturnsNil = newValue } }
    }

    var readReturnsNil: Bool {
        get { read { $0.readReturnsNil } }
        set { write { $0.readReturnsNil = newValue } }
    }

    var writeFailsAfterClear: Bool {
        get { read { $0.writeFailsAfterClear } }
        set { write { $0.writeFailsAfterClear = newValue } }
    }

    var writeFailsWithoutChange: Bool {
        get { read { $0.writeFailsWithoutChange } }
        set { write { $0.writeFailsWithoutChange = newValue } }
    }

    var onBeforeChangeCountRead: (@Sendable (Int) -> Void)? {
        get { read { $0.onBeforeChangeCountRead } }
        set { write { $0.onBeforeChangeCountRead = newValue } }
    }

    var onReadString: (@Sendable () -> Void)? {
        get { read { $0.onReadString } }
        set { write { $0.onReadString = newValue } }
    }

    var onAfterSnapshot: (@Sendable () -> Void)? {
        get { read { $0.onAfterSnapshot } }
        set { write { $0.onAfterSnapshot = newValue } }
    }

    var onAfterWrite: (@Sendable () -> Void)? {
        get { read { $0.onAfterWrite } }
        set { write { $0.onAfterWrite = newValue } }
    }

    /// Текущее содержимое — для проверок после сценария.
    var text: String? {
        lock.lock()
        defer { lock.unlock() }
        return Self.text(in: items)
    }

    var changeCount: Int {
        log.record(.clipboardChangeCount)
        lock.lock()
        changeReads += 1
        let readNumber = changeReads
        let callback = config.onBeforeChangeCountRead
        lock.unlock()

        // Вмешательство «перед N-м чтением счётчика другая программа записала текст».
        callback?(readNumber)

        lock.lock()
        if var deferred = deferredCopy {
            deferred.pollsSeen += 1
            if deferred.pollsSeen >= deferred.afterPolls {
                items = [[Self.textType: Data(deferred.text.utf8)]]
                storedChangeCount += 1
                deferredCopy = nil
            } else {
                deferredCopy = deferred
            }
        }
        let value = storedChangeCount
        lock.unlock()
        return value
    }

    func snapshot() -> ClipboardSnapshot? {
        log.record(.clipboardSnapshot)
        lock.lock()
        if config.snapshotReturnsNil {
            let callback = config.onAfterSnapshot
            lock.unlock()
            callback?()
            return nil
        }
        let snapshot = ClipboardSnapshot(items: items, changeCount: storedChangeCount)
        let callback = config.onAfterSnapshot
        lock.unlock()
        callback?()
        return snapshot
    }

    func readString() -> String? {
        log.record(.clipboardRead)
        lock.lock()
        let callback = config.onReadString
        lock.unlock()
        callback?()

        lock.lock()
        defer { lock.unlock() }
        if config.readReturnsNil {
            return nil
        }
        return Self.text(in: items)
    }

    func writeTransient(_ text: String, ifChangeCountIs expected: Int) -> ClipboardWrite {
        log.record(.clipboardWriteTransient(text, expected: expected))
        lock.lock()
        guard storedChangeCount == expected else {
            lock.unlock()
            return .conflict
        }
        if config.writeFailsWithoutChange {
            let value = ClipboardWrite.failed(changeCount: storedChangeCount)
            let callback = config.onAfterWrite
            lock.unlock()
            callback?()
            return value
        }

        items = [[Self.textType: Data(text.utf8)]]
        storedChangeCount += 1
        if config.writeFailsAfterClear {
            // Запись не удалась после очистки: содержимого нет, счётчик уже другой.
            items = []
            let value = ClipboardWrite.failed(changeCount: storedChangeCount)
            let callback = config.onAfterWrite
            lock.unlock()
            callback?()
            return value
        }

        let value = ClipboardWrite.written(changeCount: storedChangeCount)
        let callback = config.onAfterWrite
        lock.unlock()
        callback?()
        return value
    }

    func restore(_ snapshot: ClipboardSnapshot, ifChangeCountIs expected: Int) -> Bool {
        log.record(.clipboardRestore(expected: expected))
        lock.lock()
        guard storedChangeCount == expected else {
            lock.unlock()
            return false
        }
        items = snapshot.items
        storedChangeCount += 1
        lock.unlock()
        return true
    }

    /// «Программа нажала Cmd+C»: в буфере сразу оказывается выделенный текст.
    func applyCopy(_ text: String) {
        lock.lock()
        items = [[Self.textType: Data(text.utf8)]]
        storedChangeCount += 1
        lock.unlock()
    }

    /// «Cmd+C сработает только после K-го опроса счётчика».
    func scheduleCopy(_ text: String, afterPolls: Int) {
        lock.lock()
        deferredCopy = DeferredCopy(text: text, afterPolls: afterPolls, pollsSeen: 0)
        lock.unlock()
    }

    /// «Пользователь что-то скопировал» во время операции.
    func simulateExternalCopy(_ text: String) {
        applyCopy(text)
    }

    private func read<T>(_ body: (Config) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(config)
    }

    private func write(_ body: (inout Config) -> Void) {
        lock.lock()
        body(&config)
        lock.unlock()
    }

    private static func text(in items: [[String: Data]]) -> String? {
        guard let item = items.first,
              let data = item[textType]
        else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}

/// Синтезатор, который ничего не отправляет наружу, а только пишет в журнал
/// и умеет отказать на заданном по счёту вызове.
/// `@unchecked Sendable`: всё изменяемое состояние под одним `NSLock`.
final class FakeSynthesizer: KeySynthesizer, @unchecked Sendable {
    private struct Config {
        var waitResult = true
        var backspaceResult = true
        var typeResult = true
        var copyResult = true
        var pasteResult = true
        var copyText: String?
        var copyDelayPolls: Int?
        var typeFailureCall: Int?
        var backspaceFailureCall: Int?
        var heldModifierNames: [String] = []
        /// Вызывается после каждого вызова порта: позволяет отменить токен «во время» шага.
        var afterCall: (@Sendable () -> Void)?
    }

    private let lock = NSLock()
    private let log: CallLog
    private let clipboard: FakeClipboard
    private var config = Config()
    private var waitCalls = 0
    private var typeCalls = 0
    private var backspaceCalls = 0
    private var copyCalls = 0
    private var pasteCalls = 0

    init(log: CallLog, clipboard: FakeClipboard) {
        self.log = log
        self.clipboard = clipboard
    }

    var waitResult: Bool {
        get { read { $0.waitResult } }
        set { write { $0.waitResult = newValue } }
    }

    var backspaceResult: Bool {
        get { read { $0.backspaceResult } }
        set { write { $0.backspaceResult = newValue } }
    }

    var typeResult: Bool {
        get { read { $0.typeResult } }
        set { write { $0.typeResult = newValue } }
    }

    var copyResult: Bool {
        get { read { $0.copyResult } }
        set { write { $0.copyResult = newValue } }
    }

    var pasteResult: Bool {
        get { read { $0.pasteResult } }
        set { write { $0.pasteResult = newValue } }
    }

    var copyText: String? {
        get { read { $0.copyText } }
        set { write { $0.copyText = newValue } }
    }

    var copyDelayPolls: Int? {
        get { read { $0.copyDelayPolls } }
        set { write { $0.copyDelayPolls = newValue } }
    }

    var typeFailureCall: Int? {
        get { read { $0.typeFailureCall } }
        set { write { $0.typeFailureCall = newValue } }
    }

    var backspaceFailureCall: Int? {
        get { read { $0.backspaceFailureCall } }
        set { write { $0.backspaceFailureCall = newValue } }
    }

    var heldModifierNames: [String] {
        get { read { $0.heldModifierNames } }
        set { write { $0.heldModifierNames = newValue } }
    }

    var afterCall: (@Sendable () -> Void)? {
        get { read { $0.afterCall } }
        set { write { $0.afterCall = newValue } }
    }

    var waitCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return waitCalls
    }

    var typeCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return typeCalls
    }

    var backspaceCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return backspaceCalls
    }

    var copyCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return copyCalls
    }

    var pasteCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return pasteCalls
    }

    func waitForModifiersReleased(timeoutMs: Int) -> Bool {
        log.record(.waitModifiers(timeoutMs))
        lock.lock()
        waitCalls += 1
        let result = config.waitResult
        let callback = config.afterCall
        lock.unlock()
        callback?()
        return result
    }

    func pressBackspace(times: Int) -> Bool {
        log.record(.backspace(times))
        lock.lock()
        backspaceCalls += 1
        let callNumber = backspaceCalls
        let allowed = config.backspaceResult
            && (config.backspaceFailureCall == nil || config.backspaceFailureCall != callNumber)
        let callback = config.afterCall
        lock.unlock()
        callback?()
        return allowed
    }

    func type(_ text: String) -> Bool {
        log.record(.type(text))
        lock.lock()
        typeCalls += 1
        let callNumber = typeCalls
        let allowed = config.typeResult
            && (config.typeFailureCall == nil || config.typeFailureCall != callNumber)
        let callback = config.afterCall
        lock.unlock()
        callback?()
        return allowed
    }

    func pressCopy() -> Bool {
        log.record(.copy)
        lock.lock()
        copyCalls += 1
        let allowed = config.copyResult
        let copyText = config.copyText
        let delay = config.copyDelayPolls
        let callback = config.afterCall
        lock.unlock()

        if allowed, let copyText {
            if let delay {
                clipboard.scheduleCopy(copyText, afterPolls: delay)
            } else {
                clipboard.applyCopy(copyText)
            }
        }
        callback?()
        return allowed
    }

    func pressPaste() -> Bool {
        log.record(.paste)
        lock.lock()
        pasteCalls += 1
        let allowed = config.pasteResult
        let callback = config.afterCall
        lock.unlock()
        callback?()
        return allowed
    }

    func heldModifiers() -> [String] {
        read { $0.heldModifierNames }
    }

    private func read<T>(_ body: (Config) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(config)
    }

    private func write(_ body: (inout Config) -> Void) {
        lock.lock()
        body(&config)
        lock.unlock()
    }
}

/// Ручные монотонные часы: двигаются сном `FakeSleeper` и вручную.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
final class FakeClock: Clock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: UInt64

    init(start: UInt64 = 0) {
        self.current = start
    }

    func nowMs() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(milliseconds: Int) {
        lock.lock()
        current += UInt64(max(0, milliseconds))
        lock.unlock()
    }
}

/// Ожидание без сна: двигает часы и пишет в журнал.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
final class FakeSleeper: Sleeper, @unchecked Sendable {
    private struct Config {
        var multiplier = 1
        var onSleep: (@Sendable (_ milliseconds: Int, _ callNumber: Int) -> Void)?
    }

    private let lock = NSLock()
    private let log: CallLog
    private let clock: FakeClock
    private var config = Config()
    private var sleepNumber = 0

    init(log: CallLog, clock: FakeClock) {
        self.log = log
        self.clock = clock
    }

    /// Во сколько раз сон длится дольше запрошенного (проверка абсолютного срока).
    var multiplier: Int {
        get { read { $0.multiplier } }
        set { write { $0.multiplier = newValue } }
    }

    /// Вызывается после сдвига часов: длительность паузы и номер вызова.
    var onSleep: (@Sendable (_ milliseconds: Int, _ callNumber: Int) -> Void)? {
        get { read { $0.onSleep } }
        set { write { $0.onSleep = newValue } }
    }

    func sleep(milliseconds: Int) {
        log.record(.sleep(milliseconds))
        lock.lock()
        sleepNumber += 1
        let callNumber = sleepNumber
        let multiplier = config.multiplier
        let callback = config.onSleep
        lock.unlock()

        clock.advance(milliseconds: milliseconds * multiplier)
        callback?(milliseconds, callNumber)
    }

    private func read<T>(_ body: (Config) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(config)
    }

    private func write(_ body: (inout Config) -> Void) {
        lock.lock()
        body(&config)
        lock.unlock()
    }
}

/// AX-подставка: запоминает ответы на чтение выделения и текста перед курсором.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
final class FakeTextReader: FocusedTextReader, @unchecked Sendable {
    private struct Config {
        var selection: SelectionRead = .empty
        var caret: CaretRead = .failed
        var selectBeforeCaretResult = true
        var role: String?
    }

    private let lock = NSLock()
    private let log: CallLog
    private var config = Config()
    private var focusedRoleCalls = 0

    init(log: CallLog) {
        self.log = log
    }

    var selection: SelectionRead {
        get { read { $0.selection } }
        set { write { $0.selection = newValue } }
    }

    var caret: CaretRead {
        get { read { $0.caret } }
        set { write { $0.caret = newValue } }
    }

    var selectBeforeCaretResult: Bool {
        get { read { $0.selectBeforeCaretResult } }
        set { write { $0.selectBeforeCaretResult = newValue } }
    }

    var role: String? {
        get { read { $0.role } }
        set { write { $0.role = newValue } }
    }

    var focusedRoleCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return focusedRoleCalls
    }

    func readSelection() -> SelectionRead {
        log.record(.axReadSelection)
        lock.lock()
        defer { lock.unlock() }
        return config.selection
    }

    func textBeforeCaret(length: Int) -> CaretRead {
        log.record(.axTextBeforeCaret(length))
        lock.lock()
        defer { lock.unlock() }
        return config.caret
    }

    func selectBeforeCaret(length: Int) -> Bool {
        log.record(.axSelectBeforeCaret(length))
        lock.lock()
        defer { lock.unlock() }
        return config.selectBeforeCaretResult
    }

    func focusedRole() -> String? {
        lock.lock()
        defer { lock.unlock() }
        focusedRoleCalls += 1
        return config.role
    }

    private func read<T>(_ body: (Config) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(config)
    }

    private func write(_ body: (inout Config) -> Void) {
        lock.lock()
        body(&config)
        lock.unlock()
    }
}

/// Переключатель раскладок с настраиваемым отказом и наблюдателем.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
final class FakeSwitcher: InputSourceSwitcher, @unchecked Sendable {
    private struct Config {
        var selectResult = true
        var failingIDs: Set<LayoutID> = []
        var onSelect: (@Sendable (LayoutID) -> Void)?
    }

    private let lock = NSLock()
    private let log: CallLog
    private var config = Config()

    init(log: CallLog) {
        self.log = log
    }

    var selectResult: Bool {
        get { read { $0.selectResult } }
        set { write { $0.selectResult = newValue } }
    }

    var failingIDs: Set<LayoutID> {
        get { read { $0.failingIDs } }
        set { write { $0.failingIDs = newValue } }
    }

    /// Вызывается после записи вызова: позволяет отменить токен «во время» переключения.
    var onSelect: (@Sendable (LayoutID) -> Void)? {
        get { read { $0.onSelect } }
        set { write { $0.onSelect = newValue } }
    }

    func select(_ id: LayoutID) -> Bool {
        log.record(.select(id))
        lock.lock()
        let result = config.selectResult && !config.failingIDs.contains(id)
        let callback = config.onSelect
        lock.unlock()
        callback?(id)
        return result
    }

    private func read<T>(_ body: (Config) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(config)
    }

    private func write(_ body: (inout Config) -> Void) {
        lock.lock()
        body(&config)
        lock.unlock()
    }
}

/// Проба защищённого ввода.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
final class FakeSecureInputProbe: SecureInputProbe, @unchecked Sendable {
    private let lock = NSLock()
    private let log: CallLog
    private var active = false

    init(log: CallLog) {
        self.log = log
    }

    var isActive: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return active
        }
        set {
            lock.lock()
            active = newValue
            lock.unlock()
        }
    }

    func isSecureInputActive() -> Bool {
        log.record(.secureInputCheck)
        lock.lock()
        defer { lock.unlock() }
        return active
    }
}

/// Наблюдение за мышью: по умолчанию считается работающим.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
final class FakePointerObservationProbe: PointerObservationProbe, @unchecked Sendable {
    private let lock = NSLock()
    private var observed: Bool
    private var responses: [Bool]
    private var calls = 0

    init(observed: Bool = true, responses: [Bool] = []) {
        self.observed = observed
        self.responses = responses
    }

    var isObserved: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return observed
        }
        set {
            lock.lock()
            observed = newValue
            lock.unlock()
        }
    }

    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }

    func setResponses(_ values: [Bool]) {
        lock.lock()
        responses = values
        lock.unlock()
    }

    func isPointerObserved() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        calls += 1
        if !responses.isEmpty {
            observed = responses.removeFirst()
        }
        return observed
    }
}

/// Журнал событий, который ничего не пишет наружу.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
final class FakeEventLog: EventLog, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [LogEvent] = []

    func record(_ event: LogEvent) {
        lock.lock()
        storage.append(event)
        lock.unlock()
    }

    var events: [LogEvent] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

/// Звуковой порт, который запоминает вызовы.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
final class FakeSoundPlayer: SoundPlayer, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [SoundCue] = []

    var cues: [SoundCue] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func play(_ cue: SoundCue) {
        lock.lock()
        storage.append(cue)
        lock.unlock()
    }
}

/// Планировщик с двумя режимами: выполнить сразу или накопить до `runPending()`.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
final class FakeScheduler: ConversionScheduler, @unchecked Sendable {
    private let lock = NSLock()
    private let runsImmediately: Bool
    private var pending: [@Sendable () -> Void] = []
    private var scheduled = 0

    init(immediate: Bool = true) {
        self.runsImmediately = immediate
    }

    func schedule(_ work: @escaping @Sendable () -> Void) {
        lock.lock()
        scheduled += 1
        if runsImmediately {
            lock.unlock()
            work()
        } else {
            pending.append(work)
            lock.unlock()
        }
    }

    var scheduledCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return scheduled
    }

    var pendingCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return pending.count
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

/// Сторож с ручным запуском: копит таймеры и выполняет их по требованию.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
final class FakeWatchdog: WatchdogScheduler, @unchecked Sendable {
    private struct Entry {
        let afterMs: Int
        let work: @Sendable () -> Void
    }

    private let lock = NSLock()
    private var entries: [Entry] = []

    func schedule(afterMs: Int, _ work: @escaping @Sendable () -> Void) {
        lock.lock()
        entries.append(Entry(afterMs: afterMs, work: work))
        lock.unlock()
    }

    /// Задержки всех ещё не запущенных таймеров в порядке постановки.
    var delays: [Int] {
        lock.lock()
        defer { lock.unlock() }
        return entries.map(\.afterMs)
    }

    var pendingCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    /// Запускает первый по поставленному таймеру; `false`, если таймеров нет.
    @discardableResult
    func fireNext() -> Bool {
        lock.lock()
        guard !entries.isEmpty else {
            lock.unlock()
            return false
        }
        let work = entries.removeFirst().work
        lock.unlock()
        work()
        return true
    }

    func fireAll() {
        while fireNext() {}
    }
}

/// Сценарий по клавише исправления: заданный исход и запомненные запросы и токены.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
final class FakeHandler: HotkeyHandling, @unchecked Sendable {
    private let lock = NSLock()
    private var storedOutcome: HotkeyOutcome
    private var storedRequests: [ConversionRequest] = []
    private var storedTokens: [OperationToken] = []

    init(outcome: HotkeyOutcome = .nothingSelected) {
        self.storedOutcome = outcome
    }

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

    var requests: [ConversionRequest] {
        lock.lock()
        defer { lock.unlock() }
        return storedRequests
    }

    var tokens: [OperationToken] {
        lock.lock()
        defer { lock.unlock() }
        return storedTokens
    }

    func run(_ request: ConversionRequest, token: OperationToken) -> HotkeyOutcome {
        lock.lock()
        storedRequests.append(request)
        storedTokens.append(token)
        let outcome = storedOutcome
        lock.unlock()
        return outcome
    }
}

/// Возврат задержанных нажатий: только счётчик и необязательное замыкание.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
final class FakeReleaser: HeldInputReleaser, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var callback: (@Sendable () -> Void)?

    var onRelease: (@Sendable () -> Void)? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return callback
        }
        set {
            lock.lock()
            callback = newValue
            lock.unlock()
        }
    }

    var calls: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func requestRelease() {
        lock.lock()
        count += 1
        let callback = callback
        lock.unlock()
        callback?()
    }
}

/// Активная программа, заданная вручную.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
final class FakeFrontmostAppProbe: FrontmostAppProbe, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    private var count = 0

    init(_ value: String? = nil) {
        self.value = value
    }

    var bundleID: String? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        set {
            lock.lock()
            value = newValue
            lock.unlock()
        }
    }

    var calls: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func frontmostBundleID() -> String? {
        lock.lock()
        count += 1
        let value = value
        lock.unlock()
        return value
    }
}

/// Каталог раскладок без TIS: состояние неизменяемо, поэтому проверяемое `Sendable`.
final class FakeLayoutCatalog: LayoutCatalog, Sendable {
    let layouts: [KeyboardLayout]
    let current: LayoutID?

    init(layouts: [KeyboardLayout] = Fixture.layouts, current: LayoutID? = nil) {
        self.layouts = layouts
        self.current = current
    }

    func enabledLayouts() -> [KeyboardLayout] {
        layouts
    }

    func currentLayoutID() -> LayoutID? {
        current
    }
}

/// Набор подставных портов и сценарии над ними, собранные одной строкой.
struct FakeWorld {
    let log: CallLog
    let clock: FakeClock
    let clipboard: FakeClipboard
    let synthesizer: FakeSynthesizer
    let sleeper: FakeSleeper
    let reader: FakeTextReader
    let switcher: FakeSwitcher
    let secureInput: FakeSecureInputProbe
    let pointer: FakePointerObservationProbe
    let eventLog: FakeEventLog
    let replaceWord: ReplaceWord
    let convertSelection: ConvertSelection
    let handleHotkey: HandleHotkey
    let frontmost: FakeFrontmostAppProbe
    let applyAuto: ApplyAutoCorrection

    init(initialClipboard: String? = nil, initialChangeCount: Int = 41) {
        let log = CallLog()
        let clock = FakeClock()
        let clipboard = FakeClipboard(
            log: log,
            initialText: initialClipboard,
            initialChangeCount: initialChangeCount
        )
        let synthesizer = FakeSynthesizer(log: log, clipboard: clipboard)
        let sleeper = FakeSleeper(log: log, clock: clock)
        let reader = FakeTextReader(log: log)
        let switcher = FakeSwitcher(log: log)
        let secureInput = FakeSecureInputProbe(log: log)
        let pointer = FakePointerObservationProbe()
        let eventLog = FakeEventLog()
        let frontmost = FakeFrontmostAppProbe()

        let replaceWord = ReplaceWord(
            reader: reader,
            switcher: switcher,
            synthesizer: synthesizer,
            eventLog: eventLog
        )
        let convertSelection = ConvertSelection(
            reader: reader,
            clipboard: clipboard,
            synthesizer: synthesizer,
            switcher: switcher,
            sleeper: sleeper,
            clock: clock,
            eventLog: eventLog
        )
        let handleHotkey = HandleHotkey(
            secureInput: secureInput,
            synthesizer: synthesizer,
            reader: reader,
            switcher: switcher,
            eventLog: eventLog,
            replaceWord: replaceWord,
            convertSelection: convertSelection
        )
        let applyAuto = ApplyAutoCorrection(
            secureInput: secureInput,
            frontmost: frontmost,
            synthesizer: synthesizer,
            reader: reader,
            switcher: switcher,
            eventLog: eventLog,
            pointer: pointer
        )

        self.log = log
        self.clock = clock
        self.clipboard = clipboard
        self.synthesizer = synthesizer
        self.sleeper = sleeper
        self.reader = reader
        self.switcher = switcher
        self.secureInput = secureInput
        self.pointer = pointer
        self.eventLog = eventLog
        self.replaceWord = replaceWord
        self.convertSelection = convertSelection
        self.handleHotkey = handleHotkey
        self.frontmost = frontmost
        self.applyAuto = applyAuto
    }
}

/// Буфер набора из строки, набранной в заданной раскладке.
func typedBuffer(_ text: String, in layout: KeyboardLayout) -> TypingBuffer {
    var buffer = TypingBuffer()
    for key in typed(text, in: layout) {
        buffer.append(key)
    }
    return buffer
}

/// Запрос на операцию с умолчаниями, чтобы тесты читались коротко.
func conversionRequest(
    buffer: TypingBuffer = TypingBuffer(),
    undo: WordReplacement? = nil,
    settings: Settings = Settings(),
    pair: LayoutPair? = Fixture.abcWin,
    currentLayout: LayoutID? = nil,
    frontmostBundleID: String? = nil,
    bufferLoss: BufferLoss? = nil
) -> ConversionRequest {
    ConversionRequest(
        buffer: buffer,
        undo: undo,
        settings: settings,
        pair: pair,
        currentLayout: currentLayout,
        frontmostBundleID: frontmostBundleID,
        bufferLoss: bufferLoss
    )
}
