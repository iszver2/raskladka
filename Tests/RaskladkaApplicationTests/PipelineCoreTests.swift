import Foundation
import Testing
@testable import RaskladkaApplication
import RaskladkaDomain
import RaskladkaTestSupport

private let abc = Fixture.layout("ABC")
private let russianWin = Fixture.layout("RussianWin")
private let russian = Fixture.layout("Russian")

/// Идентификатор задержанного события: положим его в непрозрачную обёртку.
private final class CoreMarker: @unchecked Sendable {
    let label: String

    init(_ label: String) {
        self.label = label
    }
}

/// Разобранный список эффектов: ядро ничего не выполняет само.
private struct ParsedEffects {
    var starts: [(request: ConversionRequest, token: OperationToken, generation: UInt64)] = []
    var autos: [(request: AutoApplyRequest, token: OperationToken, generation: UInt64)] = []
    var autoQueries: [AutoQuery] = []
    var watchdogs: [(generation: UInt64, phase: WatchdogPhase, afterMs: Int)] = []
    var releaseRequests = 0
    var logs: [LogEvent] = []
    var doubts: [(stored: LayoutID, symbol: LayoutID, system: LayoutID?)] = []
    var corrected: [(from: LayoutID, to: LayoutID)] = []
    var stalls = 0
    var sounds: [SoundCue] = []
}

