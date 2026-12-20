import Foundation
import Testing
import RaskladkaApplication
import RaskladkaDomain
import RaskladkaTestSupport

private let abc = Fixture.layout("ABC")
private let russianWin = Fixture.layout("RussianWin")
private let converter = TypedWordConversion()

private func replacement(_ text: String, in layout: KeyboardLayout) throws -> WordReplacement {
    let keys = typed(text, in: layout)
    let segment = WordSegment(range: 0..<keys.count, keys: keys)
    return try #require(converter.replacement(for: segment, pair: Fixture.abcWin))
}

private func backspaces(_ count: Int) -> [Call] {
    Array(repeating: .backspace(1), count: count)
}

private func typedCalls(_ text: String) -> [Call] {
    text.map { .type(String($0)) }
}

@Suite("HandleHotkey")
struct HandleHotkeyTests {
    @Test("П-2.1 защищённый ввод — skipped без вызовов портов")
    func secureInputSkips() {
        let world = FakeWorld()
        world.secureInput.isActive = true
        let request = conversionRequest(buffer: typedBuffer("ghbdtn", in: abc))

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .skipped(.secureInput))
        #expect(world.log.calls == [.secureInputCheck])
        #expect(world.eventLog.events == [
            .skipped(.secureInput),
            .failureContext(app: nil, role: nil),
        ])
    }

    @Test("П-2.2 нет пары раскладок — skipped")
    func missingPairSkips() {
        let world = FakeWorld()
        let request = conversionRequest(buffer: typedBuffer("ghbdtn", in: abc), pair: nil)

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .skipped(.noLayoutPair))
        #expect(world.log.calls == [.secureInputCheck])
        #expect(world.eventLog.events == [
            .skipped(.noLayoutPair),
            .failureContext(app: nil, role: nil),
        ])
    }

    @Test("П-2.3 модификаторы не отпущены — skipped")
    func heldModifiersSkip() {
        let world = FakeWorld()
        world.synthesizer.waitResult = false
        let request = conversionRequest(buffer: typedBuffer("ghbdtn", in: abc))

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .skipped(.modifiersHeld))
        #expect(world.log.calls == [.secureInputCheck, .waitModifiers(500)])
        #expect(world.eventLog.events == [
            .modifiersHeld(names: []),
            .skipped(.modifiersHeld),
            .failureContext(app: nil, role: nil),
        ])
    }

    @Test("П-2.4 запись для отмены — точная отмена слова")
    func undoReplacesWordBack() throws {
        let world = FakeWorld()
        world.reader.caret = .text("привет")
        let word = try replacement("ghbdtn", in: abc)
        let undo = word.undo(restoring: abc.id)
        let request = conversionRequest(undo: undo)

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .wordReplaced(undo, isUndo: true))
        #expect(world.log.calls == [
            .secureInputCheck,
            .waitModifiers(500),
            .axReadSelection,
            .axTextBeforeCaret(6),
            .select(abc.id),
        ] + backspaces(6) + typedCalls("ghbdtn"))
    }

    @Test("П-2.5 слово в буфере, выделения нет — переводится слово")
    func wordIsConvertedWithoutSelection() throws {
        let world = FakeWorld()
        world.reader.selection = .empty
        world.reader.caret = .text("ghbdtn")
        let word = try replacement("ghbdtn", in: abc)
        let request = conversionRequest(buffer: typedBuffer("ghbdtn", in: abc))

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .wordReplaced(word, isUndo: false))
        #expect(world.log.calls == [
            .secureInputCheck,
            .waitModifiers(500),
            .axReadSelection,
            .axTextBeforeCaret(6),
            .select(russianWin.id),
        ] + backspaces(6) + typedCalls("привет"))
    }

    @Test("П-2.6 непустое выделение важнее буфера — переводится выделение")
    func selectionWinsOverBuffer() {
        let world = FakeWorld()
        world.reader.selection = .selected(text: "руддщ", editability: .editable)
        let request = conversionRequest(buffer: typedBuffer("ghbdtn", in: abc))

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .selectionConverted(to: abc.id))
        #expect(world.log.calls == [
            .secureInputCheck,
            .waitModifiers(500),
            .axReadSelection,
        ] + typedCalls("hello") + [
            .select(abc.id),
            .axSelectBeforeCaret(5),
        ])
    }

    @Test("П-2.7 AX не поддерживается — слово по буферу, Cmd+C не отправляется")
    func unsupportedSelectionFallsBackToWord() throws {
        let world = FakeWorld()
        world.reader.selection = .unsupported
        world.reader.caret = .failed
        let word = try replacement("ghbdtn", in: abc)
        let request = conversionRequest(buffer: typedBuffer("ghbdtn", in: abc))

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .wordReplaced(word, isUndo: false))
        #expect(world.log.calls == [
            .secureInputCheck,
            .waitModifiers(500),
            .axReadSelection,
            .axTextBeforeCaret(6),
            .select(russianWin.id),
        ] + backspaces(6) + typedCalls("привет"))
    }

    @Test("П-2.8 буфер пуст, есть выделение — переводится выделение")
    func emptyBufferConvertsSelection() {
        let world = FakeWorld()
        world.reader.selection = .selected(text: "руддщ", editability: .editable)
        let request = conversionRequest()

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .selectionConverted(to: abc.id))
        #expect(world.log.calls == [
            .secureInputCheck,
            .waitModifiers(500),
            .axReadSelection,
        ] + typedCalls("hello") + [
            .select(abc.id),
            .axSelectBeforeCaret(5),
        ])
    }

    @Test("П-2.9 нечего переводить, doNothing — nothingSelected без печати")
    func nothingToConvertDoesNothing() {
        let world = FakeWorld()
        world.reader.selection = .empty
        let request = conversionRequest()

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .nothingSelected)
        #expect(world.log.calls == [
            .secureInputCheck,
            .waitModifiers(500),
            .axReadSelection,
        ])
        #expect(world.eventLog.events == [
            .nothingSelected,
            .failureContext(app: nil, role: nil),
        ])
    }

    @Test("П-2.10 нечего переводить, switchLayout — переключение на другую раскладку пары")
    func nothingToConvertSwitchesLayout() {
        let world = FakeWorld()
        world.reader.selection = .empty
        var settings = Settings()
        settings.whenNothingToConvert = .switchLayout
        let request = conversionRequest(settings: settings, currentLayout: russianWin.id)

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .layoutSwitched)
        #expect(world.log.calls == [
            .secureInputCheck,
            .waitModifiers(500),
            .axReadSelection,
            .select(abc.id),
        ])
        #expect(world.eventLog.events.contains(.layoutSwitched(to: abc.id)))
    }

    @Test("П-2.11 есть undo и непустое выделение — отмена слова не выполняется")
    func selectionWinsOverUndo() throws {
        let world = FakeWorld()
        world.reader.selection = .selected(text: "руддщ", editability: .editable)
        let word = try replacement("ghbdtn", in: abc)
        let request = conversionRequest(undo: word.undo(restoring: abc.id))

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .selectionConverted(to: abc.id))
        #expect(!world.log.calls.contains { call in
            if case .backspace = call { return true }
            if case .axTextBeforeCaret = call { return true }
            return false
        })
        #expect(world.log.calls == [
            .secureInputCheck,
            .waitModifiers(500),
            .axReadSelection,
        ] + typedCalls("hello") + [
            .select(abc.id),
            .axSelectBeforeCaret(5),
        ])
    }

    @Test("П-2.12 отмена во время ожидания модификаторов — skipped, дальше вызовов нет")
    func cancellationDuringModifierWaitStops() {
        let world = FakeWorld()
        let token = OperationToken()
        let synthesizer = world.synthesizer
        synthesizer.afterCall = {
            if synthesizer.waitCallCount == 1 {
                token.cancel()
            }
        }
        let request = conversionRequest(buffer: typedBuffer("ghbdtn", in: abc))

        let outcome = world.handleHotkey.run(request, token: token)

        #expect(outcome == .skipped(.cancelled))
        #expect(world.log.calls == [.secureInputCheck, .waitModifiers(500)])
        #expect(world.eventLog.events == [.skipped(.cancelled)])
    }

    @Test("П-2.13 nothingSelected + switchLayout + отмена — раскладка не переключается")
    func cancelledBeforeLayoutSwitchDoesNotSwitch() {
        let world = FakeWorld()
        var settings = Settings()
        settings.whenNothingToConvert = .switchLayout
        settings.allowUnverifiedSelection = true
        let request = conversionRequest(
            settings: settings,
            currentLayout: russianWin.id,
            frontmostBundleID: "com.example.app"
        )
        world.reader.selection = .unsupported
        world.synthesizer.copyResult = false
        let token = OperationToken()
        let synthesizer = world.synthesizer
        synthesizer.afterCall = {
            if synthesizer.copyCallCount == 1 {
                token.cancel()
            }
        }

        let outcome = world.handleHotkey.run(request, token: token)

        #expect(outcome == .nothingSelected)
        #expect(!world.log.calls.contains { call in
            if case .select = call { return true }
            return false
        })
    }

    @Test("П-2.14 nothingSelected — failureContext с программой и ролью AX")
    func nothingSelectedRecordsFailureContext() {
        let world = FakeWorld()
        world.reader.selection = .empty
        world.reader.role = "AXTextArea"
        let request = conversionRequest(frontmostBundleID: "com.example.app")

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .nothingSelected)
        #expect(world.eventLog.events == [
            .nothingSelected,
            .failureContext(app: "com.example.app", role: "AXTextArea"),
        ])
    }

    @Test("П-2.15 зажатые модификаторы — modifiersHeld, skipped, failureContext")
    func heldModifiersRecordNamesAndContext() {
        let world = FakeWorld()
        world.synthesizer.waitResult = false
        world.synthesizer.heldModifierNames = ["command", "option"]
        world.reader.role = "AXTextArea"
        let request = conversionRequest(
            buffer: typedBuffer("ghbdtn", in: abc),
            frontmostBundleID: "com.example.app"
        )

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .skipped(.modifiersHeld))
        #expect(world.eventLog.events == [
            .modifiersHeld(names: ["command", "option"]),
            .skipped(.modifiersHeld),
            .failureContext(app: "com.example.app", role: "AXTextArea"),
        ])
    }

    @Test("П-2.16 успешная замена слова — без failureContext, роль не запрашивается")
    func successDoesNotRequestRole() throws {
        let world = FakeWorld()
        world.reader.selection = .empty
        world.reader.caret = .text("ghbdtn")
        let word = try replacement("ghbdtn", in: abc)
        let request = conversionRequest(buffer: typedBuffer("ghbdtn", in: abc))

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .wordReplaced(word, isUndo: false))
        #expect(!world.eventLog.events.contains { event in
            if case .failureContext = event { return true }
            return false
        })
        #expect(world.reader.focusedRoleCallCount == 0)
    }

    @Test("П-2.17 защищённый ввод — failureContext с ролью nil, роль не запрашивается")
    func secureInputRecordsFailureContextWithoutRole() {
        let world = FakeWorld()
        world.secureInput.isActive = true
        world.reader.role = "AXTextArea"
        let request = conversionRequest(frontmostBundleID: "com.example.app")

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .skipped(.secureInput))
        #expect(world.eventLog.events == [
            .skipped(.secureInput),
            .failureContext(app: "com.example.app", role: nil),
        ])
        #expect(world.reader.focusedRoleCallCount == 0)
    }

    @Test("П-2.18 пустой буфер: причина после failureContext")
    func bufferLossIsRecordedAfterFailureContext() {
        let world = FakeWorld()
        world.reader.selection = .empty
        let loss = BufferLoss(reason: .otherLayout, repeats: 6, currentLayout: abc.id)
        let request = conversionRequest(bufferLoss: loss)

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .nothingSelected)
        #expect(world.eventLog.events == [
            .nothingSelected,
            .failureContext(app: nil, role: nil),
            .bufferLoss(loss),
        ])
    }

    @Test("П-2.19 успешный перевод выделения не пишет причину потери буфера")
    func successfulSelectionDoesNotRecordBufferLoss() {
        let world = FakeWorld()
        world.reader.selection = .selected(text: "руддщ", editability: .editable)
        let loss = BufferLoss(reason: .mouse, repeats: 1, currentLayout: abc.id)
        let request = conversionRequest(bufferLoss: loss)

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .selectionConverted(to: abc.id))
        #expect(!world.eventLog.events.contains { event in
            if case .bufferLoss = event { return true }
            return false
        })
    }

    @Test("П-2.20 защищённый ввод не пишет причину потери буфера")
    func secureInputDoesNotRecordBufferLoss() {
        let world = FakeWorld()
        world.secureInput.isActive = true
        let loss = BufferLoss(reason: .secureInput, repeats: 1, currentLayout: abc.id)
        let request = conversionRequest(bufferLoss: loss)

        let outcome = world.handleHotkey.run(request, token: OperationToken())

        #expect(outcome == .skipped(.secureInput))
        #expect(!world.eventLog.events.contains { event in
            if case .bufferLoss = event { return true }
            return false
        })
    }
}
