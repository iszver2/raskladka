import Foundation
import Testing
@testable import RaskladkaApplication
import RaskladkaDomain
import RaskladkaTestSupport

private let abc = Fixture.layout("ABC")
private let russianWin = Fixture.layout("RussianWin")

private final class AutoMarker: @unchecked Sendable {
    let label: String

    init(_ label: String) {
        self.label = label
    }
}

private struct AutoParsedEffects {
    var starts: [(request: ConversionRequest, token: OperationToken, generation: UInt64)] = []
    var autos: [(request: AutoApplyRequest, token: OperationToken, generation: UInt64)] = []
    var evals: [AutoQuery] = []
    var remember: [String] = []
    var watchdogs: [(generation: UInt64, phase: WatchdogPhase, afterMs: Int)] = []
    var releaseRequests = 0
    var logs: [LogEvent] = []
    var doubts: [(stored: LayoutID, symbol: LayoutID, system: LayoutID?)] = []
    var corrected: [(from: LayoutID, to: LayoutID)] = []
    var stalls = 0
    var sounds: [SoundCue] = []
}

private func autoParse(_ effects: [PipelineEffect]) -> AutoParsedEffects {
    var result = AutoParsedEffects()
    for effect in effects {
        switch effect {
        case .startOperation(let request, let token, let generation):
            result.starts.append((request: request, token: token, generation: generation))
        case .evaluateAuto(let query):
            result.evals.append(query)
        case .startAutoOperation(let request, let token, let generation):
            result.autos.append((request: request, token: token, generation: generation))
        case .rememberException(let core):
            result.remember.append(core)
        case .requestRelease:
            result.releaseRequests += 1
        case .scheduleWatchdog(let generation, let phase, let afterMs):
            result.watchdogs.append((generation: generation, phase: phase, afterMs: afterMs))
        case .log(let event):
            result.logs.append(event)
            if case .layoutDoubt(let stored, let symbol, let system) = event {
                result.doubts.append(
                    (stored: stored, symbol: symbol, system: system)
                )
            }
        case .layoutCorrected(let from, let to):
            result.corrected.append((from: from, to: to))
        case .stalled:
            result.stalls += 1
        case .playSound(let cue):
            result.sounds.append(cue)
        }
    }
    return result
}

private func autoSettings(_ configure: (inout Settings) -> Void = { _ in }) -> Settings {
    var settings = Settings()
    settings.autoYo = true
    configure(&settings)
    return settings
}

private func makeAutoCore(
    settings: Settings = autoSettings(),
    layouts: [KeyboardLayout] = Fixture.layouts,
    pair: LayoutPair? = Fixture.abcWin,
    frontmost: String? = "com.example.app",
    currentLayout: LayoutID? = nil,
    holdLimitMs: Int = 1500,
    drainLimitMs: Int = 1000
) -> PipelineCore {
    var core = PipelineCore(holdLimitMs: holdLimitMs, drainLimitMs: drainLimitMs)
    core.update(settings: settings)
    core.update(layouts: layouts, pair: pair)
    core.update(currentLayout: currentLayout)
    _ = core.contextChanged(frontmostBundleID: frontmost)
    core.resume()
    return core
}

private func autoKey(_ character: Character, in layout: KeyboardLayout = abc) -> InputEvent {
    guard let stroke = layout.stroke(for: character) else {
        preconditionFailure("В раскладке \(layout.name) нет символа «\(character)»")
    }
    let shift = stroke.level == .shift || stroke.level == .shiftCaps
    return .key(press(stroke.keyCode, layout: layout, shift: shift))
}

private func autoSpace(in layout: KeyboardLayout = abc) -> InputEvent {
    .key(press(.space, layout: layout))
}

private let autoHotkeyDown = InputEvent.key(press(.f18, layout: abc))
private let autoHotkeyUp = InputEvent.keyUp(.f18)

private func autoSend(
    _ core: inout PipelineCore,
    _ event: InputEvent,
    origin: EventOrigin = .user,
    held label: String = "",
    systemLayout: LayoutID? = nil
) -> (Disposition, [PipelineEffect]) {
    core.handle(
        event,
        origin: origin,
        makeHeld: { HeldEvent(payload: AutoMarker(label)) },
        makeToken: { OperationToken() },
        systemLayout: systemLayout
    )
}

private func autoType(
    _ text: String,
    into core: inout PipelineCore,
    in layout: KeyboardLayout = abc
) {
    for character in text {
        if character == " " {
            _ = autoSend(&core, autoSpace(in: layout))
        } else {
            _ = autoSend(&core, autoKey(character, in: layout))
        }
    }
}

private func captureQuery(
    _ core: inout PipelineCore,
    word: String = "ghbdtn",
    in layout: KeyboardLayout = abc
) throws -> AutoQuery {
    autoType(word, into: &core, in: layout)
    let (disposition, effects) = autoSend(&core, autoSpace(in: layout))
    #expect(disposition == .pass)
    return try #require(autoParse(effects).evals.last)
}

