import Foundation
import Testing
import RaskladkaApplication
import RaskladkaDomain
import RaskladkaTestSupport

private let abc = Fixture.layout("ABC")
private let pair = Fixture.abcWin
private let fallbackBundleID = "com.example.app"

private let shortRussian = "руддщ"
private let shortLatin = "hello"
private let longRussian = String(repeating: "руддщ\n", count: 60)
private let longLatin = String(repeating: "hello\n", count: 60)

private func typedCalls(_ text: String) -> [Call] {
    text.map { .type(String($0)) }
}

/// Настройки с явным разрешением переводить неподтверждённое выделение.
private func unverifiedSettings() -> Settings {
    var settings = Settings()
    settings.allowUnverifiedSelection = true
    return settings
}

private func run(
    _ world: FakeWorld,
    settings: Settings = Settings(),
    currentLayout: LayoutID? = nil,
    bundleID: String? = nil,
    token: OperationToken = OperationToken()
) -> HotkeyOutcome {
    world.convertSelection.run(
        request: conversionRequest(
            settings: settings,
            currentLayout: currentLayout,
            frontmostBundleID: bundleID
        ),
        pair: pair,
        token: token
    )
}

private func restoreCalls(_ world: FakeWorld) -> [Call] {
    world.log.calls.filter { call in
        if case .clipboardRestore = call { return true }
        return false
    }
}

private func changeCountReads(_ world: FakeWorld) -> Int {
    world.log.calls.filter { $0 == .clipboardChangeCount }.count
}

/// Запасной путь: снимок, проверка версии, Cmd+C, обнаружение изменения, чтение и сверка.
private let fallbackPrelude: [Call] = [
    .axReadSelection,
    .clipboardSnapshot,
    .clipboardChangeCount,
    .copy,
    .clipboardChangeCount,
    .clipboardRead,
    .clipboardChangeCount,
]

