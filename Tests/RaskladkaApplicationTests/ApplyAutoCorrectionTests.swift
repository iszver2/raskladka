import Foundation
import Testing
import RaskladkaApplication
import RaskladkaDomain
import RaskladkaTestSupport

private let abc = Fixture.layout("ABC")
private let russianWin = Fixture.layout("RussianWin")
private let appID = "com.example.app"

private func backspaces(_ count: Int) -> [Call] {
    Array(repeating: .backspace(1), count: count)
}

private func typedCalls(_ text: String) -> [Call] {
    text.map { .type(String($0)) }
}

private func makeSwitchReplacement(_ text: String = "ghbdtn") throws -> WordReplacement {
    let keys = typed(text + " ", in: abc)
    let segment = WordSegment(range: 0..<keys.count, keys: keys)
    return try #require(
        TypedWordConversion().replacement(for: segment, pair: Fixture.abcWin)
    )
}

private func makeTextCorrection(
    expected: String,
    insert: String,
    kind: AutoKind
) throws -> TextCorrection {
    try #require(
        TextCorrection(
            expectedText: expected,
            insertText: insert,
            switchTo: nil,
            restoreLayout: nil,
            kinds: [kind]
        )
    )
}

private func switchRequest(
    _ replacement: WordReplacement,
    expectedBundleID: String? = appID,
    preceded: Bool = true,
    settings: Settings = Settings()
) -> AutoApplyRequest {
    AutoApplyRequest(
        action: .apply(.switchLayout(replacement, originalCore: "ghbdtn")),
        expectedBundleID: expectedBundleID,
        precededBySpaceInBuffer: preceded,
        settings: settings
    )
}

private func textRequest(
    _ correction: TextCorrection,
    kind: AutoKind = .yo,
    originalCore: String = "еще",
    expectedBundleID: String? = appID,
    preceded: Bool = true,
    settings: Settings = Settings()
) -> AutoApplyRequest {
    AutoApplyRequest(
        action: .apply(.text(correction, kind: kind, originalCore: originalCore)),
        expectedBundleID: expectedBundleID,
        precededBySpaceInBuffer: preceded,
        settings: settings
    )
}

@Suite("ApplyAutoCorrection")
struct ApplyAutoCorrectionTests {
    @Test("успех автопереключения: раскладка до удаления и без настройки")
    func switchSuccess() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.caret = .text("ghbdtn ")
        let replacement = try makeSwitchReplacement()
        var settings = Settings()
        settings.switchLayoutAfterConversion = false
        let request = switchRequest(replacement, preceded: false, settings: settings)

        let outcome = world.applyAuto.run(request, token: OperationToken())