private func switchDecision(for query: AutoQuery) throws -> AutoDecision {
    let replacement = try #require(
        TypedWordConversion().replacement(for: query.segment, pair: query.pair)
    )
    return .switchLayout(replacement, originalCore: "ghbdtn")
}

private func yoCorrection() throws -> TextCorrection {
    try #require(
        TextCorrection(
            expectedText: "еще ",
            insertText: "ещё ",
            switchTo: nil,
            restoreLayout: nil,
            kinds: [.yo]
        )
    )
}

private func rememberComesBeforeSound(_ effects: [PipelineEffect]) -> Bool {
    let remember = effects.firstIndex {
        if case .rememberException = $0 { return true }
        return false
    }
    let sound = effects.firstIndex {
        if case .playSound = $0 { return true }
        return false
    }
    guard let remember, let sound else { return false }
    return remember < sound
}

@Suite("PipelineCore: автоисправления")
struct PipelineCoreAutoTests {
    @Test("Инертность: при выключенных функциях запроса оценки нет")
    func inertWhenAutoDisabled() {
        var core = makeAutoCore(settings: Settings())
        var dispositions: [Disposition] = []
        var effects: [PipelineEffect] = []
        for _ in 0..<2 {
            for character in "ghbdtn " {
                let event = character == " " ? autoSpace() : autoKey(character)
                let (disposition, produced) = autoSend(&core, event)
                dispositions.append(disposition)
                effects.append(contentsOf: produced)
            }
        }
        let (triggerDisposition, triggerEffects) = autoSend(&core, autoHotkeyDown)
        dispositions.append(triggerDisposition)
        effects.append(contentsOf: triggerEffects)

        let parsed = autoParse(effects)
        #expect(dispositions.dropLast().allSatisfy { $0 == .pass })
        #expect(dispositions.last == .swallow)
        #expect(parsed.evals.isEmpty)
        #expect(parsed.autos.isEmpty)
        #expect(parsed.starts.count == 1)
        #expect(parsed.watchdogs.count == 1)
        #expect(parsed.watchdogs.first?.phase == .operation)
        #expect(parsed.watchdogs.first?.afterMs == 1500)
        #expect(parsed.remember.isEmpty)
        #expect(parsed.starts.first?.request.undo == nil)
    }

    @Test("Запрос оценки после первого и второго слова; признаки и эпоха верны")
    func requestsEvaluationAfterSpace() throws {
        var core = makeAutoCore(settings: autoSettings(), currentLayout: russianWin.id)
        let first = try captureQuery(&core, word: "ghbdtn")
        #expect(first.segment.text == "ghbdtn ")
        #expect(first.epoch == core.inputEpoch)
        #expect(first.bufferRevision == core.buffer.revision)
        #expect(first.pair == Fixture.abcWin)
        // Память ядра следует за нажатиями, даже если уведомления не было.
        #expect(first.currentLayout == abc.id)
        #expect(first.frontmostBundleID == "com.example.app")
        #expect(!first.precededBySpaceInBuffer)
        #expect(first.segment.range.lowerBound == 0)

        let second = try captureQuery(&core, word: "abc")
        #expect(second.segment.text == "abc ")
        #expect(second.precededBySpaceInBuffer)
        #expect(second.segment.range.lowerBound > 0)
        #expect(second.epoch == core.inputEpoch)
    }

    @Test("Запрос не создаётся для двойного пробела, длинного слова, literal и смеси раскладок")
    func rejectsInvalidSegments() throws {
        // Два пробела подряд: на втором запроса нет.
        var doubleSpaceCore = makeAutoCore(settings: autoSettings())
        autoType("ghbdtn", into: &doubleSpaceCore)
        let (_, firstSpace) = autoSend(&doubleSpaceCore, autoSpace())
        #expect(autoParse(firstSpace).evals.count == 1)
        let (secondDisposition, secondEffects) = autoSend(&doubleSpaceCore, autoSpace())
        #expect(secondDisposition == .pass)
        #expect(autoParse(secondEffects).evals.isEmpty)

        // Слово из 41 клавиши не оценивается, из 40 — оценивается.
        var longCore = makeAutoCore(settings: autoSettings())
        autoType(String(repeating: "a", count: 41), into: &longCore)
        let (_, longEffects) = autoSend(&longCore, autoSpace())
        #expect(autoParse(longEffects).evals.isEmpty)

        var fortyCore = makeAutoCore(settings: autoSettings())
        autoType(String(repeating: "a", count: 40), into: &fortyCore)
        let (_, fortyEffects) = autoSend(&fortyCore, autoSpace())
        #expect(autoParse(fortyEffects).evals.count == 1)

        // literal-клавиша в слове.
        var literalCore = makeAutoCore(settings: autoSettings())
        _ = autoSend(&literalCore, autoKey("a"))
        let literal = InputEvent.key(
            press(KeyCode(rawValue: 83), text: "1", layout: abc)
        )
        _ = autoSend(&literalCore, literal)
        let (_, literalEffects) = autoSend(&literalCore, autoSpace())
        #expect(autoParse(literalEffects).evals.isEmpty)

        // Смешанные раскладки в слове, включая пробел из другой раскладки.
        var mixedCore = makeAutoCore(settings: autoSettings())
        _ = autoSend(&mixedCore, autoKey("g"))
        _ = autoSend(&mixedCore, autoKey("й", in: russianWin))
        let (_, mixedEffects) = autoSend(&mixedCore, autoSpace())
        #expect(autoParse(mixedEffects).evals.isEmpty)

        var mixedSpaceCore = makeAutoCore(settings: autoSettings())
        _ = autoSend(&mixedSpaceCore, autoKey("g"))
        let (_, mixedSpaceEffects) = autoSend(&mixedSpaceCore, autoSpace(in: russianWin))
        #expect(autoParse(mixedSpaceEffects).evals.isEmpty)
    }