@Suite("ConvertSelection")
struct ConvertSelectionTests {
    @Test("П-4.1 короткий текст из AX печатается, выделение сохраняется")
    func shortAXSelectionIsTyped() {
        let world = FakeWorld()
        world.reader.selection = .selected(text: shortRussian, editability: .editable)

        let outcome = run(world)

        #expect(outcome == .selectionConverted(to: abc.id))
        #expect(world.log.calls == [.axReadSelection]
            + typedCalls(shortLatin)
            + [.select(abc.id), .axSelectBeforeCaret(5)])
        #expect(world.eventLog.events.contains(
            .selectionConverted(characters: 5, to: abc.id, viaClipboard: false, pasted: false)
        ))
    }

    @Test("П-4.2 AX подтвердил пустое выделение — Cmd+C не отправляется")
    func emptySelectionDoesNotCopy() {
        let world = FakeWorld()
        world.reader.selection = .empty

        let outcome = run(world)

        #expect(outcome == .nothingSelected)
        #expect(world.log.calls == [.axReadSelection])
        #expect(world.eventLog.events == [.nothingSelected])
    }

    @Test("П-4.3 нередактируемое выделение — отказ без изменений")
    func readOnlySelectionIsRefused() {
        let world = FakeWorld()
        world.reader.selection = .selected(text: shortRussian, editability: .readOnly)

        let outcome = run(world)

        #expect(outcome == .selectionRefused(.notEditable))
        #expect(world.log.calls == [.axReadSelection])
        #expect(world.eventLog.events == [.selectionRefused(.notEditable)])
    }

    @Test("П-4.4 терминал — отказ до чтения AX и буфера обмена")
    func disabledApplicationIsRefused() {
        let world = FakeWorld()
        world.reader.selection = .selected(text: shortRussian, editability: .editable)

        let outcome = run(world, bundleID: "com.apple.Terminal")

        #expect(outcome == .selectionRefused(.disabledForApp))
        #expect(world.log.calls.isEmpty)
        #expect(world.eventLog.events == [.selectionRefused(.disabledForApp)])
    }

    @Test("П-4.5 запасной путь: снимок, Cmd+C, чтение, печать, возврат снимка")
    func unverifiedSelectionFallback() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .unsupported
        world.synthesizer.copyText = shortRussian

        let outcome = run(world, settings: unverifiedSettings(), bundleID: fallbackBundleID)

        #expect(outcome == .selectionConverted(to: abc.id))
        #expect(world.log.calls == fallbackPrelude
            + typedCalls(shortLatin)
            + [.clipboardRestore(expected: 42), .select(abc.id)])
        #expect(world.clipboard.text == "старое")
        #expect(world.eventLog.events.contains(
            .selectionConverted(characters: 5, to: abc.id, viaClipboard: true, pasted: false)
        ))
    }

    @Test("П-4.6 AX unsupported при запрете неподтверждённого выделения — unverifiedField")
    func unverifiedSelectionCanBeDisabled() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .unsupported

        let outcome = run(world)

        #expect(outcome == .selectionRefused(.unverifiedField))
        #expect(world.log.calls == [.axReadSelection])
        #expect(world.clipboard.text == "старое")
    }

    @Test("П-4.7 Cmd+C не изменил буфер обмена — ничего не делаем")
    func copyWithoutChangeMeansNothingSelected() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .unsupported

        let outcome = run(world, settings: unverifiedSettings(), bundleID: fallbackBundleID)

        #expect(outcome == .nothingSelected)
        #expect(Array(world.log.calls.prefix(3)) == [.axReadSelection, .clipboardSnapshot, .clipboardChangeCount])
        #expect(restoreCalls(world).isEmpty)
        #expect(world.clipboard.text == "старое")
        let sleeps = world.log.calls.filter { $0 == .sleep(Timing.clipboardPollStepMs) }
        #expect(sleeps.count == Timing.clipboardPollLimitMs / Timing.clipboardPollStepMs)
        #expect(changeCountReads(world) == 31)
    }

    @Test("П-4.8 текст из буфера обмена с переводом строки отвергается")
    func lineEndingClipboardTextIsUnsafe() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .unsupported
        world.synthesizer.copyText = "руддщ\n"

        let outcome = run(world, settings: unverifiedSettings(), bundleID: fallbackBundleID)

        #expect(outcome == .selectionRefused(.unsafeClipboardText))
        #expect(world.log.calls == fallbackPrelude + [.clipboardRestore(expected: 42)])
        #expect(world.clipboard.text == "старое")
    }

    @Test("П-4.9 многострочный текст из буфера обмена отвергается")
    func multilineClipboardTextIsUnsafe() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .unsupported
        world.synthesizer.copyText = "руддщ\nцщкдв"

        let outcome = run(world, settings: unverifiedSettings(), bundleID: fallbackBundleID)

        #expect(outcome == .selectionRefused(.unsafeClipboardText))
        #expect(restoreCalls(world) == [.clipboardRestore(expected: 42)])
        #expect(world.clipboard.text == "старое")
    }

    @Test("П-4.10 снимок недоступен — отказ до Cmd+C")
    func snapshotUnavailable() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .unsupported
        world.clipboard.snapshotReturnsNil = true
        world.synthesizer.copyText = shortRussian

        let outcome = run(world, settings: unverifiedSettings(), bundleID: fallbackBundleID)

        #expect(outcome == .selectionRefused(.clipboardUnavailable))
        #expect(world.log.calls == [.axReadSelection, .clipboardSnapshot])
        #expect(world.clipboard.text == "старое")
    }

    @Test("П-4.11 длинный текст из AX вставляется через буфер и возвращается")
    func longAXSelectionIsPasted() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .selected(text: longRussian, editability: .editable)

        let outcome = run(world)

        #expect(outcome == .selectionConverted(to: abc.id))
        #expect(world.log.calls == [
            .axReadSelection,
            .clipboardSnapshot,
            .clipboardWriteTransient(longLatin, expected: 41),
            .clipboardChangeCount,
            .paste,
            .sleep(Timing.pastePauseMs),
            .clipboardRestore(expected: 42),
            .select(abc.id),
        ])
        #expect(world.clipboard.text == "старое")
        #expect(world.eventLog.events.contains(
            .selectionConverted(
                characters: longLatin.count,
                to: abc.id,
                viaClipboard: false,
                pasted: true
            )
        ))
    }

    @Test("П-4.12 длинный текст, редактируемость неизвестна — отказ")
    func longSelectionWithUnknownEditabilityIsRefused() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .selected(text: longRussian, editability: .unknown)

        let outcome = run(world, settings: unverifiedSettings())

        #expect(outcome == .selectionRefused(.tooLongForTyping))
        #expect(world.log.calls == [.axReadSelection])
        #expect(world.clipboard.text == "старое")
    }

    @Test("П-4.13 перевод ничего не меняет — selectionUnchanged, снимок возвращён")
    func unchangedResultRestoresClipboard() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .unsupported
        world.synthesizer.copyText = "12345"

        let outcome = run(world, settings: unverifiedSettings(), bundleID: fallbackBundleID)

        #expect(outcome == .selectionUnchanged)
        #expect(world.log.calls == fallbackPrelude + [.clipboardRestore(expected: 42)])
        #expect(world.clipboard.text == "старое")
    }

    @Test("П-4.14 пользователь скопировал своё — его текст не затирается")
    func externalCopyIsNotOverwritten() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .selected(text: longRussian, editability: .editable)
        let clipboard = world.clipboard
        world.sleeper.onSleep = { milliseconds, _ in
            if milliseconds == Timing.pastePauseMs {
                clipboard.simulateExternalCopy("пользователь")
            }
        }

        let outcome = run(world)

        #expect(outcome == .selectionConverted(to: abc.id))
        #expect(world.clipboard.text == "пользователь")
        #expect(restoreCalls(world) == [.clipboardRestore(expected: 42)])
        #expect(world.eventLog.events.contains(.clipboardRestoreSkipped))
    }

    @Test("П-4.15 отмена до запуска — ни одного вызова портов, в том числе Cmd+C")
    func cancellationBeforeStartTouchesNothing() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .unsupported
        let token = OperationToken()
        token.cancel()

        let outcome = run(world, settings: unverifiedSettings(), bundleID: fallbackBundleID, token: token)

        #expect(outcome == .skipped(.cancelled))
        #expect(world.log.calls.isEmpty)
        #expect(world.clipboard.text == "старое")
        #expect(world.eventLog.events == [.skipped(.cancelled)])
    }

    @Test("П-4.16 без сохранения выделения selectBeforeCaret не вызывается")
    func selectionIsNotRestored() {
        let withAX = FakeWorld()
        withAX.reader.selection = .selected(text: shortRussian, editability: .editable)
        var settings = Settings()
        settings.keepSelection = false

        _ = run(withAX, settings: settings)
        #expect(!withAX.log.calls.contains { call in
            if case .axSelectBeforeCaret = call { return true }
            return false
        })

        let withClipboard = FakeWorld(initialClipboard: "старое")
        withClipboard.reader.selection = .unsupported
        withClipboard.synthesizer.copyText = shortRussian

        _ = run(withClipboard, settings: unverifiedSettings(), bundleID: fallbackBundleID)
        #expect(!withClipboard.log.calls.contains { call in
            if case .axSelectBeforeCaret = call { return true }
            return false
        })
    }

    @Test("П-4.17 журнал событий ни для одного исхода не содержит текста")
    func logDoesNotContainText() {
        for world in allWorlds() {
            #expect(!world.eventLog.events.isEmpty)
            for event in world.eventLog.events {
                let description = String(describing: event)
                let reflection = String(reflecting: event)
                for text in [shortRussian, shortLatin, longRussian, longLatin] {
                    #expect(!description.contains(text))
                    #expect(!reflection.contains(text))
                }
            }
        }
    }

    @Test(
        "П-4.18 отказ порта: точный исход и полный журнал вызовов",
        arguments: PortFailure.allCases
    )
    func portFailureHasExactOutcomeAndCalls(_ failure: PortFailure) {
        let setup = failure.setup()
        let outcome = run(
            setup.world,
            settings: setup.settings,
            bundleID: setup.bundleID
        )

        #expect(outcome == setup.outcome)
        #expect(setup.world.log.calls == setup.calls)
    }

    @Test("П-4.19 отмена во время опроса счётчика — skipped, печати нет")
    func cancellationDuringPollSkips() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .unsupported
        let token = OperationToken()
        let clipboard = world.clipboard
        clipboard.onBeforeChangeCountRead = { readNumber in
            if readNumber == 2 {
                token.cancel()
            }
        }

        let outcome = run(world, settings: unverifiedSettings(), bundleID: fallbackBundleID, token: token)

        #expect(outcome == .skipped(.cancelled))
        #expect(!world.log.calls.contains { call in
            if case .type = call { return true }
            return false
        })
        #expect(world.eventLog.events == [.skipped(.cancelled)])
    }

    @Test("П-4.20 чужое копирование между опросом и чтением — clipboardChanged без возврата")
    func externalCopyBetweenPollAndReadIsRefused() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .unsupported
        let clipboard = world.clipboard
        clipboard.onBeforeChangeCountRead = { readNumber in
            if readNumber == 2 {
                clipboard.simulateExternalCopy("чужое")
            }
        }
        clipboard.onReadString = {
            clipboard.applyCopy(shortRussian)
        }

        let outcome = run(world, settings: unverifiedSettings(), bundleID: fallbackBundleID)

        #expect(outcome == .selectionRefused(.clipboardChanged))
        #expect(world.log.calls == [
            .axReadSelection,
            .clipboardSnapshot,
            .clipboardChangeCount,
            .copy,
            .clipboardChangeCount,
            .clipboardRead,
            .clipboardChangeCount,
        ])
        #expect(restoreCalls(world).isEmpty)
        #expect(world.clipboard.text == shortRussian)
    }

    @Test("П-4.21 отложенное копирование: Cmd+C сработал на 5-м опросе")
    func deferredCopyIsRead() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .unsupported
        world.synthesizer.copyText = shortRussian
        world.synthesizer.copyDelayPolls = 5

        let outcome = run(world, settings: unverifiedSettings(), bundleID: fallbackBundleID)

        #expect(outcome == .selectionConverted(to: abc.id))
        var pollCalls: [Call] = []
        for poll in 0..<5 {
            pollCalls.append(.clipboardChangeCount)
            if poll < 4 {
                pollCalls.append(.sleep(Timing.clipboardPollStepMs))
            }
        }
        #expect(world.log.calls == [
            .axReadSelection,
            .clipboardSnapshot,
            .clipboardChangeCount,
            .copy,
        ] + pollCalls + [
            .clipboardRead,
            .clipboardChangeCount,
        ] + typedCalls(shortLatin) + [
            .clipboardRestore(expected: 42),
            .select(abc.id),
        ])
        #expect(world.clipboard.text == "старое")
    }

    @Test("П-4.22 сон втрое дольше запрошенного — опрос прекращается по часам")
    func slowSleepStillRespectsDeadline() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .unsupported
        world.sleeper.multiplier = 3

        let outcome = run(world, settings: unverifiedSettings(), bundleID: fallbackBundleID)

        #expect(outcome == .nothingSelected)
        #expect(changeCountReads(world) < 30)
        #expect(world.clock.nowMs() <= UInt64(Timing.clipboardPollLimitMs + Timing.clipboardPollStepMs * 3))
    }

    @Test("П-4.23 readString вернул nil после изменения счётчика — unsafe, снимок возвращён")
    func nilReadAfterChangeIsUnsafe() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .unsupported
        world.synthesizer.copyText = shortRussian
        world.clipboard.readReturnsNil = true

        let outcome = run(world, settings: unverifiedSettings(), bundleID: fallbackBundleID)

        #expect(outcome == .selectionRefused(.unsafeClipboardText))
        #expect(world.log.calls == fallbackPrelude + [.clipboardRestore(expected: 42)])
        #expect(world.clipboard.text == "старое")
    }

    @Test("П-4.24 AX unknown: без разрешения — unverifiedField, с разрешением — перевод")
    func unknownEditabilityDependsOnSetting() {
        let refused = FakeWorld()
        refused.reader.selection = .selected(text: shortRussian, editability: .unknown)

        let refusedOutcome = run(refused)
        #expect(refusedOutcome == .selectionRefused(.unverifiedField))
        #expect(refused.log.calls == [.axReadSelection])

        let allowed = FakeWorld()
        allowed.reader.selection = .selected(text: shortRussian, editability: .unknown)

        let allowedOutcome = run(allowed, settings: unverifiedSettings())
        #expect(allowedOutcome == .selectionConverted(to: abc.id))
        #expect(allowed.log.calls == [.axReadSelection]
            + typedCalls(shortLatin)
            + [.select(abc.id), .axSelectBeforeCaret(5)])
    }

    @Test("П-4.25 AX unsupported: без разрешения и без адресата — unverifiedField")
    func unsupportedSelectionNeedsPermissionAndTarget() {
        let withoutPermission = FakeWorld()
        withoutPermission.reader.selection = .unsupported
        #expect(run(withoutPermission) == .selectionRefused(.unverifiedField))
        #expect(withoutPermission.log.calls == [.axReadSelection])

        let withoutTarget = FakeWorld()
        withoutTarget.reader.selection = .unsupported
        let outcome = run(withoutTarget, settings: unverifiedSettings(), bundleID: nil)
        #expect(outcome == .selectionRefused(.unverifiedField))
        #expect(withoutTarget.log.calls == [.axReadSelection])
    }

    @Test("П-4.26 вставка: чужое копирование между снимком и записью — конфликт")
    func externalCopyBetweenSnapshotAndWriteConflicts() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .selected(text: longRussian, editability: .editable)
        let clipboard = world.clipboard
        clipboard.onAfterSnapshot = {
            clipboard.simulateExternalCopy("пользователь")
        }

        let outcome = run(world)

        #expect(outcome == .selectionRefused(.clipboardChanged))
        #expect(world.log.calls == [
            .axReadSelection,
            .clipboardSnapshot,
            .clipboardWriteTransient(longLatin, expected: 41),
        ])
        #expect(restoreCalls(world).isEmpty)
        #expect(world.clipboard.text == "пользователь")
    }

    @Test("П-4.27 вставка: запись не удалась после очистки — снимок возвращён с новым счётчиком")
    func failedWriteAfterClearRestoresSnapshot() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .selected(text: longRussian, editability: .editable)
        world.clipboard.writeFailsAfterClear = true

        let outcome = run(world)

        #expect(outcome == .selectionRefused(.clipboardUnavailable))
        #expect(world.log.calls == [
            .axReadSelection,
            .clipboardSnapshot,
            .clipboardWriteTransient(longLatin, expected: 41),
            .clipboardRestore(expected: 42),
        ])
        #expect(world.clipboard.text == "старое")
    }

    @Test("П-4.37 отказ записи без изменения буфера: снимок не восстанавливается")
    func failedWriteWithoutChangeSkipsRestore() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .selected(text: longRussian, editability: .editable)
        world.clipboard.writeFailsWithoutChange = true

        let outcome = run(world)

        #expect(outcome == .selectionRefused(.clipboardUnavailable))
        #expect(restoreCalls(world).isEmpty)
        #expect(world.clipboard.text == "старое")
    }

    @Test("П-4.28 вставка: чужое копирование между записью и Cmd+V — Cmd+V не отправлен")
    func externalCopyAfterWritePreventsPaste() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .selected(text: longRussian, editability: .editable)
        let clipboard = world.clipboard
        clipboard.onAfterWrite = {
            clipboard.simulateExternalCopy("пользователь")
        }

        let outcome = run(world)

        #expect(outcome == .selectionRefused(.clipboardChanged))
        #expect(world.log.calls == [
            .axReadSelection,
            .clipboardSnapshot,
            .clipboardWriteTransient(longLatin, expected: 41),
            .clipboardChangeCount,
        ])
        #expect(!world.log.calls.contains(.paste))
        #expect(world.clipboard.text == "пользователь")
    }

    @Test("П-4.29 частичная печать: отказ на 3-м символе — selectionPartial")
    func typeFailureAfterSomeCharactersIsPartial() {
        let world = FakeWorld()
        world.reader.selection = .selected(text: shortRussian, editability: .editable)
        world.synthesizer.typeFailureCall = 3

        let outcome = run(world)

        #expect(outcome == .selectionPartial)
        #expect(world.log.calls == [.axReadSelection, .type("h"), .type("e"), .type("l")])
        #expect(world.eventLog.events == [.selectionPartial])
    }

    @Test("П-4.30 частичная печать: отказ на 1-м символе — selectionUnchanged")
    func typeFailureAtFirstCharacterIsUnchanged() {
        let world = FakeWorld()
        world.reader.selection = .selected(text: shortRussian, editability: .editable)
        world.synthesizer.typeFailureCall = 1

        let outcome = run(world)

        #expect(outcome == .selectionUnchanged)
        #expect(world.log.calls == [.axReadSelection, .type("h")])
        #expect(world.eventLog.events == [.selectionUnchanged])
    }

    @Test("П-4.31 отмена после печати — select и selectBeforeCaret не вызываются")
    func cancellationAfterTypingSkipsLayoutAndSelection() {
        let world = FakeWorld()
        world.reader.selection = .selected(text: shortRussian, editability: .editable)
        let token = OperationToken()
        let synthesizer = world.synthesizer
        synthesizer.afterCall = {
            if synthesizer.typeCallCount == 5 {
                token.cancel()
            }
        }

        let outcome = run(world, token: token)

        #expect(outcome == .selectionConverted(to: abc.id))
        #expect(world.log.calls == [.axReadSelection] + typedCalls(shortLatin))
        #expect(!world.log.calls.contains(.select(abc.id)))
        #expect(!world.log.calls.contains(.axSelectBeforeCaret(5)))
        #expect(world.eventLog.events.contains(
            .selectionConverted(characters: 5, to: abc.id, viaClipboard: false, pasted: false)
        ))
    }

    @Test("П-4.32 отмена после снимка — writeTransient не вызывался")
    func cancellationAfterSnapshotSkipsWrite() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .selected(text: longRussian, editability: .editable)
        let token = OperationToken()
        world.clipboard.onAfterSnapshot = { token.cancel() }

        let outcome = run(world, token: token)

        #expect(outcome == .skipped(.cancelled))
        #expect(world.log.calls == [.axReadSelection, .clipboardSnapshot])
        #expect(!world.log.calls.contains { call in
            if case .clipboardWriteTransient = call { return true }
            return false
        })
        #expect(world.clipboard.text == "старое")
    }

    @Test("П-4.33 отмена после чтения счётчика — Cmd+V не отправлен, снимок возвращён")
    func cancellationBeforePasteRestores() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .selected(text: longRussian, editability: .editable)
        let token = OperationToken()
        world.clipboard.onBeforeChangeCountRead = { readNumber in
            if readNumber == 1 {
                token.cancel()
            }
        }

        let outcome = run(world, token: token)

        #expect(outcome == .skipped(.cancelled))
        #expect(!world.log.calls.contains(.paste))
        #expect(restoreCalls(world) == [.clipboardRestore(expected: 42)])
        #expect(world.clipboard.text == "старое")
    }

    @Test("П-4.34 отмена во время переключения раскладки — выделение не меняется")
    func cancellationDuringSelectSkipsSelectionRestore() {
        let world = FakeWorld()
        world.reader.selection = .selected(text: shortRussian, editability: .editable)
        let token = OperationToken()
        world.switcher.onSelect = { _ in token.cancel() }

        let outcome = run(world, token: token)

        #expect(outcome == .selectionConverted(to: abc.id))
        #expect(world.log.calls == [.axReadSelection] + typedCalls(shortLatin) + [.select(abc.id)])
        #expect(!world.log.calls.contains(.axSelectBeforeCaret(5)))
        #expect(world.eventLog.events.contains(
            .selectionConverted(characters: 5, to: abc.id, viaClipboard: false, pasted: false)
        ))
    }

    @Test("П-4.35 изменение буфера после срока опроса не принимается")
    func changeAfterDeadlineIsIgnored() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .unsupported
        world.sleeper.multiplier = 3
        let clipboard = world.clipboard
        let clock = world.clock
        world.sleeper.onSleep = { _, _ in
            if clock.nowMs() >= UInt64(Timing.clipboardPollLimitMs) {
                clipboard.simulateExternalCopy("поздно")
            }
        }

        let outcome = run(world, settings: unverifiedSettings(), bundleID: fallbackBundleID)

        #expect(outcome == .nothingSelected)
        #expect(!world.log.calls.contains(.clipboardRead))
        // Чужое изменение остаётся в буфере: мы его не читали и не возвращали.
        #expect(world.clipboard.text == "поздно")
    }

    @Test("П-4.36 счётчик изменился до Cmd+C — отказ без копирования")
    func changeBeforeCopyIsRefused() {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.selection = .unsupported
        let clipboard = world.clipboard
        clipboard.onAfterSnapshot = {
            clipboard.simulateExternalCopy("чужое")
        }

        let outcome = run(world, settings: unverifiedSettings(), bundleID: fallbackBundleID)

        #expect(outcome == .selectionRefused(.clipboardChanged))
        #expect(world.log.calls == [
            .axReadSelection,
            .clipboardSnapshot,
            .clipboardChangeCount,
        ])
        #expect(!world.log.calls.contains(.copy))
        #expect(world.clipboard.text == "чужое")
    }
}