        #expect(outcome == .autoSwitched(replacement, originalCore: "ghbdtn"))
        #expect(world.eventLog.events == [.autoCorrected(kind: .layoutSwitch, keys: 7)])
        #expect(world.log.calls == [
            .secureInputCheck,
            .axTextBeforeCaret(8),
            .select(russianWin.id),
        ] + backspaces(7) + typedCalls("привет "))
        #expect(world.pointer.callCount == 0)
    }

    @Test("неудача переключения раскладки записывается, замена продолжается")
    func switchFailureIsLogged() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.caret = .text("ghbdtn ")
        world.switcher.selectResult = false
        let replacement = try makeSwitchReplacement()

        let outcome = world.applyAuto.run(
            switchRequest(replacement),
            token: OperationToken()
        )

        #expect(outcome == .autoSwitched(replacement, originalCore: "ghbdtn"))
        #expect(world.eventLog.events == [
            .layoutSwitchFailed(russianWin.id),
            .autoCorrected(kind: .layoutSwitch, keys: 7),
        ])
        #expect(world.log.calls == [
            .secureInputCheck,
            .axTextBeforeCaret(8),
            .select(russianWin.id),
        ] + backspaces(7) + typedCalls("привет "))
    }

    @Test("успех текстового исправления")
    func textSuccess() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.caret = .text("еще ")
        let correction = try makeTextCorrection(expected: "еще ", insert: "ещё ", kind: .yo)

        let outcome = world.applyAuto.run(
            textRequest(correction, kind: .yo, originalCore: "еще"),
            token: OperationToken()
        )

        #expect(outcome == .autoTextCorrected(correction, kind: .yo, originalCore: "еще"))
        #expect(world.eventLog.events == [.autoCorrected(kind: .yo, keys: 4)])
        #expect(world.log.calls == [
            .secureInputCheck,
            .axTextBeforeCaret(5),
        ] + backspaces(4) + typedCalls("ещё "))
    }

    @Test("успех отмены текста")
    func undoTextSuccess() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.caret = .text("ещё ")
        let correction = try makeTextCorrection(expected: "еще ", insert: "ещё ", kind: .yo)
        let inverse = correction.inverse
        let request = AutoApplyRequest(
            action: .undoText(inverse, kind: .yo, originalCore: "еще"),
            expectedBundleID: appID,
            precededBySpaceInBuffer: true,
            settings: Settings()
        )

        let outcome = world.applyAuto.run(request, token: OperationToken())

        #expect(outcome == .autoTextUndone(kind: .yo, originalCore: "еще"))
        #expect(world.eventLog.events == [.autoUndone(kind: .yo)])
        #expect(world.log.calls == [
            .secureInputCheck,
            .waitModifiers(Timing.modifiersTimeoutMs),
            .axTextBeforeCaret(5),
        ] + backspaces(4) + typedCalls("еще "))
    }

    @Test("отмена текста с зажатым модификатором ждёт его отпускания")
    func undoTextWaitsForModifiers() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.caret = .text("ещё ")
        let correction = try makeTextCorrection(expected: "еще ", insert: "ещё ", kind: .yo)
        let inverse = correction.inverse
        let request = AutoApplyRequest(
            action: .undoText(inverse, kind: .yo, originalCore: "еще"),
            expectedBundleID: appID,
            precededBySpaceInBuffer: true,
            settings: Settings()
        )
        let synthesizer = world.synthesizer
        synthesizer.heldModifierNames = ["command"]
        synthesizer.afterCall = {
            synthesizer.heldModifierNames = []
        }

        let outcome = world.applyAuto.run(request, token: OperationToken())

        #expect(outcome == .autoTextUndone(kind: .yo, originalCore: "еще"))
        #expect(synthesizer.waitCallCount == 1)
        #expect(world.log.calls == [
            .secureInputCheck,
            .waitModifiers(Timing.modifiersTimeoutMs),
            .axTextBeforeCaret(5),
        ] + backspaces(4) + typedCalls("еще "))
    }

    @Test("отмена текста: модификатор не отпущен → modifiersHeld")
    func undoTextModifiersTimeout() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.role = "AXTextArea"
        let correction = try makeTextCorrection(expected: "еще ", insert: "ещё ", kind: .yo)
        let request = AutoApplyRequest(
            action: .undoText(correction.inverse, kind: .yo, originalCore: "еще"),
            expectedBundleID: appID,
            precededBySpaceInBuffer: true,
            settings: Settings()
        )
        world.synthesizer.heldModifierNames = ["command"]
        world.synthesizer.waitResult = false

        let outcome = world.applyAuto.run(request, token: OperationToken())

        #expect(outcome == .autoSkipped(.modifiersHeld))
        #expect(world.log.calls == [
            .secureInputCheck,
            .waitModifiers(Timing.modifiersTimeoutMs),
        ])
        #expect(world.eventLog.events == [
            .autoSkipped(reason: .modifiersHeld),
            .failureContext(app: appID, role: "AXTextArea"),
        ])
    }

    @Test("отказ шага 1: отменённая операция")
    func cancelledBeforeStart() throws {
        let world = FakeWorld()
        let token = OperationToken()
        token.cancel()

        let outcome = world.applyAuto.run(
            switchRequest(try makeSwitchReplacement()),
            token: token
        )

        #expect(outcome == .autoSkipped(.cancelled))
        #expect(world.log.calls.isEmpty)
        #expect(world.eventLog.events == [.autoSkipped(reason: .cancelled)])
    }

    @Test("отказ шага 2: защищённый ввод")
    func secureInputRefusal() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.role = "AXTextArea"
        world.secureInput.isActive = true

        let outcome = world.applyAuto.run(
            switchRequest(try makeSwitchReplacement()),
            token: OperationToken()
        )

        #expect(outcome == .autoSkipped(.secureInput))
        #expect(world.log.calls == [.secureInputCheck])
        #expect(world.reader.focusedRoleCallCount == 0)
        #expect(world.eventLog.events == [
            .autoSkipped(reason: .secureInput),
            .failureContext(app: appID, role: nil),
        ])
    }

    @Test("отказ шага 3: программа сменилась")
    func appChangedRefusal() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = "com.example.other"
        world.reader.role = "AXTextArea"

        let outcome = world.applyAuto.run(
            switchRequest(try makeSwitchReplacement()),
            token: OperationToken()
        )

        #expect(outcome == .autoSkipped(.appChanged))
        #expect(world.log.calls == [.secureInputCheck])
        #expect(world.eventLog.events == [
            .autoSkipped(reason: .appChanged),
            .failureContext(app: "com.example.other", role: "AXTextArea"),
        ])
    }

    @Test("отказ шага 4: зажаты модификаторы")
    func modifiersHeldRefusal() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.role = "AXTextArea"
        world.synthesizer.heldModifierNames = ["command"]

        let outcome = world.applyAuto.run(
            switchRequest(try makeSwitchReplacement()),
            token: OperationToken()
        )

        #expect(outcome == .autoSkipped(.modifiersHeld))
        #expect(world.log.calls == [.secureInputCheck])
        #expect(world.synthesizer.waitCallCount == 0)
        #expect(world.eventLog.events == [
            .autoSkipped(reason: .modifiersHeld),
            .failureContext(app: appID, role: "AXTextArea"),
        ])
    }

    @Test("отказ шага 5: выделение")
    func selectionRefusal() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.role = "AXTextArea"
        world.reader.caret = .selectionPresent

        let outcome = world.applyAuto.run(
            switchRequest(try makeSwitchReplacement()),
            token: OperationToken()
        )

        #expect(outcome == .autoSkipped(.selectionPresent))
        #expect(world.log.calls == [
            .secureInputCheck,
            .axTextBeforeCaret(8),
        ])
        #expect(world.eventLog.events == [
            .autoSkipped(reason: .selectionPresent),
            .failureContext(app: appID, role: "AXTextArea"),
        ])
    }

    @Test("отказ шага 5: текст не совпал")
    func textMismatchRefusal() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.role = "AXTextArea"
        world.reader.caret = .text("ghbdtm ")

        let outcome = world.applyAuto.run(
            switchRequest(try makeSwitchReplacement()),
            token: OperationToken()
        )

        #expect(outcome == .autoSkipped(.textMismatch))
        #expect(world.log.calls == [
            .secureInputCheck,
            .axTextBeforeCaret(8),
        ])
        #expect(world.eventLog.events == [
            .autoSkipped(reason: .textMismatch),
            .failureContext(app: appID, role: "AXTextArea"),
        ])
    }

    @Test("отказ шага 5: сверка недоступна и запрещена")
    func unverifiedRefusal() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.role = "AXTextArea"
        world.reader.caret = .unsupported

        let outcome = world.applyAuto.run(
            switchRequest(try makeSwitchReplacement()),
            token: OperationToken()
        )

        #expect(outcome == .autoSkipped(.unverified))
        #expect(world.log.calls == [
            .secureInputCheck,
            .axTextBeforeCaret(8),
        ])
        #expect(world.eventLog.events == [
            .autoSkipped(reason: .unverified),
            .failureContext(app: appID, role: "AXTextArea"),
        ])
    }

    @Test("verify: совпадения и отказы")
    func verifyCases() {
        #expect(ApplyAutoCorrection.verify(read: .text("ghbdtn "), expected: "ghbdtn ") == .matched)
        #expect(ApplyAutoCorrection.verify(read: .text(" ghbdtn "), expected: "ghbdtn ") == .matched)
        #expect(ApplyAutoCorrection.verify(read: .text("\nghbdtn "), expected: "ghbdtn ") == .matched)
        #expect(ApplyAutoCorrection.verify(read: .text("xghbdtn "), expected: "ghbdtn ") == .mismatch)
        #expect(ApplyAutoCorrection.verify(read: .text("ghbdtn"), expected: "ghbdtn ") == .mismatch)
        #expect(ApplyAutoCorrection.verify(read: .text("ghbdtm "), expected: "ghbdtn ") == .mismatch)
        #expect(ApplyAutoCorrection.verify(read: .selectionPresent, expected: "ghbdtn ") == .selection)
        #expect(ApplyAutoCorrection.verify(read: .unsupported, expected: "ghbdtn ") == .unavailable)
        #expect(ApplyAutoCorrection.verify(read: .failed, expected: "ghbdtn ") == .unavailable)
    }

    @Test("без сверки: текст без пробела в буфере не трогается")
    func unverifiedTextNeedsPrecedingSpace() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.role = "AXTextArea"
        world.reader.caret = .unsupported
        let correction = try makeTextCorrection(expected: "еще ", insert: "ещё ", kind: .yo)
        var settings = Settings()
        settings.autoAllowUnverified = true

        let outcome = world.applyAuto.run(
            textRequest(correction, preceded: false, settings: settings),
            token: OperationToken()
        )

        #expect(outcome == .autoSkipped(.unverified))
        #expect(world.log.calls == [
            .secureInputCheck,
            .axTextBeforeCaret(5),
        ])
        #expect(world.eventLog.events == [
            .autoSkipped(reason: .unverified),
            .failureContext(app: appID, role: "AXTextArea"),
        ])
    }

    @Test("без сверки: автопереключение выполняется без пробела в буфере")
    func unverifiedSwitchRuns() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.caret = .unsupported
        let replacement = try makeSwitchReplacement()
        var settings = Settings()
        settings.autoAllowUnverified = true

        let outcome = world.applyAuto.run(
            switchRequest(replacement, preceded: false, settings: settings),
            token: OperationToken()
        )

        #expect(outcome == .autoSwitched(replacement, originalCore: "ghbdtn"))
        #expect(world.log.calls == [
            .secureInputCheck,
            .axTextBeforeCaret(8),
            .axReadSelection,
            .select(russianWin.id),
        ] + backspaces(7) + typedCalls("привет "))
    }

    @Test("без сверки: перехват мыши не работает → unverified, экран не тронут")
    func unverifiedRequiresPointerObservation() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.role = "AXTextArea"
        world.reader.caret = .unsupported
        world.pointer.isObserved = false
        let replacement = try makeSwitchReplacement()
        var settings = Settings()
        settings.autoAllowUnverified = true

        let outcome = world.applyAuto.run(
            switchRequest(replacement, preceded: false, settings: settings),
            token: OperationToken()
        )

        #expect(outcome == .autoSkipped(.unverified))
        #expect(world.log.calls == [
            .secureInputCheck,
            .axTextBeforeCaret(8),
        ])
        #expect(!world.log.calls.contains { $0 == .backspace(1) })
        #expect(world.eventLog.events == [
            .autoSkipped(reason: .unverified),
            .failureContext(app: appID, role: "AXTextArea"),
        ])
    }

    @Test("без сверки: наблюдение пропало перед шагом 6 → unverified, экран не тронут")
    func unverifiedRechecksPointerBeforeScreenChange() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.role = "AXTextArea"
        world.reader.caret = .unsupported
        world.pointer.setResponses([true, false])
        let replacement = try makeSwitchReplacement()
        var settings = Settings()
        settings.autoAllowUnverified = true

        let outcome = world.applyAuto.run(
            switchRequest(replacement, preceded: false, settings: settings),
            token: OperationToken()
        )

        #expect(outcome == .autoSkipped(.unverified))
        #expect(world.pointer.callCount == 2)
        #expect(world.log.calls == [
            .secureInputCheck,
            .axTextBeforeCaret(8),
            .axReadSelection,
        ])
        #expect(!world.log.calls.contains { call in
            if case .backspace = call { return true }
            if case .select = call { return true }
            return false
        })
        #expect(world.eventLog.events == [
            .autoSkipped(reason: .unverified),
            .failureContext(app: appID, role: "AXTextArea"),
        ])
    }

    @Test("без сверки: непустое выделение → selectionPresent, экран не тронут")
    func unverifiedRefusesSelection() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.role = "AXTextArea"
        world.reader.caret = .unsupported
        world.reader.selection = .selected(text: "выделение", editability: .editable)
        let replacement = try makeSwitchReplacement()
        var settings = Settings()
        settings.autoAllowUnverified = true

        let outcome = world.applyAuto.run(
            switchRequest(replacement, preceded: false, settings: settings),
            token: OperationToken()
        )

        #expect(outcome == .autoSkipped(.selectionPresent))
        #expect(world.log.calls == [
            .secureInputCheck,
            .axTextBeforeCaret(8),
            .axReadSelection,
        ])
        #expect(!world.log.calls.contains { $0 == .backspace(1) })
        #expect(world.eventLog.events == [
            .autoSkipped(reason: .selectionPresent),
            .failureContext(app: appID, role: "AXTextArea"),
        ])
    }

    @Test("без сверки: пустое или неподдерживаемое выделение не мешает")
    func unverifiedRunsWithoutSelection() throws {
        let selections: [SelectionRead] = [.empty, .unsupported]
        for selection in selections {
            let world = FakeWorld()
            world.frontmost.bundleID = appID
            world.reader.caret = .unsupported
            world.reader.selection = selection
            let replacement = try makeSwitchReplacement()
            var settings = Settings()
            settings.autoAllowUnverified = true

            let outcome = world.applyAuto.run(
                switchRequest(replacement, preceded: false, settings: settings),
                token: OperationToken()
            )

            #expect(outcome == .autoSwitched(replacement, originalCore: "ghbdtn"))
            #expect(world.log.calls == [
                .secureInputCheck,
                .axTextBeforeCaret(8),
                .axReadSelection,
                .select(russianWin.id),
            ] + backspaces(7) + typedCalls("привет "))
        }
    }

    @Test("без сверки: текст с пробелом в буфере выполняется")
    func unverifiedTextWithPrecedingSpaceRuns() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.caret = .unsupported
        let correction = try makeTextCorrection(expected: "еще ", insert: "ещё ", kind: .yo)
        var settings = Settings()
        settings.autoAllowUnverified = true

        let outcome = world.applyAuto.run(
            textRequest(correction, preceded: true, settings: settings),
            token: OperationToken()
        )

        #expect(outcome == .autoTextCorrected(correction, kind: .yo, originalCore: "еще"))
        #expect(world.log.calls == [
            .secureInputCheck,
            .axTextBeforeCaret(5),
            .axReadSelection,
        ] + backspaces(4) + typedCalls("ещё "))
    }

    @Test("отмена после второго Backspace → autoPartial")
    func cancellationDuringDeletion() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.caret = .text("ghbdtn ")
        let replacement = try makeSwitchReplacement()
        let token = OperationToken()
        let synthesizer = world.synthesizer
        synthesizer.afterCall = {
            if synthesizer.backspaceCallCount == 2 {
                token.cancel()
            }
        }

        let outcome = world.applyAuto.run(
            switchRequest(replacement),
            token: token
        )

        #expect(outcome == .autoPartial)
        #expect(world.log.calls.filter { $0 == .backspace(1) }.count == 2)
        #expect(!world.log.calls.contains { call in
            if case .type = call { return true }
            return false
        })
        #expect(world.eventLog.events == [.autoPartial])
    }

    @Test("отмена до первого Backspace → autoSkipped(.cancelled)")
    func cancellationBeforeDeletion() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.caret = .text("ghbdtn ")
        let replacement = try makeSwitchReplacement()
        let token = OperationToken()
        world.switcher.onSelect = { _ in token.cancel() }

        let outcome = world.applyAuto.run(
            switchRequest(replacement),
            token: token
        )

        #expect(outcome == .autoSkipped(.cancelled))
        #expect(world.log.calls == [
            .secureInputCheck,
            .axTextBeforeCaret(8),
            .select(russianWin.id),
        ])
        #expect(world.eventLog.events == [.autoSkipped(reason: .cancelled)])
    }

    @Test("отказ первого Backspace → autoSkipped(.cancelled), печати нет")
    func firstBackspaceFailure() throws {
        let world = FakeWorld()
        world.frontmost.bundleID = appID
        world.reader.caret = .text("ghbdtn ")
        world.synthesizer.backspaceFailureCall = 1
        let replacement = try makeSwitchReplacement()

        let outcome = world.applyAuto.run(
            switchRequest(replacement),
            token: OperationToken()
        )

        #expect(outcome == .autoSkipped(.cancelled))
        #expect(world.log.calls == [
            .secureInputCheck,
            .axTextBeforeCaret(8),
            .select(russianWin.id),
            .backspace(1),
        ])
        #expect(world.eventLog.events == [.autoSkipped(reason: .cancelled)])
    }
}