    @Test("Запрос не создаётся для программы из списка автоисключений и при неизвестной программе")
    func disabledBundleIDs() {
        var settings = autoSettings()
        settings.autoDisabledBundleIDs = ["com.example.bad"]

        var blocked = makeAutoCore(settings: settings, frontmost: "com.example.bad")
        autoType("ghbdtn", into: &blocked)
        let (_, blockedEffects) = autoSend(&blocked, autoSpace())
        #expect(autoParse(blockedEffects).evals.isEmpty)

        var unknown = makeAutoCore(settings: settings, frontmost: nil)
        autoType("ghbdtn", into: &unknown)
        let (_, unknownEffects) = autoSend(&unknown, autoSpace())
        #expect(autoParse(unknownEffects).evals.isEmpty)

        var allowed = makeAutoCore(settings: settings, frontmost: "com.example.app")
        autoType("ghbdtn", into: &allowed)
        let (_, allowedEffects) = autoSend(&allowed, autoSpace())
        #expect(autoParse(allowedEffects).evals.count == 1)
    }

    @Test("Возвращённый пробел не запрашивает оценку, отпускание эпоху не меняет")
    func releasedSpaceAndKeyUp() throws {
        var core = makeAutoCore(settings: autoSettings())
        _ = autoSend(&core, autoKey("a"))
        let (_, startEffects) = autoSend(&core, autoHotkeyDown)
        let start = try #require(autoParse(startEffects).starts.first)
        let (holdDisposition, _) = autoSend(&core, autoSpace(), held: "space")
        #expect(holdDisposition == .hold)
        _ = core.operationFinished(generation: start.generation, outcome: .nothingSelected)
        _ = core.takeHeldBatch()

        let (releasedDisposition, releasedEffects) = autoSend(
            &core,
            autoSpace(),
            origin: .released(generation: start.generation)
        )
        #expect(releasedDisposition == .pass)
        #expect(autoParse(releasedEffects).evals.isEmpty)

        let before = core.inputEpoch
        _ = autoSend(&core, autoHotkeyUp)
        _ = autoSend(&core, .keyUp(.space))
        #expect(core.inputEpoch == before)
    }