// MARK: - П-4.18: точки отказа и ожидаемый полный журнал

enum PortFailure: String, CaseIterable, Sendable {
    case snapshotUnavailable
    case copyFails
    case readFails
    case typeFails
    case writeFails
    case pasteFails

    struct Setup {
        let world: FakeWorld
        let settings: Settings
        let bundleID: String?
        let outcome: HotkeyOutcome
        let calls: [Call]
    }

    func setup() -> Setup {
        switch self {
        case .snapshotUnavailable:
            let world = FakeWorld(initialClipboard: "старое")
            world.reader.selection = .unsupported
            world.clipboard.snapshotReturnsNil = true
            return Setup(
                world: world,
                settings: unverifiedSettings(),
                bundleID: fallbackBundleID,
                outcome: .selectionRefused(.clipboardUnavailable),
                calls: [.axReadSelection, .clipboardSnapshot]
            )

        case .copyFails:
            let world = FakeWorld(initialClipboard: "старое")
            world.reader.selection = .unsupported
            world.synthesizer.copyResult = false
            return Setup(
                world: world,
                settings: unverifiedSettings(),
                bundleID: fallbackBundleID,
                outcome: .nothingSelected,
                calls: [.axReadSelection, .clipboardSnapshot, .clipboardChangeCount, .copy]
            )

        case .readFails:
            let world = FakeWorld(initialClipboard: "старое")
            world.reader.selection = .unsupported
            world.synthesizer.copyText = shortRussian
            world.clipboard.readReturnsNil = true
            return Setup(
                world: world,
                settings: unverifiedSettings(),
                bundleID: fallbackBundleID,
                outcome: .selectionRefused(.unsafeClipboardText),
                calls: fallbackPrelude + [.clipboardRestore(expected: 42)]
            )

        case .typeFails:
            let world = FakeWorld(initialClipboard: "старое")
            world.reader.selection = .unsupported
            world.synthesizer.copyText = shortRussian
            world.synthesizer.typeFailureCall = 1
            return Setup(
                world: world,
                settings: unverifiedSettings(),
                bundleID: fallbackBundleID,
                outcome: .selectionUnchanged,
                calls: fallbackPrelude
                    + [.type("h"), .clipboardRestore(expected: 42)]
            )

        case .writeFails:
            let world = FakeWorld(initialClipboard: "старое")
            world.reader.selection = .selected(text: longRussian, editability: .editable)
            world.clipboard.writeFailsWithoutChange = true
            return Setup(
                world: world,
                settings: Settings(),
                bundleID: nil,
                outcome: .selectionRefused(.clipboardUnavailable),
                calls: [
                    .axReadSelection,
                    .clipboardSnapshot,
                    .clipboardWriteTransient(longLatin, expected: 41),
                ]
            )

        case .pasteFails:
            let world = FakeWorld(initialClipboard: "старое")
            world.reader.selection = .selected(text: longRussian, editability: .editable)
            world.synthesizer.pasteResult = false
            return Setup(
                world: world,
                settings: Settings(),
                bundleID: nil,
                outcome: .selectionUnchanged,
                calls: [
                    .axReadSelection,
                    .clipboardSnapshot,
                    .clipboardWriteTransient(longLatin, expected: 41),
                    .clipboardChangeCount,
                    .paste,
                    .clipboardRestore(expected: 42),
                ]
            )
        }
    }
}