private func parse(_ effects: [PipelineEffect]) -> ParsedEffects {
    var result = ParsedEffects()
    for effect in effects {
        switch effect {
        case .startOperation(let request, let token, let generation):
            result.starts.append((request: request, token: token, generation: generation))
        case .evaluateAuto(let query):
            result.autoQueries.append(query)
        case .startAutoOperation(let request, let token, let generation):
            result.autos.append((request: request, token: token, generation: generation))
        case .rememberException:
            break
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

private func labels(_ events: [HeldEvent]) -> [String] {
    events.compactMap { ($0.payload as? CoreMarker)?.label }
}

private func makeCore(
    settings: Settings = Settings(),
    layouts: [KeyboardLayout] = Fixture.layouts,
    pair: LayoutPair? = Fixture.abcWin,
    frontmost: String? = nil,
    currentLayout: LayoutID? = nil,
    holdLimitMs: Int = 1500,
    drainLimitMs: Int = 1000,
    resume: Bool = true
) -> PipelineCore {
    var core = PipelineCore(holdLimitMs: holdLimitMs, drainLimitMs: drainLimitMs)
    core.update(settings: settings)
    core.update(layouts: layouts, pair: pair)
    core.update(currentLayout: currentLayout)
    _ = core.contextChanged(frontmostBundleID: frontmost)
    if resume {
        core.resume()
    }
    return core
}

private func send(
    _ core: inout PipelineCore,
    _ event: InputEvent,
    origin: EventOrigin = .user,
    held label: String = "",
    systemLayout: LayoutID? = nil
) -> (Disposition, [PipelineEffect]) {
    core.handle(
        event,
        origin: origin,
        makeHeld: { HeldEvent(payload: CoreMarker(label)) },
        makeToken: { OperationToken() },
        systemLayout: systemLayout
    )
}

private func key(_ character: Character, in layout: KeyboardLayout = abc) -> InputEvent {
    guard let stroke = layout.stroke(for: character) else {
        preconditionFailure("В раскладке \(layout.name) нет символа «\(character)»")
    }
    let shift = stroke.level == .shift || stroke.level == .shiftCaps
    return .key(press(stroke.keyCode, layout: layout, shift: shift))
}

private let hotkeyUp = InputEvent.keyUp(.f18)
private let functionKey = InputEvent.key(press(KeyCode(rawValue: 122), layout: abc))

private func type(_ text: String, into core: inout PipelineCore, in layout: KeyboardLayout = abc) {
    for character in text {
        _ = send(&core, key(character, in: layout))
    }
}

/// Клавиша исправления несёт ту же раскладку из кэша, что и буквы.
private func trigger(
    _ core: inout PipelineCore,
    in layout: KeyboardLayout = abc
) -> (Disposition, [PipelineEffect]) {
    send(&core, InputEvent.key(press(.f18, layout: layout)))
}

private func makeReplacement(_ text: String = "ghbdtn") -> WordReplacement {
    let keys = typed(text, in: abc)
    let segment = WordSegment(range: 0..<keys.count, keys: keys)
    guard let replacement = TypedWordConversion().replacement(for: segment, pair: Fixture.abcWin) else {
        preconditionFailure("Тестовое слово не переводится")
    }
    return replacement
}

@Suite("PipelineCore")
struct PipelineCoreTests {
    @Test("П-1.1 idle: буквы копятся, клавиша исправления запускает операцию")
    func idleTrigger() throws {
        var core = makeCore(frontmost: "com.example.app", currentLayout: russianWin.id)
        type("ghbdtn", into: &core)
        #expect(core.buffer.keys.map(\.text).joined() == "ghbdtn")

        let (disposition, effects) = trigger(&core, in: russianWin)
        let parsed = parse(effects)

        #expect(disposition == .swallow)
        #expect(!core.isIdle)
        #expect(parsed.starts.count == 1)
        #expect(parsed.watchdogs.count == 1)
        #expect(parsed.watchdogs.first?.phase == .operation)
        #expect(parsed.watchdogs.first?.afterMs == 1500)

        let start = try #require(parsed.starts.first)
        #expect(start.request.buffer.keys.map(\.text).joined() == "ghbdtn")
        #expect(start.request.undo == nil)
        #expect(start.request.pair == Fixture.abcWin)
        #expect(start.request.currentLayout == russianWin.id)
        #expect(start.request.frontmostBundleID == "com.example.app")

        guard case .busy(let operation) = core.phase else {
            Issue.record("После клавиши исправления ядро должно быть в фазе busy")
            return
        }
        #expect(operation.generation == start.generation)
        #expect(operation.token === start.token)
        #expect(!operation.token.isCancelled)
    }

    @Test("П-1.2 автоповтор и отпускание клавиши исправления проглатываются без эффектов")
    func hotkeyRepeatAndRelease() {
        var core = makeCore()
        _ = trigger(&core)

        let autoRepeat = InputEvent.key(press(.f18, layout: abc, isAutoRepeat: true))
        let (repeatDisposition, repeatEffects) = send(&core, autoRepeat)
        #expect(repeatDisposition == .swallow)
        #expect(repeatEffects.isEmpty)

        let (upDisposition, upEffects) = send(&core, hotkeyUp)
        #expect(upDisposition == .swallow)
        #expect(upEffects.isEmpty)
    }

    @Test("П-1.3 busy: буква задерживается, клавиша исправления не запускает вторую операцию")
    func busyHoldsUserKey() {
        var core = makeCore()
        _ = trigger(&core)
        let before = core.buffer

        let (holdDisposition, holdEffects) = send(&core, key("a"), held: "a")
        #expect(holdDisposition == .hold)
        #expect(holdEffects.isEmpty)
        #expect(core.buffer == before)
        #expect(labels(core.held) == ["a"])

        let (hotkeyDisposition, hotkeyEffects) = trigger(&core)
        #expect(hotkeyDisposition == .swallow)
        #expect(hotkeyEffects.isEmpty)
    }

    @Test("П-1.4 отмена не теряет задержанные нажатия")
    func cancelKeepsHeld() throws {
        var core = makeCore()
        let (_, startEffects) = trigger(&core)
        let start = try #require(parse(startEffects).starts.first)
        _ = send(&core, key("a"), held: "a")
        _ = send(&core, key("b"), held: "b")

        let (disposition, effects) = send(&core, .mouseDown)
        #expect(disposition == .pass)
        #expect(effects.isEmpty)
        #expect(start.token.isCancelled)
        guard case .busy = core.phase else {
            Issue.record("После отмены фаза обязана остаться busy до прихода результата")
            return
        }
        #expect(labels(core.held) == ["a", "b"])

        let parsedFinish = parse(
            core.operationFinished(generation: start.generation, outcome: .wordAborted)
        )
        #expect(parsedFinish.releaseRequests == 1)
        #expect(parsedFinish.watchdogs.count == 1)
        #expect(parsedFinish.watchdogs.first?.phase == .drain)
        #expect(parsedFinish.watchdogs.first?.afterMs == 1000)

        guard case .draining(let drainingGeneration) = core.phase else {
            Issue.record("После результата отменённой операции ядро должно начать возврат")
            return
        }
        #expect(drainingGeneration == start.generation)

        let batch = core.takeHeldBatch()
        #expect(labels(batch.events) == ["a", "b"])
        #expect(core.pendingReleased == 2)

        let (firstDisposition, firstEffects) = send(
            &core, key("a"), origin: .released(generation: start.generation)
        )
        #expect(firstDisposition == .pass)
        #expect(firstEffects.isEmpty)
        let (secondDisposition, secondEffects) = send(
            &core, key("b"), origin: .released(generation: start.generation)
        )
        #expect(secondDisposition == .pass)
        #expect(secondEffects.isEmpty)
        #expect(core.isIdle)
        #expect(core.buffer.keys.map(\.text).joined() == "ab")
    }

    @Test("П-1.5 mouseDown, secureInputChanged и observationInterrupted не теряют нажатия")
    func contextLossKeepsHeld() throws {
        let events: [InputEvent] = [
            .mouseDown,
            .secureInputChanged(true),
            .observationInterrupted,
        ]
        for event in events {
            var core = makeCore()
            let (_, startEffects) = trigger(&core)
            let start = try #require(parse(startEffects).starts.first)
            _ = send(&core, key("a"), held: "a")

            let (disposition, effects) = send(&core, event)
            #expect(disposition == .pass)
            #expect(effects.isEmpty)
            #expect(start.token.isCancelled)
            #expect(labels(core.held) == ["a"])

            let parsedFinish = parse(
                core.operationFinished(generation: start.generation, outcome: .nothingSelected)
            )
            #expect(parsedFinish.releaseRequests == 1)
            #expect(labels(core.takeHeldBatch().events) == ["a"])

            _ = send(&core, key("a"), origin: .released(generation: start.generation))
            #expect(core.isIdle)
        }
    }

    @Test("П-1.6 сторож срабатывает без новых событий")
    func watchdogWithoutEvents() throws {
        var core = makeCore()
        let (_, startEffects) = trigger(&core)
        let start = try #require(parse(startEffects).starts.first)
        _ = send(&core, key("a"), held: "a")

        let parsed = parse(
            core.watchdogFired(generation: start.generation, phase: .operation)
        )
        #expect(start.token.isCancelled)
        #expect(parsed.logs == [.operationTimedOut])
        #expect(parsed.releaseRequests == 1)
        #expect(parsed.watchdogs.first?.phase == .drain)
        #expect(labels(core.takeHeldBatch().events) == ["a"])
    }

    @Test("П-1.7 поздний результат после сторожа ничего не меняет")
    func lateResultAfterWatchdog() throws {
        var core = makeCore()
        let (_, startEffects) = trigger(&core)
        let start = try #require(parse(startEffects).starts.first)
        _ = send(&core, key("a"), held: "a")
        _ = core.watchdogFired(generation: start.generation, phase: .operation)
        let bufferBefore = core.buffer

        let effects = core.operationFinished(
            generation: start.generation,
            outcome: .wordReplaced(makeReplacement(), isUndo: false)
        )
        #expect(effects.isEmpty)
        #expect(core.buffer == bufferBefore)
        guard case .draining = core.phase else {
            Issue.record("Поздний результат не должен менять фазу")
            return
        }
        #expect(labels(core.held) == ["a"])
    }

    @Test("П-1.8 устаревшее поколение не трогает новую операцию")
    func staleGeneration() throws {
        var core = makeCore()
        let (_, firstEffects) = trigger(&core)
        let operationA = try #require(parse(firstEffects).starts.first)
        _ = core.operationFinished(generation: operationA.generation, outcome: .nothingSelected)
        #expect(core.isIdle)

        type("ghbdtn", into: &core)
        let (_, secondEffects) = trigger(&core)
        let operationB = try #require(parse(secondEffects).starts.first)
        #expect(operationB.generation == operationA.generation + 1)
        _ = send(&core, key("x"), held: "x")
        let bufferBefore = core.buffer

        #expect(core.operationFinished(generation: operationA.generation, outcome: .wordAborted).isEmpty)
        #expect(core.watchdogFired(generation: operationA.generation, phase: .operation).isEmpty)
        #expect(core.watchdogFired(generation: operationA.generation, phase: .drain).isEmpty)

        guard case .busy(let operation) = core.phase else {
            Issue.record("Новая операция должна остаться в фазе busy")
            return
        }
        #expect(operation.generation == operationB.generation)
        #expect(!operation.token.isCancelled)
        #expect(core.buffer == bufferBefore)
        #expect(labels(core.held) == ["x"])
    }

    @Test("П-1.9 новое нажатие во время возврата не обгоняет задержанные")
    func keyDuringDrain() throws {
        var core = makeCore()
        let (_, startEffects) = trigger(&core)
        let start = try #require(parse(startEffects).starts.first)
        _ = send(&core, key("a"), held: "a")
        _ = send(&core, key("b"), held: "b")
        _ = core.operationFinished(generation: start.generation, outcome: .nothingSelected)
        #expect(labels(core.takeHeldBatch().events) == ["a", "b"])
        #expect(core.pendingReleased == 2)

        let (holdDisposition, holdEffects) = send(&core, key("c"), held: "c")
        #expect(holdDisposition == .hold)
        #expect(holdEffects.isEmpty)
        #expect(labels(core.held) == ["c"])

        _ = send(&core, key("a"), origin: .released(generation: start.generation))
        #expect(core.pendingReleased == 1)
        let (_, afterB) = send(&core, key("b"), origin: .released(generation: start.generation))
        #expect(parse(afterB).releaseRequests == 1)
        guard case .draining = core.phase else {
            Issue.record("Пока в очереди есть новое нажатие, фаза остаётся draining")
            return
        }
        #expect(labels(core.takeHeldBatch().events) == ["c"])
        #expect(core.pendingReleased == 1)

        let (_, afterC) = send(&core, key("c"), origin: .released(generation: start.generation))
        #expect(afterC.isEmpty)
        #expect(core.isIdle)
        #expect(core.buffer.keys.map(\.text).joined() == "abc")
    }

    @Test("П-1.10 сторож возврата при пустой очереди всё равно идёт через flushing")
    func drainTimeoutGoesThroughFlushing() throws {
        var core = makeCore()
        let (_, startEffects) = trigger(&core)
        let start = try #require(parse(startEffects).starts.first)
        _ = send(&core, key("a"), held: "a")
        _ = core.operationFinished(generation: start.generation, outcome: .nothingSelected)
        #expect(labels(core.takeHeldBatch().events) == ["a"])
        #expect(core.pendingReleased == 1)
        #expect(core.held.isEmpty)

        let parsed = parse(
            core.watchdogFired(generation: start.generation, phase: .drain)
        )
        #expect(parsed.logs == [.releaseTimedOut])
        #expect(parsed.releaseRequests == 1)
        #expect(parsed.watchdogs.first?.phase == .flush)
        guard case .flushing(let generation) = core.phase else {
            Issue.record("Пустая очередь не должна открывать клавиатуру раньше отправки")
            return
        }
        #expect(generation == start.generation)
        #expect(core.pendingReleased == 0)

        // Пустая порция подтверждает, что выданное отправлено целиком.
        #expect(core.takeHeldBatch().events.isEmpty)
        #expect(core.isIdle)

        let (disposition, _) = send(&core, key("x"))
        #expect(disposition == .pass)
        #expect(core.buffer.keys.map(\.text).joined() == "x")
    }

    @Test("П-1.11 операция без задержанных завершается сразу")
    func operationWithoutHeld() throws {
        var core = makeCore()
        type("a", into: &core)
        let (_, startEffects) = trigger(&core)
        let start = try #require(parse(startEffects).starts.first)

        let effects = core.operationFinished(generation: start.generation, outcome: .nothingSelected)
        #expect(parse(effects).sounds == [.nothing])
        #expect(core.isIdle)
    }

    @Test("П-1.12 takeHeldBatch в фазе busy ничего не отдаёт")
    func takeHeldDuringBusy() {
        var core = makeCore()
        _ = trigger(&core)
        _ = send(&core, key("a"), held: "a")

        #expect(core.takeHeldBatch().events.isEmpty)
        #expect(labels(core.held) == ["a"])
    }

    @Test("П-1.13 wordReplaced создаёт запись отмены с прежней раскладкой")
    func wordReplacedCreatesUndo() throws {
        let replacement = makeReplacement()
        var core = makeCore(currentLayout: russianWin.id)
        type("ghbdtn", into: &core)
        let (_, startEffects) = trigger(&core, in: russianWin)
        let start = try #require(parse(startEffects).starts.first)

        _ = core.operationFinished(
            generation: start.generation,
            outcome: .wordReplaced(replacement, isUndo: false)
        )
        #expect(
            core.buffer.keys.map(\.text).joined()
                == replacement.newKeys.map(\.text).joined()
        )
        #expect(core.undo != nil)

        let (_, nextEffects) = trigger(&core)
        let next = try #require(parse(nextEffects).starts.first)
        #expect(next.request.undo == replacement.undo(restoring: russianWin.id))
    }

    @Test("П-1.14 нажатие во время операции не создаёт запись отмены")
    func heldKeySuppressesUndo() throws {
        let replacement = makeReplacement()
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, startEffects) = trigger(&core)
        let start = try #require(parse(startEffects).starts.first)

        let (holdDisposition, _) = send(&core, functionKey, held: "f1")
        #expect(holdDisposition == .hold)

        _ = core.operationFinished(
            generation: start.generation,
            outcome: .wordReplaced(replacement, isUndo: false)
        )
        #expect(
            core.buffer.keys.map(\.text).joined()
                == replacement.newKeys.map(\.text).joined()
        )
        #expect(core.undo == nil)

        _ = core.takeHeldBatch()
        _ = send(&core, functionKey, origin: .released(generation: start.generation))
        #expect(core.isIdle)

        let (_, nextEffects) = trigger(&core)
        let next = try #require(parse(nextEffects).starts.first)
        #expect(next.request.undo == nil)
    }

    @Test("П-1.15 F1 в idle стирает запись отмены")
    func idleFunctionKeyClearsUndo() throws {
        let replacement = makeReplacement()
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, startEffects) = trigger(&core)
        let start = try #require(parse(startEffects).starts.first)
        _ = core.operationFinished(
            generation: start.generation,
            outcome: .wordReplaced(replacement, isUndo: false)
        )
        #expect(core.undo != nil)

        let (disposition, _) = send(&core, functionKey)
        #expect(disposition == .pass)
        #expect(core.undo == nil)
        #expect(
            core.buffer.keys.map(\.text).joined()
                == replacement.newKeys.map(\.text).joined()
        )

        let (_, nextEffects) = trigger(&core)
        let next = try #require(parse(nextEffects).starts.first)
        #expect(next.request.undo == nil)
    }

    @Test("П-1.16 исход отмены возвращает исходные ключи")
    func undoOutcomeRestoresKeys() throws {
        let replacement = makeReplacement()
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, firstEffects) = trigger(&core)
        let first = try #require(parse(firstEffects).starts.first)
        _ = core.operationFinished(
            generation: first.generation,
            outcome: .wordReplaced(replacement, isUndo: false)
        )

        let (_, secondEffects) = trigger(&core)
        let second = try #require(parse(secondEffects).starts.first)
        #expect(second.request.undo == replacement.undo(restoring: abc.id))

        _ = core.operationFinished(
            generation: second.generation,
            outcome: .wordReplaced(replacement.undo(restoring: abc.id), isUndo: true)
        )
        #expect(core.buffer.keys.map(\.text).joined() == "ghbdtn")
        #expect(core.undo == nil)

        let (_, thirdEffects) = trigger(&core)
        let third = try #require(parse(thirdEffects).starts.first)
        #expect(third.request.undo == nil)
    }

    @Test("П-1.17 ненадёжные исходы сбрасывают буфер, безобидные — нет")
    func outcomesResetOrKeepBuffer() throws {
        let resetting: [HotkeyOutcome] = [
            .wordAborted,
            .wordPartial,
            .selectionConverted(to: abc.id),
            .selectionPartial,
            .selectionRefused(.notEditable),
            .selectionUnchanged,
            .skipped(.secureInput),
        ]
        for outcome in resetting {
            var core = makeCore()
            type("ghbdtn", into: &core)
            let (_, startEffects) = trigger(&core)
            let start = try #require(parse(startEffects).starts.first)
            _ = core.operationFinished(generation: start.generation, outcome: outcome)
            #expect(core.buffer.isEmpty, "Исход \(outcome) обязан сбросить буфер")
        }

        let keeping: [HotkeyOutcome] = [
            .skipped(.cancelled),
            .nothingSelected,
            .layoutSwitched,
        ]
        for outcome in keeping {
            var core = makeCore()
            type("ghbdtn", into: &core)
            let (_, startEffects) = trigger(&core)
            let start = try #require(parse(startEffects).starts.first)
            _ = core.operationFinished(generation: start.generation, outcome: outcome)
            #expect(
                core.buffer.keys.map(\.text).joined() == "ghbdtn",
                "Исход \(outcome) не должен трогать буфер"
            )
        }
    }

    @Test("П-1.18 отменённый токен: замена не применяется")
    func cancelledTokenOutcome() throws {
        let replacement = makeReplacement()
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, startEffects) = trigger(&core)
        let start = try #require(parse(startEffects).starts.first)
        start.token.cancel()

        let parsed = parse(
            core.operationFinished(
                generation: start.generation,
                outcome: .wordReplaced(replacement, isUndo: false)
            )
        )
        #expect(core.buffer.isEmpty)
        #expect(core.undo == nil)
        #expect(parsed.releaseRequests == 0)
    }

    @Test("П-1.19 защищённый ввод — состояние, а не свойство одного события")
    func secureInputIsState() {
        var core = makeCore()
        let (contextDisposition, contextEffects) = send(&core, .secureInputChanged(true))
        #expect(contextDisposition == .pass)
        #expect(contextEffects.isEmpty)
        #expect(core.secureInputActive)

        let (userDisposition, _) = send(&core, key("a"))
        #expect(userDisposition == .pass)
        #expect(core.buffer.isEmpty)

        let (releasedDisposition, _) = send(&core, key("b"), origin: .released(generation: 0))
        #expect(releasedDisposition == .pass)
        #expect(core.buffer.isEmpty)

        let (hotkeyDisposition, hotkeyEffects) = trigger(&core)
        #expect(hotkeyDisposition == .pass)
        #expect(hotkeyEffects.isEmpty)
        #expect(parse(hotkeyEffects).starts.isEmpty)

        _ = send(&core, .secureInputChanged(false))
        #expect(!core.secureInputActive)
        type("ab", into: &core)
        #expect(core.buffer.keys.map(\.text).joined() == "ab")
    }

    @Test("П-1.20 исключения: программа в списке и неизвестная программа")
    func exclusions() {
        var settings = Settings()
        settings.excludedBundleIDs = ["com.example.blocked"]

        let excludedPrograms: [String?] = ["com.example.blocked", nil]
        for frontmost in excludedPrograms {
            var core = makeCore(settings: settings, frontmost: frontmost)

            let (letterDisposition, _) = send(&core, key("a"))
            #expect(letterDisposition == .pass)
            #expect(core.buffer.isEmpty)

            let (hotkeyDisposition, hotkeyEffects) = trigger(&core)
            #expect(hotkeyDisposition == .pass)
            #expect(parse(hotkeyEffects).starts.isEmpty)

            let (upDisposition, _) = send(&core, hotkeyUp)
            #expect(upDisposition == .pass)
        }

        var core = makeCore()
        type("ab", into: &core)
        #expect(core.buffer.keys.map(\.text).joined() == "ab")
        let (disposition, effects) = trigger(&core)
        #expect(disposition == .swallow)
        #expect(parse(effects).starts.count == 1)
    }

    @Test("П-1.21 обновления в busy: изменение отменяет, повтор — нет")
    func updatesWhileBusy() throws {
        let replacement = makeReplacement()
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, firstEffects) = trigger(&core)
        let first = try #require(parse(firstEffects).starts.first)
        _ = core.operationFinished(
            generation: first.generation,
            outcome: .wordReplaced(replacement, isUndo: false)
        )
        #expect(core.undo != nil)

        let (_, secondEffects) = trigger(&core)
        let second = try #require(parse(secondEffects).starts.first)

        // Повтор тех же значений ничего не делает.
        core.update(settings: Settings())
        core.update(layouts: Fixture.layouts, pair: Fixture.abcWin)
        #expect(!second.token.isCancelled)
        #expect(core.undo != nil)

        // Безобидный исход не стирает запись для отмены.
        _ = core.operationFinished(generation: second.generation, outcome: .skipped(.cancelled))
        let (_, thirdEffects) = trigger(&core)
        let third = try #require(parse(thirdEffects).starts.first)
        #expect(third.request.undo != nil)

        // Другая пара отменяет операцию.
        var pairCore = makeCore()
        let (_, pairEffects) = trigger(&pairCore)
        let pairOperation = try #require(parse(pairEffects).starts.first)
        pairCore.update(layouts: Fixture.layouts, pair: Fixture.abcRu)
        #expect(pairOperation.token.isCancelled)

        // Выключение службы тоже отменяет операцию.
        var settingsCore = makeCore()
        let (_, settingsEffects) = trigger(&settingsCore)
        let settingsOperation = try #require(parse(settingsEffects).starts.first)
        var disabled = Settings()
        disabled.enabled = false
        settingsCore.update(settings: disabled)
        #expect(settingsOperation.token.isCancelled)
    }

    @Test("П-1.22 третья раскладка вне пары переводится на раскладку пары")
    func thirdLayoutOutsidePair() throws {
        let layouts = [abc, russianWin, russian]
        var core = makeCore(layouts: layouts, pair: Fixture.abcWin, currentLayout: russian.id)
        type("привет", into: &core, in: russian)

        #expect(core.buffer.keys.map(\.text).joined() == "привет")
        #expect(core.buffer.keys.allSatisfy { $0.origin == .verified && $0.layout == russian.id })

        let (_, effects) = trigger(&core)
        let start = try #require(parse(effects).starts.first)
        let word = try #require(start.request.buffer.lastWord())
        let replacement = try #require(
            TypedWordConversion().replacement(for: word, pair: Fixture.abcWin)
        )
        #expect(replacement.targetLayout == abc.id)
        #expect(replacement.insertText == "ghbdtn")
    }

    @Test("П-1.23 stop() в busy возвращает всё задержанное")
    func stopWhileBusy() throws {
        var core = makeCore()
        let (_, startEffects) = trigger(&core)
        let start = try #require(parse(startEffects).starts.first)
        _ = send(&core, key("a"), held: "a")
        _ = send(&core, key("b"), held: "b")

        let batch = core.stop()
        #expect(labels(batch) == ["a", "b"])
        #expect(start.token.isCancelled)
        #expect(core.isStopped)
        #expect(!core.isIdle)
        #expect(core.held.isEmpty)
        #expect(core.pendingReleased == 0)
    }

    @Test("П-1.24 повтор идентификатора раскладки не роняет ядро")
    func duplicateLayoutIdentifier() {
        #expect(LayoutPair(first: abc, second: abc) == nil)

        var core = makeCore()
        core.update(layouts: [abc, abc, russianWin], pair: Fixture.abcWin)
        #expect(core.knownLayouts.count == 2)
    }

    @Test("П-1.25 недопустимая клавиша исправления заменяется умолчанием")
    func invalidHotkeyFallsBack() {
        var bad = Settings()
        bad.hotkey = Hotkey(keyCode: KeyCode(rawValue: 0))

        var core = makeCore()
        core.update(settings: bad)
        #expect(core.settings.hotkey == .f18)

        let (disposition, _) = send(&core, key("a"))
        #expect(disposition == .pass)
        #expect(core.buffer.keys.map(\.text).joined() == "a")
    }

    @Test("П-1.26 запоздавшее возвращённое событие чужого поколения не завершает возврат")
    func staleReleasedDoesNotFinishDrain() throws {
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, aEffects) = trigger(&core)
        let operationA = try #require(parse(aEffects).starts.first)

        _ = send(&core, key("a"), held: "a")
        _ = core.operationFinished(generation: operationA.generation, outcome: .nothingSelected)
        #expect(labels(core.takeHeldBatch().events) == ["a"])
        #expect(core.pendingReleased == 1)
        _ = core.watchdogFired(generation: operationA.generation, phase: .drain)
        // Пустая очередь подтверждается через flushing, после чего фаза idle.
        #expect(core.takeHeldBatch().events.isEmpty)
        #expect(core.isIdle)

        type("ghbdtn", into: &core)
        let (_, bEffects) = trigger(&core)
        let operationB = try #require(parse(bEffects).starts.first)
        #expect(operationB.generation != operationA.generation)

        _ = send(&core, key("b"), held: "b")
        _ = core.operationFinished(generation: operationB.generation, outcome: .nothingSelected)
        #expect(labels(core.takeHeldBatch().events) == ["b"])
        #expect(core.pendingReleased == 1)

        // Возврат поколения A приходит во время возврата B.
        let (staleDisposition, staleEffects) = send(
            &core,
            key("a"),
            origin: .released(generation: operationA.generation)
        )
        #expect(staleDisposition == .pass)
        #expect(staleEffects.isEmpty)
        #expect(core.pendingReleased == 1)
        guard case .draining(let drainingGeneration) = core.phase else {
            Issue.record("Фаза обязана остаться draining(B)")
            return
        }
        #expect(drainingGeneration == operationB.generation)

        let (cDisposition, _) = send(&core, key("c"), held: "c")
        #expect(cDisposition == .hold)
        #expect(labels(core.held) == ["c"])

        let (_, releaseEffects) = send(
            &core,
            key("b"),
            origin: .released(generation: operationB.generation)
        )
        #expect(parse(releaseEffects).releaseRequests == 1)
        #expect(labels(core.takeHeldBatch().events) == ["c"])
        _ = send(&core, key("c"), origin: .released(generation: operationB.generation))
        #expect(core.isIdle)
    }

    @Test("П-1.27 чужое возвращённое событие в busy отменяет операцию и буфер")
    func foreignReleasedDuringBusyCancels() throws {
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, aEffects) = trigger(&core)
        let operationA = try #require(parse(aEffects).starts.first)
        _ = core.operationFinished(generation: operationA.generation, outcome: .nothingSelected)

        type("ghbdtn", into: &core)
        let (_, bEffects) = trigger(&core)
        let operationB = try #require(parse(bEffects).starts.first)
        _ = send(&core, key("x"), held: "x")
        #expect(!core.buffer.isEmpty)

        let (disposition, _) = send(
            &core,
            key("a"),
            origin: .released(generation: operationA.generation)
        )
        #expect(disposition == .pass)
        #expect(operationB.token.isCancelled)
        #expect(core.buffer.isEmpty)
        guard case .busy = core.phase else {
            Issue.record("Фаза должна остаться busy до результата отменённой операции")
            return
        }
    }

    @Test("П-1.28 сторож возврата при непустой очереди переводит в flushing")
    func drainWatchdogWithHeldSwitchesToFlushing() throws {
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, aEffects) = trigger(&core)
        let operation = try #require(parse(aEffects).starts.first)
        _ = send(&core, key("a"), held: "a")
        _ = core.operationFinished(generation: operation.generation, outcome: .nothingSelected)
        #expect(labels(core.takeHeldBatch().events) == ["a"])
        _ = send(&core, key("b"), held: "b")

        let effects = parse(core.watchdogFired(generation: operation.generation, phase: .drain))
        #expect(effects.logs == [.releaseTimedOut])
        #expect(effects.releaseRequests == 1)
        #expect(effects.watchdogs.first?.phase == .flush)
        guard case .flushing(let drainingGeneration) = core.phase else {
            Issue.record("Непустая очередь обязана перейти в flushing, а не в idle")
            return
        }
        #expect(drainingGeneration == operation.generation)
        #expect(core.buffer.isEmpty)
        #expect(core.pendingReleased == 0)

        let (cDisposition, _) = send(&core, key("c"), held: "c")
        #expect(cDisposition == .hold)

        let batch = core.takeHeldBatch()
        #expect(batch.generation == operation.generation)
        #expect(labels(batch.events) == ["b", "c"])
        #expect(core.pendingReleased == 0)
        #expect(core.takeHeldBatch().events.isEmpty)
        #expect(core.isIdle)
    }

    @Test("П-1.29 клавиша исправления в flushing проглатывается, сторож flush даёт stalled")
    func flushingHotkeyAndStall() throws {
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, aEffects) = trigger(&core)
        let operation = try #require(parse(aEffects).starts.first)
        _ = send(&core, key("a"), held: "a")
        _ = core.operationFinished(generation: operation.generation, outcome: .nothingSelected)
        _ = core.takeHeldBatch()
        _ = send(&core, key("b"), held: "b")
        _ = core.watchdogFired(generation: operation.generation, phase: .drain)

        let (disposition, effects) = trigger(&core)
        #expect(disposition == .swallow)
        #expect(parse(effects).starts.isEmpty)

        let stall = parse(core.watchdogFired(generation: operation.generation, phase: .flush))
        #expect(stall.stalls == 1)
        guard case .flushing = core.phase else {
            Issue.record("Сторож flush не должен менять фазу")
            return
        }
    }

    @Test("П-1.30 начальная фаза stopped: операции не запускаются, resume возвращает в idle")
    func stoppedPhaseIgnoresEvents() {
        var core = makeCore(resume: false)
        #expect(core.isStopped)

        let (letter, letterEffects) = send(&core, key("a"))
        #expect(letter == .pass)
        #expect(letterEffects.isEmpty)
        #expect(core.buffer.isEmpty)

        let (hotkey, hotkeyEffects) = trigger(&core)
        #expect(hotkey == .pass)
        #expect(parse(hotkeyEffects).starts.isEmpty)

        core.resume()
        #expect(core.isIdle)
        type("ab", into: &core)
        #expect(core.buffer.keys.map(\.text).joined() == "ab")
    }

    @Test("П-1.31 stop в busy: задержанные по порядку, затем только pass")
    func stopInBusyThenPass() throws {
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, effects) = trigger(&core)
        let operation = try #require(parse(effects).starts.first)
        _ = send(&core, key("a"), held: "a")
        _ = send(&core, key("b"), held: "b")

        let batch = core.stop()
        #expect(labels(batch) == ["a", "b"])
        #expect(core.isStopped)
        #expect(operation.token.isCancelled)
        #expect(core.operationFinished(generation: operation.generation, outcome: .wordAborted).isEmpty)

        let (hotkey, hotkeyEffects) = trigger(&core)
        #expect(hotkey == .pass)
        #expect(hotkeyEffects.isEmpty)
        #expect(core.takeHeldBatch().events.isEmpty)
        #expect(core.watchdogFired(generation: operation.generation, phase: .drain).isEmpty)
    }

    @Test("П-1.32 contextChanged выбрасывает задержанные, mouseDown сохраняет")
    func contextChangedDiscardsHeld() throws {
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, effects) = trigger(&core)
        let operation = try #require(parse(effects).starts.first)
        _ = send(&core, key("a"), held: "a")
        _ = send(&core, key("b"), held: "b")

        let log = parse(core.contextChanged(frontmostBundleID: "com.example.other"))
        #expect(log.logs == [.heldInputDiscarded(count: 2)])
        #expect(core.held.isEmpty)
        #expect(operation.token.isCancelled)
        #expect(core.frontmostBundleID == "com.example.other")

        var second = makeCore()
        type("ghbdtn", into: &second)
        let (_, secondEffects) = trigger(&second)
        let secondOperation = try #require(parse(secondEffects).starts.first)
        _ = send(&second, key("a"), held: "a")
        _ = send(&second, .mouseDown)
        #expect(labels(second.held) == ["a"])
        #expect(secondOperation.token.isCancelled)
    }

    @Test("П-1.33 защищённый ввод в busy: буквы и клавиша исправления проходят")
    func secureInputDuringBusyDoesNotHold() {
        var core = makeCore()
        type("ghbdtn", into: &core)
        _ = trigger(&core)

        _ = send(&core, .secureInputChanged(true))
        let (letter, letterEffects) = send(&core, key("a"))
        #expect(letter == .pass)
        #expect(letterEffects.isEmpty)
        #expect(core.held.isEmpty)

        let (hotkey, hotkeyEffects) = trigger(&core)
        #expect(hotkey == .pass)
        #expect(hotkeyEffects.isEmpty)
    }

    @Test("П-1.34 исключённая программа: клавиша исправления, автоповтор и отпускание — pass")
    func excludedHotkeySequencePasses() {
        var settings = Settings()
        settings.excludedBundleIDs = ["com.example.blocked"]
        var core = makeCore(settings: settings, frontmost: "com.example.blocked")

        let (down, _) = trigger(&core)
        let repeatEvent = InputEvent.key(press(.f18, layout: abc, isAutoRepeat: true))
        let (repeatDisposition, _) = send(&core, repeatEvent)
        let (up, _) = send(&core, hotkeyUp)
        #expect(down == .pass)
        #expect(repeatDisposition == .pass)
        #expect(up == .pass)
    }

    @Test("П-1.35 исход skipped(secureInput) включает состояние защиты")
    func skippedSecureInputSetsState() throws {
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, effects) = trigger(&core)
        let operation = try #require(parse(effects).starts.first)

        _ = core.operationFinished(generation: operation.generation, outcome: .skipped(.secureInput))
        #expect(core.secureInputActive)
        #expect(core.buffer.isEmpty)

        let (letter, _) = send(&core, key("a"))
        #expect(letter == .pass)
        #expect(core.buffer.isEmpty)
    }

    @Test("П-1.36 повтор update(secureInput:false) не сбрасывает буфер и запись отмены")
    func repeatedSecureInputUpdateKeepsState() throws {
        let replacement = makeReplacement()
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, effects) = trigger(&core)
        let operation = try #require(parse(effects).starts.first)
        _ = core.operationFinished(
            generation: operation.generation,
            outcome: .wordReplaced(replacement, isUndo: false)
        )
        let buffer = core.buffer
        #expect(core.undo != nil)

        core.update(secureInput: false)
        core.update(currentLayout: core.currentLayout)
        #expect(core.buffer == buffer)
        #expect(core.undo != nil)
    }

    @Test("П-1.37 запоздавшее возвращённое F1 стирает запись отмены")
    func staleReleasedClearsUndo() throws {
        let replacement = makeReplacement()
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, effects) = trigger(&core)
        let operation = try #require(parse(effects).starts.first)
        _ = core.operationFinished(
            generation: operation.generation,
            outcome: .wordReplaced(replacement, isUndo: false)
        )
        #expect(core.undo != nil)

        let (disposition, _) = send(
            &core,
            functionKey,
            origin: .released(generation: operation.generation)
        )
        #expect(disposition == .pass)
        #expect(core.undo == nil)

        let (_, nextEffects) = trigger(&core)
        let next = try #require(parse(nextEffects).starts.first)
        #expect(next.request.undo == nil)
    }

    @Test("П-1.38 stop при draining возвращает остаток и обнуляет счётчик")
    func stopDuringDrainReturnsRemainder() throws {
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, effects) = trigger(&core)
        let operation = try #require(parse(effects).starts.first)
        _ = send(&core, key("a"), held: "a")
        _ = core.operationFinished(generation: operation.generation, outcome: .nothingSelected)
        #expect(labels(core.takeHeldBatch().events) == ["a"])
        #expect(core.pendingReleased == 1)
        _ = send(&core, key("b"), held: "b")

        let batch = core.stop()
        #expect(labels(batch) == ["b"])
        #expect(core.pendingReleased == 0)
        #expect(core.isStopped)
    }

    @Test("П-1.39 смена программы обезвреживает уже выданную порцию")
    func contextChangedDiscardsReleasedGeneration() throws {
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, startEffects) = trigger(&core)
        let operation = try #require(parse(startEffects).starts.first)
        let enter = InputEvent.key(press(.returnKey, text: "\r", layout: abc))
        _ = send(&core, key("a"), held: "a")
        _ = send(&core, enter, held: "enter")
        _ = core.operationFinished(generation: operation.generation, outcome: .nothingSelected)
        #expect(labels(core.takeHeldBatch().events) == ["a", "enter"])
        #expect(core.pendingReleased == 2)

        let discarded = parse(core.contextChanged(frontmostBundleID: "com.example.other"))
        #expect(discarded.logs == [.heldInputDiscarded(count: 2)])
        #expect(core.isIdle)
        #expect(core.held.isEmpty)
        #expect(core.pendingReleased == 0)
        #expect(core.isDiscarded(generation: operation.generation))

        // Возврат обезвреженной порции поглощается и до новой программы не идёт.
        let (aDisposition, aEffects) = send(
            &core,
            key("a"),
            origin: .released(generation: operation.generation)
        )
        #expect(aDisposition == .swallow)
        #expect(aEffects.isEmpty)
        #expect(core.buffer.isEmpty)

        let (enterDisposition, enterEffects) = send(
            &core,
            enter,
            origin: .released(generation: operation.generation)
        )
        #expect(enterDisposition == .swallow)
        #expect(enterEffects.isEmpty)
        #expect(core.buffer.isEmpty)
    }

    @Test("П-1.40 событие focusChanged тоже обезвреживает выданную порцию")
    func focusChangedDiscardsReleasedGeneration() throws {
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, startEffects) = trigger(&core)
        let operation = try #require(parse(startEffects).starts.first)
        _ = send(&core, key("a"), held: "a")
        _ = core.operationFinished(generation: operation.generation, outcome: .nothingSelected)
        #expect(labels(core.takeHeldBatch().events) == ["a"])
        #expect(core.pendingReleased == 1)

        let (disposition, effects) = send(&core, .focusChanged)
        #expect(disposition == .pass)
        #expect(parse(effects).logs == [.heldInputDiscarded(count: 1)])
        #expect(core.isIdle)
        #expect(core.isDiscarded(generation: operation.generation))

        let (returned, _) = send(
            &core,
            key("a"),
            origin: .released(generation: operation.generation)
        )
        #expect(returned == .swallow)
        #expect(core.buffer.isEmpty)
    }

    @Test("П-1.41 возврат невыброшенного поколения по-прежнему отменяет операцию")
    func foreignReleasedOfOtherGenerationStillPasses() throws {
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, startEffects) = trigger(&core)
        let operation = try #require(parse(startEffects).starts.first)
        #expect(!core.isDiscarded(generation: operation.generation))
        #expect(!core.isDiscarded(generation: 0))

        let (disposition, effects) = send(
            &core,
            key("a"),
            origin: .released(generation: 0)
        )
        #expect(disposition == .pass)
        #expect(effects.isEmpty)
        #expect(operation.token.isCancelled)
        #expect(core.buffer.isEmpty)
    }

    @Test("П-1.42 сторож drain с пустым held: клавиатура закрыта до подтверждения")
    func drainWatchdogWithEmptyHeldHoldsKeyboard() throws {
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, startEffects) = trigger(&core)
        let operation = try #require(parse(startEffects).starts.first)
        _ = send(&core, key("a"), held: "a")
        _ = send(&core, key("b"), held: "b")
        _ = core.operationFinished(generation: operation.generation, outcome: .nothingSelected)
        #expect(labels(core.takeHeldBatch().events) == ["a", "b"])
        #expect(core.pendingReleased == 2)
        #expect(core.held.isEmpty)

        let effects = parse(core.watchdogFired(generation: operation.generation, phase: .drain))
        #expect(effects.logs == [.releaseTimedOut])
        #expect(effects.releaseRequests == 1)
        #expect(effects.watchdogs.first?.phase == .flush)
        guard case .flushing(let generation) = core.phase else {
            Issue.record("Пустая очередь обязана перейти в flushing, а не в idle")
            return
        }
        #expect(generation == operation.generation)
        #expect(core.pendingReleased == 0)

        let (cDisposition, _) = send(&core, key("c"), held: "c")
        #expect(cDisposition == .hold)
        #expect(labels(core.held) == ["c"])

        #expect(labels(core.takeHeldBatch().events) == ["c"])
        #expect(core.takeHeldBatch().events.isEmpty)
        #expect(core.isIdle)
    }

    @Test("П-1.44 перевод выделения во вторую раскладку пары звучит по-своему")
    func soundCueForSelectionConvertedToSecond() throws {
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, startEffects) = trigger(&core)
        let operation = try #require(parse(startEffects).starts.first)

        let effects = core.operationFinished(
            generation: operation.generation,
            outcome: .selectionConverted(to: Fixture.abcWin.second.id)
        )
        #expect(parse(effects).sounds == [.convertedToSecond])
        guard case .playSound(.convertedToSecond) = effects.last else {
            Issue.record("Звук перевода во вторую раскладку должен быть последним эффектом")
            return
        }
    }

    @Test("П-1.44 звук отказа — последним эффектом завершения операции")
    func soundCueForRefusedOutcome() throws {
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, startEffects) = trigger(&core)
        let operation = try #require(parse(startEffects).starts.first)
        _ = send(&core, key("a"), held: "a")

        let effects = core.operationFinished(
            generation: operation.generation,
            outcome: .selectionRefused(.unverifiedField)
        )
        let parsed = parse(effects)
        #expect(parsed.sounds == [.refused])
        #expect(parsed.releaseRequests == 1)
        guard case .playSound(.refused) = effects.last else {
            Issue.record("Звук должен быть последним эффектом")
            return
        }
    }

    @Test("П-1.44 звук молчит при выключенных настройках и устаревшем поколении; пустое нажатие — отдельный звук")
    func soundCueSilentCases() throws {
        var disabled = Settings()
        disabled.soundsEnabled = false
        var core = makeCore(settings: disabled)
        type("ghbdtn", into: &core)
        let (_, startEffects) = trigger(&core)
        let operation = try #require(parse(startEffects).starts.first)
        let refusedEffects = core.operationFinished(
            generation: operation.generation,
            outcome: .selectionRefused(.unverifiedField)
        )
        #expect(parse(refusedEffects).sounds.isEmpty)

        var enabledCore = makeCore()
        type("ghbdtn", into: &enabledCore)
        let (_, firstEffects) = trigger(&enabledCore)
        let first = try #require(parse(firstEffects).starts.first)
        _ = enabledCore.operationFinished(generation: first.generation, outcome: .nothingSelected)

        type("ghbdtn", into: &enabledCore)
        let (_, secondEffects) = trigger(&enabledCore)
        let second = try #require(parse(secondEffects).starts.first)
        #expect(second.generation == first.generation + 1)
        #expect(
            enabledCore.operationFinished(
                generation: first.generation,
                outcome: .selectionRefused(.unverifiedField)
            ).isEmpty
        )

        let nothingEffects = enabledCore.operationFinished(
            generation: second.generation,
            outcome: .nothingSelected
        )
        #expect(parse(nothingEffects).sounds == [.nothing])
    }

    @Test("П-1.43 реальный опрос защищённого ввода снимает блокировку после skipped")
    func secureInputPollClearsSelfSetState() throws {
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, effects) = trigger(&core)
        let operation = try #require(parse(effects).starts.first)
        _ = core.operationFinished(generation: operation.generation, outcome: .skipped(.secureInput))
        #expect(core.secureInputActive)

        core.update(secureInput: false)
        #expect(!core.secureInputActive)

        type("ab", into: &core)
        let buffer = core.buffer
        // Повтор того же значения ничего не сбрасывает.
        core.update(secureInput: false)
        #expect(core.buffer == buffer)

        let (disposition, nextEffects) = trigger(&core)
        #expect(disposition == .swallow)
        #expect(parse(nextEffects).starts.count == 1)
    }

    private func spaceEvent(in layout: KeyboardLayout = abc) -> InputEvent {
        .key(press(.space, text: " ", layout: layout))
    }

    @Test("П-1.45 оценка запускается только пробелом, а не буквой с Backspace")
    func autoEvaluationOnlyOnSpace() {
        var settings = Settings()
        settings.autoYo = true
        var core = makeCore(settings: settings, frontmost: "com.example.app")

        type("еще", into: &core, in: russianWin)
        let (_, spaceEffects) = send(&core, spaceEvent(in: russianWin))
        #expect(parse(spaceEffects).autoQueries.count == 1)

        let (letterDisposition, letterEffects) = send(&core, key("а", in: russianWin))
        #expect(letterDisposition == .pass)
        #expect(parse(letterEffects).autoQueries.isEmpty)

        let backspace = InputEvent.key(press(.delete, layout: russianWin))
        let (backspaceDisposition, backspaceEffects) = send(&core, backspace)
        #expect(backspaceDisposition == .pass)
        #expect(parse(backspaceEffects).autoQueries.isEmpty)
        #expect(core.buffer.lastWord()?.text == "еще ")
    }

    @Test("П-1.46 функциональная клавиша после пробела не повторяет оценку")
    func autoEvaluationNotRepeatedByFunctionKey() {
        var settings = Settings()
        settings.autoYo = true
        var core = makeCore(settings: settings, frontmost: "com.example.app")

        type("еще", into: &core, in: russianWin)
        _ = send(&core, spaceEvent(in: russianWin))
        let (disposition, effects) = send(&core, functionKey)
        #expect(disposition == .pass)
        #expect(parse(effects).autoQueries.isEmpty)
    }

    @Test("П-1.47 оценка после пробела осталась")
    func autoEvaluationStillOnSpace() {
        var settings = Settings()
        settings.autoYo = true
        var core = makeCore(settings: settings, frontmost: "com.example.app")

        type("еще", into: &core, in: russianWin)
        let (_, effects) = send(&core, spaceEvent(in: russianWin))
        #expect(parse(effects).autoQueries.count == 1)
    }

    @Test("П-1.48 autoSkipped(secureInput) включает защиту и очищает буфер")
    func autoSkippedSecureInputSetsState() throws {
        var settings = Settings()
        settings.autoYo = true
        var core = makeCore(settings: settings, frontmost: "com.example.app")
        type("еще", into: &core, in: russianWin)
        let (_, spaceEffects) = send(&core, spaceEvent(in: russianWin))
        let query = try #require(parse(spaceEffects).autoQueries.first)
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
        let start = try #require(
            parse(
                core.autoEvaluated(
                    query: query,
                    decision: decision,
                    makeToken: { OperationToken() }
                )
            ).autos.first
        )
        _ = core.operationFinished(
            generation: start.generation,
            outcome: .autoSkipped(.secureInput)
        )

        #expect(core.secureInputActive)
        #expect(core.buffer.isEmpty)
        #expect(core.undo == nil)

        let (letter, letterEffects) = send(&core, key("a"))
        #expect(letter == .pass)
        #expect(core.buffer.isEmpty)
        #expect(parse(letterEffects).autoQueries.isEmpty)
    }

    @Test("П-1.49 отмена текста гаснет при смене раскладки")
    func textUndoDiesWithEpoch() throws {
        var settings = Settings()
        settings.autoYo = true
        var core = makeCore(settings: settings, frontmost: "com.example.app")
        type("еще", into: &core, in: russianWin)
        let (_, spaceEffects) = send(&core, spaceEvent(in: russianWin))
        let query = try #require(parse(spaceEffects).autoQueries.first)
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
        let start = try #require(
            parse(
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

        core.update(currentLayout: abc.id)
        let (disposition, effects) = trigger(&core)
        let parsed = parse(effects)
        #expect(disposition == .swallow)
        #expect(parsed.autos.isEmpty)
        #expect(parsed.starts.count == 1)
        #expect(parsed.starts.first?.request.undo == nil)
    }

    @Test("П-1.50 запись отмены слова не зависит от эпохи")
    func wordUndoIgnoresEpoch() throws {
        let replacement = makeReplacement()
        var core = makeCore()
        type("ghbdtn", into: &core)
        let (_, startEffects) = trigger(&core)
        let start = try #require(parse(startEffects).starts.first)
        _ = core.operationFinished(
            generation: start.generation,
            outcome: .wordReplaced(replacement, isUndo: false)
        )
        core.update(currentLayout: russianWin.id)

        let (_, nextEffects) = trigger(&core)
        let next = try #require(parse(nextEffects).starts.first)
        #expect(next.request.undo == replacement.undo(restoring: abc.id))
    }

    @Test("П-1.51 запись отмены после autoSwitched работает и после смены раскладки")
    func autoSwitchedWordUndoIgnoresEpoch() throws {
        let replacement = makeReplacement()
        var core = makeCore(currentLayout: russianWin.id)
        type("ghbdtn", into: &core)
        let (_, startEffects) = trigger(&core)
        let start = try #require(parse(startEffects).starts.first)
        _ = core.operationFinished(
            generation: start.generation,
            outcome: .autoSwitched(replacement, originalCore: "ghbdtn")
        )
        #expect(core.undo != nil)
        core.update(currentLayout: abc.id)

        let (_, nextEffects) = trigger(&core)
        let next = try #require(parse(nextEffects).starts.first)
        #expect(next.request.undo == replacement.undo(restoring: abc.id))
    }

    @Test("П-1.52 символ отстал: «tot» с символами «еще» пишется по памяти ABC после ответа системы")
    func bufferLossOtherLayoutScenario() throws {
        var core = makeCore(currentLayout: abc.id)
        var doubts: [(stored: LayoutID, symbol: LayoutID, system: LayoutID?)] = []
        for character in "еще" {
            let stroke = try #require(russianWin.stroke(for: character))
            let shift = stroke.level == .shift || stroke.level == .shiftCaps
            let event = InputEvent.key(
                press(stroke.keyCode, text: String(character), layout: abc, shift: shift)
            )
            let arbitration1 = core.beginLayoutArbitration(for: event, origin: .user)
            #expect(arbitration1)
            let (_, effects) = send(&core, event, systemLayout: abc.id)
            doubts.append(contentsOf: parse(effects).doubts)
        }
        #expect(doubts.count == 1)
        #expect(doubts.first?.stored == abc.id)
        #expect(doubts.first?.symbol == russianWin.id)
        #expect(doubts.first?.system == abc.id)
        #expect(
            String(
                describing: PipelineEffect.layoutCorrected(
                    from: abc.id,
                    to: russianWin.id
                )
            ) == "layoutCorrected"
        )
        #expect(core.buffer.keys.map(\.text).joined() == "tot")
        #expect(core.buffer.keys.allSatisfy { $0.layout == abc.id && $0.origin == .verified })
        #expect(core.currentLayout == abc.id)

        let (_, effects) = trigger(&core, in: abc)
        let start = try #require(parse(effects).starts.first)
        #expect(start.request.bufferLoss == nil)
        #expect(start.request.currentLayout == abc.id)
        let word = try #require(start.request.buffer.lastWord())
        #expect(word.text == "tot")
    }

    @Test("П-1.59 уведомления о раскладке не приходят: отмена второго слова возвращает верную")
    func layoutFollowsKeysWithoutNotifications() throws {
        var core = makeCore(currentLayout: abc.id)
        // Кэш узнал о собственном переключении, уведомления системы не было,
        // `update(currentLayout:)` не вызывался: раскладка приходит из нажатий.
        type("руддщ", into: &core, in: russianWin)
        let (_, firstEffects) = trigger(&core, in: russianWin)
        let firstStart = try #require(parse(firstEffects).starts.first)
        #expect(firstStart.request.currentLayout == russianWin.id)
        let firstWord = try #require(firstStart.request.buffer.lastWord())
        #expect(firstWord.text == "руддщ")
        let firstReplacement = try #require(
            TypedWordConversion().replacement(for: firstWord, pair: Fixture.abcWin)
        )
        #expect(firstReplacement.insertText == "hello")
        _ = core.operationFinished(
            generation: firstStart.generation,
            outcome: .wordReplaced(firstReplacement, isUndo: false)
        )

        // Программа сама переключила на ABC: кэш об этом знает, `update(currentLayout:)` не было.
        _ = send(&core, .key(press(.space, layout: abc)))
        type("ghbdtn", into: &core)
        #expect(core.currentLayout == abc.id)
        let (_, secondEffects) = trigger(&core)
        let secondStart = try #require(parse(secondEffects).starts.first)
        #expect(secondStart.request.currentLayout == abc.id)
        let secondWord = try #require(secondStart.request.buffer.lastWord())
        let secondReplacement = try #require(
            TypedWordConversion().replacement(for: secondWord, pair: Fixture.abcWin)
        )
        _ = core.operationFinished(
            generation: secondStart.generation,
            outcome: .wordReplaced(secondReplacement, isUndo: false)
        )

        let (_, undoEffects) = trigger(&core, in: russianWin)
        let undoStart = try #require(parse(undoEffects).starts.first)
        #expect(undoStart.request.undo == secondReplacement.undo(restoring: abc.id))
    }

    @Test("П-1.52а otherLayout остаётся причиной сброса без пары раскладок")
    func bufferLossOtherLayoutWithoutPair() throws {
        var core = makeCore(pair: nil, currentLayout: abc.id)
        let stroke = try #require(russianWin.stroke(for: "й"))
        let event = InputEvent.key(press(stroke.keyCode, text: "й", layout: abc))
        let (disposition, effects) = send(&core, event)
        #expect(disposition == .pass)
        #expect(parse(effects).doubts.isEmpty)
        #expect(core.buffer.isEmpty)
        #expect(core.currentLayout == abc.id)

        let (_, triggerEffects) = trigger(&core)
        let start = try #require(parse(triggerEffects).starts.first)
        #expect(
            start.request.bufferLoss
                == BufferLoss(reason: .otherLayout, repeats: 1, currentLayout: abc.id)
        )
    }

    @Test("П-1.53 обратное направление: латинские буквы при запомненной RussianWin пишутся по RussianWin")
    func observedLayoutReverse() throws {
        var core = makeCore(currentLayout: russianWin.id)
        var doubts: [(stored: LayoutID, symbol: LayoutID, system: LayoutID?)] = []
        for character in "ghbdtn" {
            let stroke = try #require(abc.stroke(for: character))
            let shift = stroke.level == .shift || stroke.level == .shiftCaps
            let event = InputEvent.key(
                press(stroke.keyCode, text: String(character), layout: russianWin, shift: shift)
            )
            let arbitration2 = core.beginLayoutArbitration(for: event, origin: .user)
            #expect(arbitration2)
            let (_, effects) = send(&core, event, systemLayout: russianWin.id)
            doubts.append(contentsOf: parse(effects).doubts)
        }
        #expect(doubts.count == 1)
        #expect(doubts.first?.stored == russianWin.id)
        #expect(doubts.first?.symbol == abc.id)
        #expect(doubts.first?.system == russianWin.id)
        #expect(core.currentLayout == russianWin.id)
        #expect(core.buffer.keys.map(\.text).joined() == "привет")
        #expect(core.buffer.keys.allSatisfy { $0.layout == russianWin.id })
    }

    @Test("П-1.54 слово начато в ABC, продолжено русскими буквами: буфер не сброшен")
    func mixedLayoutWordKeepsBuffer() throws {
        var core = makeCore(currentLayout: abc.id)
        _ = send(&core, key("a", in: abc))
        let event = key("п", in: russianWin)
        let (_, effects) = send(&core, event)
        #expect(parse(effects).doubts.isEmpty)
        #expect(core.buffer.keys.map(\.text).joined() == "aп")
        #expect(core.buffer.keys.map(\.layout) == [abc.id, russianWin.id])
        #expect(core.currentLayout == russianWin.id)
    }

    @Test("П-1.55 возвращённое нажатие другой раскладки сбрасывает буфер без спора")
    func releasedKeyDoesNotCorrectLayout() throws {
        var core = makeCore(currentLayout: abc.id)
        type("ghbdtn", into: &core)
        let (_, triggerEffects) = trigger(&core)
        let operation = try #require(parse(triggerEffects).starts.first)
        _ = send(&core, key("a", in: abc), held: "a")
        _ = core.operationFinished(generation: operation.generation, outcome: .nothingSelected)
        #expect(labels(core.takeHeldBatch().events) == ["a"])
        #expect(core.pendingReleased == 1)

        let stroke = try #require(russianWin.stroke(for: "й"))
        let releasedEvent = InputEvent.key(press(stroke.keyCode, text: "й", layout: abc))
        let (disposition, effects) = send(
            &core,
            releasedEvent,
            origin: .released(generation: operation.generation)
        )
        #expect(disposition == .pass)
        #expect(parse(effects).doubts.isEmpty)
        #expect(core.buffer.isEmpty)
        #expect(core.currentLayout == abc.id)
    }

    @Test("П-1.56 фаза busy: нажатие придержано, спора нет")
    func busyKeyDoesNotCorrectLayout() throws {
        var core = makeCore(currentLayout: abc.id)
        _ = trigger(&core)
        let stroke = try #require(russianWin.stroke(for: "й"))
        let event = InputEvent.key(press(stroke.keyCode, text: "й", layout: abc))
        let (disposition, effects) = send(&core, event, held: "й")
        #expect(disposition == .hold)
        #expect(parse(effects).doubts.isEmpty)
        #expect(core.currentLayout == abc.id)
        #expect(core.buffer.isEmpty)
    }

    @Test("П-1.57 семь спорных нажатий подряд: проверка нужна перед каждым")
    func everyDisputedKeyRequiresArbitration() throws {
        var core = makeCore(currentLayout: abc.id)
        let stroke = try #require(russianWin.stroke(for: "е"))
        let disputed = InputEvent.key(press(stroke.keyCode, text: "е", layout: abc))
        var doubtEntries: [(stored: LayoutID, symbol: LayoutID, system: LayoutID?)] = []
        for _ in 0..<7 {
            let arbitration3 = core.beginLayoutArbitration(for: disputed, origin: .user)
            #expect(arbitration3)
            let (_, effects) = send(&core, disputed, systemLayout: abc.id)
            doubtEntries.append(contentsOf: parse(effects).doubts)
        }
        #expect(doubtEntries.count == 1)
        #expect(
            doubtEntries.first?.stored == abc.id
                && doubtEntries.first?.symbol == russianWin.id
                && doubtEntries.first?.system == abc.id
        )
        #expect(core.buffer.keys.map(\.text).joined() == "ttttttt")
    }

    @Test("П-1.58 ответ системы меняется посреди слова: второе нажатие исправляет память")
    func systemAnswerChangesMidWord() throws {
        var core = makeCore(currentLayout: abc.id)
        let stroke = try #require(russianWin.stroke(for: "е"))
        let disputed = InputEvent.key(press(stroke.keyCode, text: "е", layout: abc))

        let arbitration4 = core.beginLayoutArbitration(for: disputed, origin: .user)
        #expect(arbitration4)
        let (_, firstEffects) = send(&core, disputed, systemLayout: abc.id)
        #expect(parse(firstEffects).doubts.count == 1)
        #expect(core.buffer.keys.map(\.text).joined() == "t")
        #expect(core.currentLayout == abc.id)

        let arbitration5 = core.beginLayoutArbitration(for: disputed, origin: .user)
        #expect(arbitration5)
        let (_, secondEffects) = send(&core, disputed, systemLayout: russianWin.id)
        let parsed = parse(secondEffects)
        #expect(parsed.doubts.isEmpty)
        #expect(parsed.corrected.count == 1)
        #expect(parsed.corrected.first?.from == abc.id)
        #expect(parsed.corrected.first?.to == russianWin.id)
        #expect(core.currentLayout == russianWin.id)
        #expect(core.buffer.keys.map(\.text).joined() == "tе")
        #expect(core.buffer.keys.map(\.layout) == [abc.id, russianWin.id])
        #expect(!core.buffer.hasUnknownPrefix)
    }

    @Test("П-1.60 спор есть, а текст запомненной раскладки не один видимый скаляр")
    func disputedKeyWithoutStoredSingleScalarResets() throws {
        let stroke = try #require(russianWin.stroke(for: "е"))
        let customABC = KeyboardLayout(
            id: abc.id,
            name: "ABC",
            languages: ["en"],
            table: [KeyStroke(keyCode: stroke.keyCode, level: .plain): "tt"]
        )
        let pair = try #require(LayoutPair(first: customABC, second: russianWin))
        var core = makeCore(
            layouts: [customABC, russianWin],
            pair: pair,
            currentLayout: abc.id
        )
        let event = InputEvent.key(press(stroke.keyCode, text: "е", layout: abc))
        let (disposition, effects) = send(&core, event, systemLayout: abc.id)
        let parsed = parse(effects)

        #expect(disposition == .pass)
        #expect(parsed.doubts.count == 1)
        #expect(parsed.doubts.first?.stored == abc.id)
        #expect(parsed.doubts.first?.symbol == russianWin.id)
        #expect(parsed.doubts.first?.system == abc.id)
        #expect(parsed.corrected.isEmpty)
        #expect(core.buffer.isEmpty)
        #expect(core.buffer.hasUnknownPrefix)
        #expect(core.currentLayout == abc.id)

        let (_, triggerEffects) = trigger(&core)
        let start = try #require(parse(triggerEffects).starts.first)
        #expect(start.request.bufferLoss?.reason == .otherLayout)
    }

    @Test("П-1.61 память отстала: первое спорное нажатие пишется по ответу системы RussianWin")
    func memoryLaggedCorrectsOnFirstKey() throws {
        var core = makeCore(currentLayout: abc.id)
        let word = "привет"
        for (index, character) in word.enumerated() {
            if index == 0 {
                let stroke = try #require(russianWin.stroke(for: character))
                let shift = stroke.level == .shift || stroke.level == .shiftCaps
                let event = InputEvent.key(
                    press(stroke.keyCode, text: String(character), layout: abc, shift: shift)
                )
                let arbitration6 = core.beginLayoutArbitration(for: event, origin: .user)
                #expect(arbitration6)
                let (_, effects) = send(&core, event, systemLayout: russianWin.id)
                let parsed = parse(effects)
                #expect(parsed.corrected.count == 1)
                #expect(parsed.corrected.first?.from == abc.id)
                #expect(parsed.corrected.first?.to == russianWin.id)
                #expect(parsed.doubts.isEmpty)
                #expect(core.currentLayout == russianWin.id)
                #expect(core.buffer.keys.map(\.text).joined() == "п")
                #expect(core.buffer.keys.allSatisfy { $0.layout == russianWin.id })
            } else {
                let event = key(character, in: russianWin)
                let arbitration7 = core.beginLayoutArbitration(for: event, origin: .user)
                #expect(!arbitration7)
                let (_, effects) = send(&core, event)
                #expect(parse(effects).doubts.isEmpty)
                #expect(parse(effects).corrected.isEmpty)
            }
        }
        #expect(core.buffer.keys.map(\.text).joined() == word)
        #expect(core.buffer.keys.allSatisfy { $0.layout == russianWin.id })

        let (_, triggerEffects) = trigger(&core, in: russianWin)
        let start = try #require(parse(triggerEffects).starts.first)
        #expect(start.request.bufferLoss == nil)
        #expect(start.request.buffer.lastWord()?.text == word)
    }

    @Test("П-1.62 память отстала посреди слова: буфер не сброшен, раскладки клавиш разные")
    func memoryLaggedMidWordKeepsBuffer() throws {
        var core = makeCore(currentLayout: abc.id)
        type("ab", into: &core)
        let stroke = try #require(russianWin.stroke(for: "е"))
        let event = InputEvent.key(press(stroke.keyCode, text: "е", layout: abc))
        let arbitration8 = core.beginLayoutArbitration(for: event, origin: .user)
        #expect(arbitration8)

        let (_, effects) = send(&core, event, systemLayout: russianWin.id)
        let parsed = parse(effects)
        #expect(parsed.corrected.count == 1)
        #expect(parsed.corrected.first?.from == abc.id)
        #expect(parsed.corrected.first?.to == russianWin.id)
        #expect(parsed.doubts.isEmpty)
        #expect(core.buffer.keys.map(\.text).joined() == "abе")
        #expect(core.buffer.keys.map(\.layout) == [abc.id, abc.id, russianWin.id])
        #expect(core.currentLayout == russianWin.id)
    }

    @Test("П-1.63 система не ответила или назвала третью раскладку: буфер сброшен")
    func missingOrThirdSystemLayoutResetsBuffer() throws {
        let cases: [LayoutID?] = [nil, russian.id]
        for system in cases {
            var core = makeCore(
                layouts: [abc, russianWin, russian],
                pair: Fixture.abcWin,
                currentLayout: abc.id
            )
            let stroke = try #require(russianWin.stroke(for: "е"))
            let event = InputEvent.key(press(stroke.keyCode, text: "е", layout: abc))
            let (disposition, effects) = send(&core, event, systemLayout: system)
            let parsed = parse(effects)

            #expect(disposition == .pass)
            #expect(parsed.corrected.isEmpty)
            #expect(parsed.doubts.count == 1)
            #expect(parsed.doubts.first?.stored == abc.id)
            #expect(parsed.doubts.first?.symbol == russianWin.id)
            #expect(parsed.doubts.first?.system == system)
            if let first = effects.first, case .log(.layoutDoubt) = first {
                // Журнал спора идёт первым эффектом.
            } else {
                Issue.record("layoutDoubt должен быть первым эффектом проверочного нажатия")
            }
            #expect(core.buffer.isEmpty)
            #expect(core.buffer.hasUnknownPrefix)
            #expect(core.currentLayout == abc.id)

            let (_, triggerEffects) = trigger(&core)
            let start = try #require(parse(triggerEffects).starts.first)
            #expect(start.request.bufferLoss?.reason == .otherLayout)
        }
    }

    @Test("потерянная буква делает начало слова неизвестным, остаток не переводится")
    func lostLetterMarksUnknownPrefix() throws {
        var core = makeCore(currentLayout: abc.id)
        type("ab", into: &core)
        let stroke = try #require(russianWin.stroke(for: "е"))
        let disputed = InputEvent.key(press(stroke.keyCode, text: "е", layout: abc))

        let arbitration9 = core.beginLayoutArbitration(for: disputed, origin: .user)
        #expect(arbitration9)
        let (disposition, effects) = send(&core, disputed)
        #expect(disposition == .pass)
        #expect(parse(effects).doubts.count == 1)
        #expect(core.buffer.isEmpty)
        #expect(core.buffer.hasUnknownPrefix)

        for character in "cdt" {
            let event = key(character, in: abc)
            let arbitration10 = core.beginLayoutArbitration(for: event, origin: .user)
            #expect(!arbitration10)
            _ = send(&core, event)
        }
        #expect(core.buffer.keys.map(\.text).joined() == "cdt")
        #expect(core.buffer.hasUnknownPrefix)

        let (_, triggerEffects) = trigger(&core)
        let start = try #require(parse(triggerEffects).starts.first)
        #expect(start.request.buffer.lastWord() == nil)
        _ = core.operationFinished(generation: start.generation, outcome: .nothingSelected)

        _ = send(&core, .key(press(.space, layout: abc)))
        for character in "ok" {
            _ = send(&core, key(character, in: abc))
        }
        let (_, nextEffects) = trigger(&core)
        let next = try #require(parse(nextEffects).starts.first)
        #expect(next.request.buffer.lastWord()?.text == "ok")
    }

    @Test("неизвестное начало слова переживает сочетание клавиш и отказ перевода выделения")
    func unknownPrefixSurvivesShortcutAndRefusal() throws {
        var core = makeCore(currentLayout: abc.id)
        let stroke = try #require(russianWin.stroke(for: "е"))
        let disputed = InputEvent.key(press(stroke.keyCode, text: "е", layout: abc))
        let lostNeedsCheck = core.beginLayoutArbitration(for: disputed, origin: .user)
        #expect(lostNeedsCheck)
        // Система не ответила: буква ушла в программу мимо буфера.
        _ = send(&core, disputed)
        #expect(core.buffer.hasUnknownPrefix)

        // ⌘S: текст и курсор на месте, новой границы слова нет.
        let save = try #require(abc.stroke(for: "s"))
        _ = send(&core, .key(press(save.keyCode, layout: abc, command: true)))
        #expect(core.buffer.isEmpty)
        #expect(core.buffer.hasUnknownPrefix)

        // Клавиша исправления: слова нет, перевод выделения отказал, экран не менялся.
        let (_, firstEffects) = trigger(&core)
        let first = try #require(parse(firstEffects).starts.first)
        #expect(first.request.buffer.lastWord() == nil)
        _ = core.operationFinished(
            generation: first.generation,
            outcome: .selectionRefused(.unverifiedField)
        )
        #expect(core.buffer.hasUnknownPrefix)

        type("cdt", into: &core)
        #expect(core.buffer.keys.map(\.text).joined() == "cdt")
        let (_, secondEffects) = trigger(&core)
        let second = try #require(parse(secondEffects).starts.first)
        #expect(second.request.buffer.lastWord() == nil)
        _ = core.operationFinished(generation: second.generation, outcome: .nothingSelected)

        // Щелчок мыши — новая позиция курсора: пометка снимается.
        _ = send(&core, .mouseDown)
        #expect(!core.buffer.hasUnknownPrefix)
    }

    @Test("после пробела сочетание клавиш и отказ не возвращают пометку: следующее слово переводится")
    func unknownPrefixNotCarriedPastSpace() throws {
        for step in ["shortcut", "refused", "unchanged"] {
            var core = makeCore(currentLayout: abc.id)
            let stroke = try #require(russianWin.stroke(for: "е"))
            let disputed = InputEvent.key(press(stroke.keyCode, text: "е", layout: abc))
            _ = send(&core, disputed)
            #expect(core.buffer.hasUnknownPrefix)
            type("cd", into: &core)
            _ = send(&core, .key(press(.space, layout: abc)))
            #expect(!core.buffer.currentWordStartUnknown)

            if step == "shortcut" {
                let save = try #require(abc.stroke(for: "s"))
                _ = send(&core, .key(press(save.keyCode, layout: abc, command: true)))
            } else {
                type("ok", into: &core)
                let (_, effects) = trigger(&core)
                let start = try #require(parse(effects).starts.first)
                let outcome: HotkeyOutcome =
                    step == "refused" ? .selectionRefused(.unverifiedField) : .selectionUnchanged
                _ = core.operationFinished(generation: start.generation, outcome: outcome)
            }
            #expect(core.buffer.isEmpty, "\(step)")
            #expect(!core.buffer.hasUnknownPrefix, "\(step)")

            type("ghbdtn", into: &core)
            let (_, effects) = trigger(&core)
            let start = try #require(parse(effects).starts.first)
            #expect(start.request.buffer.lastWord()?.text == "ghbdtn", "\(step)")
        }
    }

    @Test("сторож операции не снимает пометку неизвестного начала слова")
    func watchdogKeepsUnknownPrefix() throws {
        var core = makeCore(currentLayout: abc.id)
        let stroke = try #require(russianWin.stroke(for: "е"))
        let disputed = InputEvent.key(press(stroke.keyCode, text: "е", layout: abc))
        _ = send(&core, disputed)
        #expect(core.buffer.hasUnknownPrefix)

        let (_, effects) = trigger(&core)
        let start = try #require(parse(effects).starts.first)
        _ = core.watchdogFired(generation: start.generation, phase: .operation)
        #expect(core.buffer.hasUnknownPrefix)
        // Запоздалый результат отменённой операции ничего не меняет.
        _ = core.operationFinished(generation: start.generation, outcome: .nothingSelected)
        #expect(core.buffer.hasUnknownPrefix)
        #expect(core.isIdle)

        type("cdt", into: &core)
        let (_, nextEffects) = trigger(&core)
        let next = try #require(parse(nextEffects).starts.first)
        #expect(next.request.buffer.lastWord() == nil)
    }

    @Test("сочетание клавиш без потерянной буквы пометку не ставит")
    func shortcutAloneDoesNotMarkUnknownPrefix() throws {
        var core = makeCore(currentLayout: abc.id)
        type("ab", into: &core)
        let save = try #require(abc.stroke(for: "s"))
        _ = send(&core, .key(press(save.keyCode, layout: abc, command: true)))
        #expect(core.buffer.isEmpty)
        #expect(!core.buffer.hasUnknownPrefix)
    }

    @Test("клавиша исправления с Option не начинает проверку раскладки и не сдвигает эпоху")
    func optionHotkeyDoesNotArbitrate() throws {
        var settings = Settings()
        let a = try #require(abc.stroke(for: "a"))
        settings.hotkey = Hotkey(keyCode: a.keyCode, option: true)
        var core = makeCore(settings: settings, currentLayout: russianWin.id)
        // Символ отстал: при запомненной RussianWin приходит текст ABC для ⌥A.
        let abcText = try #require(abc.text(for: KeyStroke(keyCode: a.keyCode, level: .option)))
        let hot = InputEvent.key(
            press(a.keyCode, text: abcText, layout: russianWin, option: true)
        )
        let epoch = core.inputEpoch
        let hotNeedsCheck = core.beginLayoutArbitration(for: hot, origin: .user)
        #expect(!hotNeedsCheck)
        #expect(core.inputEpoch == epoch)

        // Та же клавиша с другой клавишей исправления — обычное спорное нажатие.
        var plainCore = makeCore(currentLayout: russianWin.id)
        let plainNeedsCheck = plainCore.beginLayoutArbitration(for: hot, origin: .user)
        #expect(plainNeedsCheck)
    }

    @Test("третья раскладка при непустом буфере делает начало слова неизвестным")
    func thirdLayoutOnNonEmptyBufferMarksUnknownPrefix() throws {
        var core = makeCore(
            layouts: [abc, russianWin, russian],
            pair: Fixture.abcWin,
            currentLayout: abc.id
        )
        type("ab", into: &core)
        let stroke = try #require(russianWin.stroke(for: "е"))
        let disputed = InputEvent.key(press(stroke.keyCode, text: "е", layout: abc))

        let arbitration11 = core.beginLayoutArbitration(for: disputed, origin: .user)
        #expect(arbitration11)
        let (_, effects) = send(&core, disputed, systemLayout: russian.id)
        let parsed = parse(effects)
        #expect(parsed.doubts.count == 1)
        #expect(parsed.doubts.first?.system == russian.id)
        #expect(core.buffer.isEmpty)
        #expect(core.buffer.hasUnknownPrefix)

        for character in "cdt" {
            _ = send(&core, key(character, in: abc))
        }
        let (_, triggerEffects) = trigger(&core)
        let start = try #require(parse(triggerEffects).starts.first)
        #expect(start.request.buffer.lastWord() == nil)
        _ = core.operationFinished(generation: start.generation, outcome: .nothingSelected)

        _ = send(&core, .key(press(.space, layout: abc)))
        for character in "ok" {
            _ = send(&core, key(character, in: abc))
        }
        let (_, nextEffects) = trigger(&core)
        let next = try #require(parse(nextEffects).starts.first)
        #expect(next.request.buffer.lastWord()?.text == "ok")
    }

    @Test("после .wordReplaced с переключением раскладки первое спорное нажатие требует проверки")
    func wordReplacedLayoutSwitchRequiresCheck() throws {
        var core = makeCore(currentLayout: abc.id)
        let russianStroke = try #require(russianWin.stroke(for: "е"))
        let disputed = InputEvent.key(press(russianStroke.keyCode, text: "е", layout: abc))
        let arbitration12 = core.beginLayoutArbitration(for: disputed, origin: .user)
        #expect(arbitration12)
        _ = send(&core, disputed, systemLayout: abc.id)
        #expect(core.buffer.keys.map(\.text).joined() == "t")

        let (_, startEffects) = trigger(&core)
        let start = try #require(parse(startEffects).starts.first)
        let segment = try #require(start.request.buffer.lastWord())
        let replacement = try #require(
            TypedWordConversion().replacement(for: segment, pair: Fixture.abcWin)
        )
        _ = core.operationFinished(
            generation: start.generation,
            outcome: .wordReplaced(replacement, isUndo: false)
        )
        #expect(core.buffer.keys.map(\.text).joined() == "е")
        #expect(core.buffer.keys.allSatisfy { $0.layout == russianWin.id })

        let latinStroke = try #require(abc.stroke(for: "t"))
        let reverseDisputed = InputEvent.key(
            press(latinStroke.keyCode, text: "t", layout: russianWin)
        )
        let arbitration13 = core.beginLayoutArbitration(for: reverseDisputed, origin: .user)
        #expect(arbitration13)
    }

    @Test("запись layoutDoubt подавляет повторы и обновляется при смене тройки или раскладки")
    func layoutDoubtLoggingSuppressesRepeats() throws {
        var core = makeCore(
            layouts: [abc, russianWin, russian],
            pair: Fixture.abcWin,
            currentLayout: abc.id
        )
        let stroke = try #require(russianWin.stroke(for: "е"))
        let disputed = InputEvent.key(press(stroke.keyCode, text: "е", layout: abc))

        let (_, first) = send(&core, disputed, systemLayout: abc.id)
        let firstDoubts = parse(first).doubts
        #expect(firstDoubts.count == 1)
        #expect(firstDoubts.first?.stored == abc.id)
        #expect(firstDoubts.first?.symbol == russianWin.id)
        #expect(firstDoubts.first?.system == abc.id)

        let (_, repeatSame) = send(&core, disputed, systemLayout: abc.id)
        #expect(parse(repeatSame).doubts.isEmpty)

        core.update(currentLayout: russian.id)
        let (_, afterLayoutChange) = send(&core, disputed, systemLayout: abc.id)
        #expect(parse(afterLayoutChange).doubts.count == 1)
        let (_, repeatAfterLayout) = send(&core, disputed, systemLayout: abc.id)
        #expect(parse(repeatAfterLayout).doubts.isEmpty)

        let (_, answerChanged) = send(&core, disputed, systemLayout: nil)
        #expect(parse(answerChanged).doubts.count == 1)
        #expect(parse(answerChanged).doubts.first?.system == nil)
        let (_, sameNil) = send(&core, disputed, systemLayout: nil)
        #expect(parse(sameNil).doubts.isEmpty)

        let latinStroke = try #require(abc.stroke(for: "t"))
        let reverse = InputEvent.key(
            press(latinStroke.keyCode, text: "t", layout: russianWin)
        )
        let (_, reverseEffects) = send(&core, reverse, systemLayout: russianWin.id)
        let reverseDoubts = parse(reverseEffects).doubts
        #expect(reverseDoubts.count == 1)
        #expect(reverseDoubts.first?.stored == russianWin.id)
        #expect(reverseDoubts.first?.symbol == abc.id)
        #expect(reverseDoubts.first?.system == russianWin.id)
    }

    @Test("П-1.66 beginLayoutArbitration ложна без спора и вне допустимого ввода")
    func beginLayoutArbitrationFalseCases() throws {
        let stroke = try #require(russianWin.stroke(for: "е"))
        let disputed = InputEvent.key(press(stroke.keyCode, text: "е", layout: abc))
        var core = makeCore(currentLayout: abc.id)
        let epoch = core.inputEpoch

        let arbitration14 = core.beginLayoutArbitration(for: key("a", in: abc), origin: .user)
        #expect(!arbitration14)
        let commandKey = core.beginLayoutArbitration(
            for: .key(press(stroke.keyCode, text: "е", layout: abc, command: true)),
            origin: .user
        )
        #expect(!commandKey)
        let controlKey = core.beginLayoutArbitration(
            for: .key(press(stroke.keyCode, text: "е", layout: abc, control: true)),
            origin: .user
        )
        #expect(!controlKey)
        let modifierKey = core.beginLayoutArbitration(
            for: .key(press(KeyCode(rawValue: 55), text: "", layout: abc)),
            origin: .user
        )
        #expect(!modifierKey)
        let releasedKey = core.beginLayoutArbitration(
            for: disputed,
            origin: .released(generation: 0)
        )
        #expect(!releasedKey)
        #expect(core.inputEpoch == epoch)

        var busyCore = makeCore(currentLayout: abc.id)
        _ = trigger(&busyCore)
        #expect(!busyCore.isIdle)
        let arbitration15 = busyCore.beginLayoutArbitration(for: disputed, origin: .user)
        #expect(!arbitration15)

        var blockedCore = makeCore(currentLayout: abc.id)
        blockedCore.update(secureInput: true)
        let arbitration16 = blockedCore.beginLayoutArbitration(for: disputed, origin: .user)
        #expect(!arbitration16)

        var stoppedCore = makeCore(currentLayout: abc.id, resume: false)
        let arbitration17 = stoppedCore.beginLayoutArbitration(for: disputed, origin: .user)
        #expect(!arbitration17)

        var noPairCore = makeCore(pair: nil, currentLayout: abc.id)
        let arbitration18 = noPairCore.beginLayoutArbitration(for: disputed, origin: .user)
        #expect(!arbitration18)

        let arbitration19 = core.beginLayoutArbitration(for: disputed, origin: .user)
        #expect(arbitration19)
        #expect(core.inputEpoch == epoch + 1)
    }

    @Test("П-1.53 причина потери буфера: щелчок, успешный набор и пустой запуск")
    func bufferLossAfterMouseAndFresh() throws {
        var core = makeCore(frontmost: "com.example.app", currentLayout: abc.id)
        _ = send(&core, .mouseDown)
        type("ghbdtn", into: &core)
        let (_, typedEffects) = trigger(&core)
        let typed = try #require(parse(typedEffects).starts.first)
        #expect(typed.request.bufferLoss == nil)

        var clicked = makeCore(frontmost: "com.example.app", currentLayout: abc.id)
        _ = send(&clicked, .mouseDown)
        let (_, clickedEffects) = trigger(&clicked)
        let afterClick = try #require(parse(clickedEffects).starts.first)
        #expect(
            afterClick.request.bufferLoss
                == BufferLoss(reason: .mouse, repeats: 1, currentLayout: abc.id)
        )

        var fresh = makeCore(frontmost: "com.example.app", currentLayout: abc.id)
        let (_, freshEffects) = trigger(&fresh)
        let freshStart = try #require(parse(freshEffects).starts.first)
        #expect(
            freshStart.request.bufferLoss
                == BufferLoss(reason: nil, repeats: 0, currentLayout: abc.id)
        )
    }
}