    @Test("Эпоха ввода растёт по правилам и не растёт на повторе обновлений")
    func inputEpochRules() throws {
        var core = makeAutoCore(settings: Settings())
        let initial = core.inputEpoch

        _ = autoSend(&core, autoHotkeyUp)
        #expect(core.inputEpoch == initial)

        _ = autoSend(&core, autoKey("a"))
        #expect(core.inputEpoch == initial + 1)

        // Возвращённое нажатие.
        let beforeReleased = core.inputEpoch
        _ = autoSend(&core, autoKey("b"), origin: .released(generation: 0))
        #expect(core.inputEpoch == beforeReleased + 1)

        // Потеря контекста и смена программы.
        let beforeMouse = core.inputEpoch
        _ = autoSend(&core, .mouseDown)
        #expect(core.inputEpoch == beforeMouse + 1)
        let beforeContext = core.inputEpoch
        _ = core.contextChanged(frontmostBundleID: "com.example.other")
        #expect(core.inputEpoch == beforeContext + 1)

        // Остановка и возобновление.
        let beforeStop = core.inputEpoch
        _ = core.stop()
        #expect(core.inputEpoch == beforeStop + 1)
        let beforeResume = core.inputEpoch
        core.resume()
        #expect(core.inputEpoch == beforeResume + 1)

        // Обновления: только при реальном изменении.
        let beforeSettings = core.inputEpoch
        core.update(settings: Settings())
        #expect(core.inputEpoch == beforeSettings)
        var changed = Settings()
        changed.autoYo = true
        core.update(settings: changed)
        #expect(core.inputEpoch == beforeSettings + 1)
        core.update(settings: changed)
        #expect(core.inputEpoch == beforeSettings + 1)

        let beforeLayouts = core.inputEpoch
        core.update(layouts: Fixture.layouts, pair: Fixture.abcWin)
        #expect(core.inputEpoch == beforeLayouts)
        core.update(layouts: Fixture.layouts, pair: Fixture.abcRu)
        #expect(core.inputEpoch == beforeLayouts + 1)
        core.update(layouts: Fixture.layouts, pair: Fixture.abcRu)
        #expect(core.inputEpoch == beforeLayouts + 1)

        // Ядро уже знает раскладку последнего нажатия: повтор эпоху не двигает.
        let beforeCurrent = core.inputEpoch
        core.update(currentLayout: core.currentLayout)
        #expect(core.inputEpoch == beforeCurrent)
        core.update(currentLayout: russianWin.id)
        #expect(core.inputEpoch == beforeCurrent + 1)
        core.update(currentLayout: russianWin.id)
        #expect(core.inputEpoch == beforeCurrent + 1)

        let beforeSecure = core.inputEpoch
        core.update(secureInput: false)
        #expect(core.inputEpoch == beforeSecure)
        core.update(secureInput: true)
        #expect(core.inputEpoch == beforeSecure + 1)
        core.update(secureInput: true)
        #expect(core.inputEpoch == beforeSecure + 1)
        core.update(secureInput: false)

        // Начало операции: нажатие клавиши исправления и старт операции.
        let beforeOperation = core.inputEpoch
        _ = autoSend(&core, autoHotkeyDown)
        #expect(core.inputEpoch == beforeOperation + 2)

        // Заблокированная клавиша тоже растит эпоху.
        var disabled = Settings()
        disabled.enabled = false
        var blockedCore = makeAutoCore(settings: disabled)
        let blockedInitial = blockedCore.inputEpoch
        let (blockedDisposition, _) = autoSend(&blockedCore, autoKey("a"))
        #expect(blockedDisposition == .pass)
        #expect(blockedCore.inputEpoch == blockedInitial + 1)
    }