// MARK: - П-4.17: набор миров, покрывающих разные исходы

private func allWorlds() -> [FakeWorld] {
    var worlds: [FakeWorld] = []
    let converted = FakeWorld()
    converted.reader.selection = .selected(text: shortRussian, editability: .editable)
    _ = run(converted)
    worlds.append(converted)

    let fallback = FakeWorld(initialClipboard: "старое")
    fallback.reader.selection = .unsupported
    fallback.synthesizer.copyText = shortRussian
    _ = run(fallback, settings: unverifiedSettings(), bundleID: fallbackBundleID)
    worlds.append(fallback)

    let partial = FakeWorld()
    partial.reader.selection = .selected(text: shortRussian, editability: .editable)
    partial.synthesizer.typeFailureCall = 3
    _ = run(partial)
    worlds.append(partial)

    let refused = FakeWorld()
    refused.reader.selection = .selected(text: shortRussian, editability: .readOnly)
    _ = run(refused)
    worlds.append(refused)

    let nothing = FakeWorld()
    nothing.reader.selection = .empty
    _ = run(nothing)
    worlds.append(nothing)

    let cancelled = FakeWorld()
    cancelled.reader.selection = .selected(text: shortRussian, editability: .editable)
    let token = OperationToken()
    token.cancel()
    _ = run(cancelled, token: token)
    worlds.append(cancelled)

    return worlds
}