    @Test("autoEvaluated запускает операцию при тех же условиях")
    func autoEvaluatedStartsOperation() throws {
        var core = makeAutoCore(settings: autoSettings())
        let query = try captureQuery(&core)
        let decision = try switchDecision(for: query)
        let token = OperationToken()
        let effects = core.autoEvaluated(query: query, decision: decision, makeToken: { token })
        let parsed = autoParse(effects)

        #expect(!core.isIdle)
        #expect(parsed.autos.count == 1)
        let start = try #require(parsed.autos.first)
        #expect(start.token === token)
        #expect(start.request.action == .apply(decision))
        #expect(start.request.expectedBundleID == "com.example.app")
        #expect(start.request.precededBySpaceInBuffer == query.precededBySpaceInBuffer)
        #expect(start.generation == core.generation)
        #expect(parsed.watchdogs.count == 1)
        #expect(parsed.watchdogs.first?.generation == start.generation)
        #expect(parsed.watchdogs.first?.phase == .operation)
        #expect(parsed.watchdogs.first?.afterMs == 1500)
        guard case .busy(let operation) = core.phase else {
            Issue.record("После autoEvaluated ядро должно быть в фазе busy")
            return
        }
        #expect(operation.generation == start.generation)

        // Фаза не idle.
        #expect(
            core.autoEvaluated(
                query: query,
                decision: decision,
                makeToken: { OperationToken() }
            ).isEmpty
        )
    }

    @Test("autoEvaluated молчит при nil-решении и после любого изменения контекста")
    func autoEvaluatedRejectsStaleQuery() throws {
        var nilCore = makeAutoCore(settings: autoSettings())
        let nilQuery = try captureQuery(&nilCore)
        #expect(
            nilCore.autoEvaluated(
                query: nilQuery,
                decision: nil,
                makeToken: { OperationToken() }
            ).isEmpty
        )
        #expect(nilCore.isIdle)

        for variant in 0..<7 {
            var core = makeAutoCore(settings: autoSettings())
            let query = try captureQuery(&core)
            switch variant {
            case 0:
                _ = autoSend(&core, autoKey("x"))
            case 1:
                _ = autoSend(&core, autoHotkeyDown)
            case 2:
                _ = autoSend(&core, .mouseDown)
            case 3:
                _ = core.contextChanged(frontmostBundleID: "com.example.other")
            case 4:
                core.update(currentLayout: russianWin.id)
            case 5:
                var changed = autoSettings()
                changed.autoYo = false
                core.update(settings: changed)
            case 6:
                _ = autoSend(&core, .focusChanged)
            default:
                break
            }
            let decision = try switchDecision(for: query)
            let effects = core.autoEvaluated(
                query: query,
                decision: decision,
                makeToken: { OperationToken() }
            )
            #expect(effects.isEmpty, "вариант \(variant)")
            if variant == 1 {
                guard case .busy = core.phase else {
                    Issue.record("Клавиша исправления должна запустить обычную операцию")
                    return
                }
            } else {
                #expect(core.isIdle, "вариант \(variant)")
            }
        }
    }

    @Test("autoSwitched: замена буфера, отмена словом и исключение")
    func autoSwitchedOutcomeAndUndo() throws {
        var settings = autoSettings()
        settings.switchLayoutAfterConversion = false
        var core = makeAutoCore(settings: settings, currentLayout: russianWin.id)
        let query = try captureQuery(&core)
        let replacement = try #require(
            TypedWordConversion().replacement(for: query.segment, pair: Fixture.abcWin)
        )
        let decision = AutoDecision.switchLayout(replacement, originalCore: "ghbdtn")
        let startEffects = core.autoEvaluated(
            query: query,
            decision: decision,
            makeToken: { OperationToken() }
        )
        let start = try #require(autoParse(startEffects).autos.first)
        _ = core.operationFinished(
            generation: start.generation,
            outcome: .autoSwitched(replacement, originalCore: "ghbdtn")
        )
        #expect(core.buffer.keys.map(\.text).joined() == replacement.newKeys.map(\.text).joined())

        let expectedUndo = replacement.undo(restoring: abc.id)
        guard let undo = core.undo else {
            Issue.record("После autoSwitched должна быть запись отмены")
            return
        }
        #expect(undo.autoOriginalCore == "ghbdtn")
        guard case .word(let storedReplacement, let revision) = undo.kind else {
            Issue.record("Запись отмены должна быть словом")
            return
        }
        #expect(storedReplacement == expectedUndo)
        #expect(revision == core.buffer.revision)

        let (triggerDisposition, triggerEffects) = autoSend(&core, autoHotkeyDown)
        #expect(triggerDisposition == .swallow)
        let triggerParsed = autoParse(triggerEffects)
        let manualStart = try #require(triggerParsed.starts.first)
        #expect(triggerParsed.autos.isEmpty)
        #expect(manualStart.request.undo == expectedUndo)
        #expect(manualStart.request.settings.switchLayoutAfterConversion)

        let undoEffects = core.operationFinished(
            generation: manualStart.generation,
            outcome: .wordReplaced(expectedUndo, isUndo: true)
        )
        #expect(core.buffer.keys.map(\.text).joined() == "ghbdtn ")
        #expect(core.undo == nil)
        #expect(autoParse(undoEffects).remember == ["ghbdtn"])
        #expect(rememberComesBeforeSound(undoEffects))
    }

    @Test("autoTextCorrected: сброс буфера, отмена текстом, звук и исключение")
    func autoTextCorrectedAndUndo() throws {
        var core = makeAutoCore(settings: autoSettings())
        let query = try captureQuery(&core, word: "еще", in: russianWin)
        let correction = try yoCorrection()
        let decision = AutoDecision.text(correction, kind: .yo, originalCore: "еще")
        let startEffects = core.autoEvaluated(
            query: query,
            decision: decision,
            makeToken: { OperationToken() }
        )
        let start = try #require(autoParse(startEffects).autos.first)
        let finishEffects = core.operationFinished(
            generation: start.generation,
            outcome: .autoTextCorrected(correction, kind: .yo, originalCore: "еще")
        )
        #expect(core.buffer.isEmpty)
        #expect(autoParse(finishEffects).sounds == [.autoCorrected])

        guard let undo = core.undo else {
            Issue.record("После autoTextCorrected должна быть запись отмены")
            return
        }
        #expect(undo.autoOriginalCore == "еще")
        guard case .text(let storedCorrection, let kind, let preceded) = undo.kind else {
            Issue.record("Запись отмены должна быть текстом")
            return
        }
        #expect(storedCorrection == correction.inverse)
        #expect(kind == .yo)
        #expect(!preceded)

        let (triggerDisposition, triggerEffects) = autoSend(&core, autoHotkeyDown)
        #expect(triggerDisposition == .swallow)
        let triggerParsed = autoParse(triggerEffects)
        #expect(triggerParsed.starts.isEmpty)
        let autoStart = try #require(triggerParsed.autos.first)
        #expect(
            autoStart.request.action
                == .undoText(correction.inverse, kind: .yo, originalCore: "еще")
        )
        #expect(!autoStart.request.precededBySpaceInBuffer)
        #expect(core.undo == nil)

        let undoneEffects = core.operationFinished(
            generation: autoStart.generation,
            outcome: .autoTextUndone(kind: .yo, originalCore: "еще")
        )
        #expect(core.buffer.isEmpty)
        #expect(core.undo == nil)
        let undoneParsed = autoParse(undoneEffects)
        #expect(undoneParsed.remember == ["еще"])
        #expect(undoneParsed.sounds == [.undone])
        #expect(rememberComesBeforeSound(undoneEffects))
    }

    @Test("autoSkipped не меняет буфер, autoPartial сбрасывает и молчит/звучит по таблице")
    func autoSkippedAndPartial() throws {
        var skippedCore = makeAutoCore(settings: autoSettings())
        let skippedQuery = try captureQuery(&skippedCore)
        let skippedDecision = try switchDecision(for: skippedQuery)
        let skippedStart = try #require(
            autoParse(
                skippedCore.autoEvaluated(
                    query: skippedQuery,
                    decision: skippedDecision,
                    makeToken: { OperationToken() }
                )
            ).autos.first
        )
        let bufferBefore = skippedCore.buffer
        let skippedEffects = skippedCore.operationFinished(
            generation: skippedStart.generation,
            outcome: .autoSkipped(.textMismatch)
        )
        #expect(skippedCore.buffer == bufferBefore)
        #expect(skippedCore.undo == nil)
        #expect(autoParse(skippedEffects).sounds.isEmpty)
        #expect(autoParse(skippedEffects).remember.isEmpty)

        var partialCore = makeAutoCore(settings: autoSettings())
        let partialQuery = try captureQuery(&partialCore)
        let partialDecision = try switchDecision(for: partialQuery)
        let partialStart = try #require(
            autoParse(
                partialCore.autoEvaluated(
                    query: partialQuery,
                    decision: partialDecision,
                    makeToken: { OperationToken() }
                )
            ).autos.first
        )
        let partialEffects = partialCore.operationFinished(
            generation: partialStart.generation,
            outcome: .autoPartial
        )
        #expect(partialCore.buffer.isEmpty)
        #expect(partialCore.undo == nil)
        #expect(autoParse(partialEffects).sounds == [.refused])
        #expect(autoParse(partialEffects).remember.isEmpty)
    }

    /// Ёфикация первого слова: буфер пуст, на экране «ещё ».
    private func coreAfterYo() throws -> PipelineCore {
        var core = makeAutoCore(settings: autoSettings())
        let query = try captureQuery(&core, word: "еще", in: russianWin)
        let correction = try yoCorrection()
        let effects = core.autoEvaluated(
            query: query,
            decision: .text(correction, kind: .yo, originalCore: "еще"),
            makeToken: { OperationToken() }
        )
        let start = try #require(autoParse(effects).autos.first)
        _ = core.operationFinished(
            generation: start.generation,
            outcome: .autoTextCorrected(correction, kind: .yo, originalCore: "еще")
        )
        #expect(core.buffer.isEmpty)
        return core
    }

    @Test("Слово сразу после ёфикации знает пробел перед собой")
    func wordAfterYoIsPrecededBySpace() throws {
        var core = try coreAfterYo()
        let query = try captureQuery(&core, word: "еще", in: russianWin)
        #expect(query.segment.range.lowerBound == 0)
        #expect(query.precededBySpaceInBuffer)
    }

    @Test("Пробел перед словом забыт после щелчка, стрелки, смены программы и лишнего Backspace")
    func ownSpaceIsForgotten() throws {
        let breakers: [(inout PipelineCore) -> Void] = [
            { _ = autoSend(&$0, .mouseDown) },
            { _ = autoSend(&$0, .key(press(.leftArrow, layout: russianWin))) },
            { _ = $0.contextChanged(frontmostBundleID: "com.example.other") },
            { _ = autoSend(&$0, .key(press(.delete, layout: russianWin))) },
            { core in
                _ = core.stop()
                core.resume()
            },
        ]
        for (index, breaker) in breakers.enumerated() {
            var core = try coreAfterYo()
            breaker(&core)
            let query = try captureQuery(&core, word: "еще", in: russianWin)
            #expect(!query.precededBySpaceInBuffer, "случай \(index)")
        }
    }

    @Test("Backspace внутри нового слова пробел перед ним не стирает")
    func backspaceInsideWordKeepsOwnSpace() throws {
        var core = try coreAfterYo()
        autoType("ещк", into: &core, in: russianWin)
        _ = autoSend(&core, .key(press(.delete, layout: russianWin)))
        let query = try captureQuery(&core, word: "е", in: russianWin)
        #expect(query.segment.text == "еще ")
        #expect(query.precededBySpaceInBuffer)
    }

    @Test("Нажатие между автоисправлением и отменой сбрасывает запись")
    func userKeyBetweenCorrectionAndUndo() throws {
        var core = makeAutoCore(settings: autoSettings())
        let query = try captureQuery(&core, word: "еще", in: russianWin)
        let correction = try yoCorrection()
        let decision = AutoDecision.text(correction, kind: .yo, originalCore: "еще")
        let start = try #require(
            autoParse(
                core.autoEvaluated(
                    query: query,
                    decision: decision,
                    makeToken: { OperationToken() }
                )
            ).autos.first
        )
        _ = core.operationFinished(
            generation: start.generation,
            outcome: .autoTextCorrected(correction, kind: .yo, originalCore: "еще")
        )
        #expect(core.undo != nil)

        let (keyDisposition, _) = autoSend(&core, autoKey("a"))
        #expect(keyDisposition == .pass)
        #expect(core.undo == nil)

        let (triggerDisposition, triggerEffects) = autoSend(&core, autoHotkeyDown)
        #expect(triggerDisposition == .swallow)
        let parsed = autoParse(triggerEffects)
        #expect(parsed.autos.isEmpty)
        #expect(parsed.starts.count == 1)
        #expect(parsed.starts.first?.request.undo == nil)
    }

    @Test("Нажатие во время авто-операции не создаёт запись отмены")
    func keyDuringAutoOperationSuppressesUndo() throws {
        var switchCore = makeAutoCore(settings: autoSettings())
        let switchQuery = try captureQuery(&switchCore)
        let replacement = try #require(
            TypedWordConversion().replacement(for: switchQuery.segment, pair: Fixture.abcWin)
        )
        let switchDecision = AutoDecision.switchLayout(replacement, originalCore: "ghbdtn")
        let switchStart = try #require(
            autoParse(
                switchCore.autoEvaluated(
                    query: switchQuery,
                    decision: switchDecision,
                    makeToken: { OperationToken() }
                )
            ).autos.first
        )
        let (holdDisposition, _) = autoSend(&switchCore, autoKey("x"), held: "x")
        #expect(holdDisposition == .hold)
        _ = switchCore.operationFinished(
            generation: switchStart.generation,
            outcome: .autoSwitched(replacement, originalCore: "ghbdtn")
        )
        #expect(
            switchCore.buffer.keys.map(\.text).joined()
                == replacement.newKeys.map(\.text).joined()
        )
        #expect(switchCore.undo == nil)

        var textCore = makeAutoCore(settings: autoSettings())
        let textQuery = try captureQuery(&textCore, word: "еще", in: russianWin)
        let correction = try yoCorrection()
        let textDecision = AutoDecision.text(correction, kind: .yo, originalCore: "еще")
        let textStart = try #require(
            autoParse(
                textCore.autoEvaluated(
                    query: textQuery,
                    decision: textDecision,
                    makeToken: { OperationToken() }
                )
            ).autos.first
        )
        _ = autoSend(&textCore, autoKey("x"), held: "x")
        _ = textCore.operationFinished(
            generation: textStart.generation,
            outcome: .autoTextCorrected(correction, kind: .yo, originalCore: "еще")
        )
        #expect(textCore.buffer.isEmpty)
        #expect(textCore.undo == nil)
    }

    @Test("«tot» с символами «еще» и ответом системы ABC дают AutoQuery с латинским словом")
    func autoQueryAfterStaleLayoutMemory() throws {
        var core = makeAutoCore(settings: autoSettings(), currentLayout: abc.id)
        var doubts: [(stored: LayoutID, symbol: LayoutID, system: LayoutID?)] = []
        for character in "еще" {
            let stroke = try #require(russianWin.stroke(for: character))
            let shift = stroke.level == .shift || stroke.level == .shiftCaps
            let event = InputEvent.key(
                press(stroke.keyCode, text: String(character), layout: abc, shift: shift)
            )
            let arbitration1 = core.beginLayoutArbitration(for: event, origin: .user)
            #expect(arbitration1)
            let (_, effects) = autoSend(&core, event, systemLayout: abc.id)
            doubts.append(contentsOf: autoParse(effects).doubts)
        }
        let (disposition, spaceEffects) = autoSend(&core, autoSpace(in: abc))
        #expect(disposition == .pass)
        let query = try #require(autoParse(spaceEffects).evals.last)
        #expect(query.segment.text == "tot ")
        #expect(query.segment.keys.allSatisfy { $0.layout == abc.id })
        #expect(query.currentLayout == abc.id)
        #expect(doubts.count == 1)
        #expect(doubts.first?.stored == abc.id)
        #expect(doubts.first?.symbol == russianWin.id)
        #expect(doubts.first?.system == abc.id)
    }

    @Test("«tot» с символами «еще» без ответа системы не дают AutoQuery")
    func autoQueryWithoutSystemAnswerIsNotCreated() throws {
        var core = makeAutoCore(settings: autoSettings(), currentLayout: abc.id)
        var doubts: [LayoutID?] = []
        for character in "еще" {
            let stroke = try #require(russianWin.stroke(for: character))
            let shift = stroke.level == .shift || stroke.level == .shiftCaps
            let event = InputEvent.key(
                press(stroke.keyCode, text: String(character), layout: abc, shift: shift)
            )
            let arbitration2 = core.beginLayoutArbitration(for: event, origin: .user)
            #expect(arbitration2)
            let (disposition, effects) = autoSend(&core, event)
            #expect(disposition == .pass)
            doubts.append(contentsOf: autoParse(effects).doubts.map(\.system))
            #expect(core.buffer.isEmpty)
            #expect(core.buffer.hasUnknownPrefix)
        }
        // В журнале одна запись на три нажатия: раскладка и ответ системы не менялись.
        #expect(doubts == [nil])
        let (disposition, spaceEffects) = autoSend(&core, autoSpace(in: abc))
        #expect(disposition == .pass)
        #expect(autoParse(spaceEffects).evals.isEmpty)
        #expect(core.buffer.lastWord() == nil)
    }

    @Test("один отказ, затем ответы ABC: остаток слова не переводится и AutoQuery не создаётся")
    func oneFailureThenAnswersHidesWordTail() throws {
        var core = makeAutoCore(settings: autoSettings(), currentLayout: abc.id)
        for (index, character) in "xghbdtn".enumerated() {
            let stroke = try #require(abc.stroke(for: character))
            let russianText = try #require(russianWin.text(for: stroke))
            let event = InputEvent.key(
                press(stroke.keyCode, text: russianText, layout: abc)
            )
            let arbitration3 = core.beginLayoutArbitration(for: event, origin: .user)
            #expect(arbitration3)
            let (disposition, effects) = autoSend(
                &core,
                event,
                systemLayout: index == 0 ? nil : abc.id
            )
            #expect(disposition == .pass)
            #expect(autoParse(effects).evals.isEmpty)
        }
        #expect(core.buffer.keys.map(\.text).joined() == "ghbdtn")
        #expect(core.buffer.hasUnknownPrefix)

        let (_, triggerEffects) = autoSend(&core, autoHotkeyDown)
        let start = try #require(autoParse(triggerEffects).starts.first)
        #expect(start.request.buffer.lastWord() == nil)
        _ = core.operationFinished(generation: start.generation, outcome: .nothingSelected)

        let (spaceDisposition, spaceEffects) = autoSend(&core, autoSpace(in: abc))
        #expect(spaceDisposition == .pass)
        #expect(autoParse(spaceEffects).evals.isEmpty)
        #expect(core.buffer.lastWord() == nil)
    }

    @Test("beginLayoutArbitration увеличивает эпоху только при проверке и отсекает старую автооценку")
    func beginArbitrationInvalidatesAutoQuery() throws {
        var core = makeAutoCore(settings: autoSettings(), currentLayout: abc.id)
        let query = try captureQuery(&core, word: "ghbdtn")
        let decision = try switchDecision(for: query)
        let epochBefore = core.inputEpoch

        let plain = autoKey("a", in: abc)
        let arbitration4 = core.beginLayoutArbitration(for: plain, origin: .user)
        #expect(!arbitration4)
        #expect(core.inputEpoch == epochBefore)

        let stroke = try #require(russianWin.stroke(for: "е"))
        let disputed = InputEvent.key(press(stroke.keyCode, text: "е", layout: abc))
        let arbitration5 = core.beginLayoutArbitration(for: disputed, origin: .user)
        #expect(arbitration5)
        #expect(core.inputEpoch == epochBefore + 1)

        let rejected = core.autoEvaluated(
            query: query,
            decision: decision,
            makeToken: { OperationToken() }
        )
        #expect(rejected.isEmpty)
        #expect(core.isIdle)

        let epochAfterBegin = core.inputEpoch
        let (disposition, keyEffects) = autoSend(&core, disputed, systemLayout: abc.id)
        #expect(disposition == .pass)
        #expect(autoParse(keyEffects).autos.isEmpty)
        #expect(core.isIdle)
        #expect(core.inputEpoch == epochAfterBegin + 1)
        #expect(core.buffer.keys.last?.text == "t")
    }

    @Test("Обычная ручная отмена не добавляет исключение")
    func manualUndoHasNoException() throws {
        var core = makeAutoCore(settings: Settings())
        autoType("ghbdtn", into: &core)
        let (_, firstEffects) = autoSend(&core, autoHotkeyDown)
        let first = try #require(autoParse(firstEffects).starts.first)
        let keys = typed("ghbdtn", in: abc)
        let replacement = try #require(
            TypedWordConversion().replacement(
                for: WordSegment(range: 0..<keys.count, keys: keys),
                pair: Fixture.abcWin
            )
        )
        _ = core.operationFinished(
            generation: first.generation,
            outcome: .wordReplaced(replacement, isUndo: false)
        )
        #expect(core.undo != nil)

        let (_, secondEffects) = autoSend(&core, autoHotkeyDown)
        let second = try #require(autoParse(secondEffects).starts.first)
        let undoReplacement = try #require(second.request.undo)
        let finishEffects = core.operationFinished(
            generation: second.generation,
            outcome: .wordReplaced(undoReplacement, isUndo: true)
        )
        #expect(core.buffer.keys.map(\.text).joined() == "ghbdtn")
        #expect(core.undo == nil)
        #expect(autoParse(finishEffects).remember.isEmpty)
    }
}
