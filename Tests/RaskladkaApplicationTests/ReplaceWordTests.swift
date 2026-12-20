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

/// Ожидаемая последовательность посимвольного удаления.
private func backspaces(_ count: Int) -> [Call] {
    Array(repeating: .backspace(1), count: count)
}

/// Ожидаемая последовательность посимвольной печати.
private func typedCalls(_ text: String) -> [Call] {
    text.map { .type(String($0)) }
}

@Suite("ReplaceWord")
struct ReplaceWordTests {
    @Test("П-3.1 порядок вызовов: сверка, раскладка, Backspace по одному, печать по одному")
    func callOrder() throws {
        let world = FakeWorld()
        world.reader.caret = .text("ghbdtn")
        let word = try replacement("ghbdtn", in: abc)

        let outcome = world.replaceWord.run(
            word,
            isUndo: false,
            settings: Settings(),
            token: OperationToken()
        )

        #expect(outcome == .wordReplaced(word, isUndo: false))
        #expect(world.log.calls == [
            .axTextBeforeCaret(6),
            .select(russianWin.id),
        ] + backspaces(6) + typedCalls("привет"))
    }

    @Test("П-3.2 буфер обмена не используется")
    func clipboardIsNotUsed() throws {
        let world = FakeWorld(initialClipboard: "старое")
        world.reader.caret = .failed
        let word = try replacement("ghbdtn", in: abc)

        _ = world.replaceWord.run(word, isUndo: false, settings: Settings(), token: OperationToken())

        #expect(!world.log.calls.contains { call in
            switch call {
            case .clipboardSnapshot, .clipboardRead, .clipboardWriteTransient, .clipboardRestore,
                 .clipboardChangeCount, .copy:
                return true
            default:
                return false
            }
        })
        #expect(world.clipboard.text == "старое")
    }

    @Test("П-3.3 другой текст перед курсором отменяет перевод")
    func mismatchedCaretAborts() throws {
        let world = FakeWorld()
        world.reader.caret = .text("ghbdtnn")
        let word = try replacement("ghbdtn", in: abc)

        let outcome = world.replaceWord.run(
            word,
            isUndo: false,
            settings: Settings(),
            token: OperationToken()
        )

        #expect(outcome == .wordAborted)
        #expect(world.log.calls == [.axTextBeforeCaret(6)])
        #expect(world.eventLog.events == [.wordAborted])
    }

    @Test(
        "П-3.4 AX не поддерживает текст перед курсором — перевод по буферу",
        arguments: [CaretRead.unsupported, CaretRead.failed]
    )
    func unavailableCaretStillConverts(_ caret: CaretRead) throws {
        let world = FakeWorld()
        world.reader.caret = caret
        let word = try replacement("ghbdtn", in: abc)

        let outcome = world.replaceWord.run(
            word,
            isUndo: false,
            settings: Settings(),
            token: OperationToken()
        )

        #expect(outcome == .wordReplaced(word, isUndo: false))
        #expect(world.log.calls == [
            .axTextBeforeCaret(6),
            .select(russianWin.id),
        ] + backspaces(6) + typedCalls("привет"))
    }

    @Test("П-3.5 сверка выключена — AX не вызывается")
    func verificationCanBeDisabled() throws {
        let world = FakeWorld()
        var settings = Settings()
        settings.verifyBeforeReplace = false
        let word = try replacement("ghbdtn", in: abc)

        let outcome = world.replaceWord.run(word, isUndo: false, settings: settings, token: OperationToken())

        #expect(outcome == .wordReplaced(word, isUndo: false))
        #expect(world.log.calls == [
            .select(russianWin.id),
        ] + backspaces(6) + typedCalls("привет"))
    }

    @Test("П-3.6 переключение раскладки выключено — select не вызывается")
    func layoutSwitchCanBeDisabled() throws {
        let world = FakeWorld()
        world.reader.caret = .failed
        var settings = Settings()
        settings.switchLayoutAfterConversion = false
        let word = try replacement("ghbdtn", in: abc)

        let outcome = world.replaceWord.run(word, isUndo: false, settings: settings, token: OperationToken())

        #expect(outcome == .wordReplaced(word, isUndo: false))
        #expect(world.log.calls == [
            .axTextBeforeCaret(6),
        ] + backspaces(6) + typedCalls("привет"))
    }

    @Test("П-3.7 неудача переключения раскладки записывается, перевод продолжается")
    func layoutSwitchFailureIsLogged() throws {
        let world = FakeWorld()
        world.reader.caret = .failed
        world.switcher.selectResult = false
        let word = try replacement("ghbdtn", in: abc)

        let outcome = world.replaceWord.run(
            word,
            isUndo: false,
            settings: Settings(),
            token: OperationToken()
        )

        #expect(outcome == .wordReplaced(word, isUndo: false))
        #expect(world.eventLog.events.contains(.layoutSwitchFailed(russianWin.id)))
        #expect(world.log.calls == [
            .axTextBeforeCaret(6),
            .select(russianWin.id),
        ] + backspaces(6) + typedCalls("привет"))
    }

    @Test("П-3.8 отмена до запуска — ни одного вызова портов")
    func cancellationBeforeChanges() throws {
        let world = FakeWorld()
        world.reader.caret = .text("ghbdtn")
        let word = try replacement("ghbdtn", in: abc)
        let token = OperationToken()
        token.cancel()

        let outcome = world.replaceWord.run(word, isUndo: false, settings: Settings(), token: token)

        #expect(outcome == .skipped(.cancelled))
        #expect(world.log.calls.isEmpty)
        #expect(world.eventLog.events == [.skipped(.cancelled)])
    }

    @Test("П-3.9 не удалось отправить первый Backspace — wordAborted, печати нет")
    func firstBackspaceFailureAborts() throws {
        let world = FakeWorld()
        world.reader.caret = .failed
        world.synthesizer.backspaceFailureCall = 1
        let word = try replacement("ghbdtn", in: abc)

        let outcome = world.replaceWord.run(
            word,
            isUndo: false,
            settings: Settings(),
            token: OperationToken()
        )

        #expect(outcome == .wordAborted)
        #expect(world.log.calls == [
            .axTextBeforeCaret(6),
            .select(russianWin.id),
            .backspace(1),
        ])
        #expect(world.eventLog.events == [.wordAborted])
    }

    @Test("П-3.10 не удалось напечатать — wordPartial")
    func typerFailureStops() throws {
        let world = FakeWorld()
        world.reader.caret = .failed
        world.synthesizer.typeFailureCall = 1
        let word = try replacement("ghbdtn", in: abc)

        let outcome = world.replaceWord.run(
            word,
            isUndo: false,
            settings: Settings(),
            token: OperationToken()
        )

        #expect(outcome == .wordPartial)
        #expect(world.log.calls == [
            .axTextBeforeCaret(6),
            .select(russianWin.id),
        ] + backspaces(6) + [.type("п")])
    }

    @Test("П-3.11 отмена возвращает исходный текст и исходную раскладку")
    func undoRestoresOriginal() throws {
        let world = FakeWorld()
        world.reader.caret = .text("привет")
        let word = try replacement("ghbdtn", in: abc)
        let undo = word.undo(restoring: abc.id)

        let outcome = world.replaceWord.run(undo, isUndo: true, settings: Settings(), token: OperationToken())

        #expect(outcome == .wordReplaced(undo, isUndo: true))
        #expect(world.log.calls == [
            .axTextBeforeCaret(6),
            .select(abc.id),
        ] + backspaces(6) + typedCalls("ghbdtn"))
    }

    @Test("П-3.12 отмена во время select — Backspace не отправлялся")
    func cancellationDuringSelectStopsBeforeDelete() throws {
        let world = FakeWorld()
        world.reader.caret = .failed
        let word = try replacement("ghbdtn", in: abc)
        let token = OperationToken()
        world.switcher.onSelect = { _ in token.cancel() }

        let outcome = world.replaceWord.run(word, isUndo: false, settings: Settings(), token: token)

        #expect(outcome == .skipped(.cancelled))
        #expect(world.log.calls == [
            .axTextBeforeCaret(6),
            .select(russianWin.id),
        ])
        #expect(!world.log.calls.contains { call in
            if case .backspace = call { return true }
            return false
        })
    }

    @Test("П-3.13 отмена после 2-го Backspace из 6 — wordPartial, ровно 2 Backspace, печати нет")
    func cancellationDuringDeletionIsPartial() throws {
        let world = FakeWorld()
        world.reader.caret = .failed
        let word = try replacement("ghbdtn", in: abc)
        let token = OperationToken()
        let synthesizer = world.synthesizer
        synthesizer.afterCall = {
            if synthesizer.backspaceCallCount == 2 {
                token.cancel()
            }
        }

        let outcome = world.replaceWord.run(word, isUndo: false, settings: Settings(), token: token)

        #expect(outcome == .wordPartial)
        #expect(world.log.calls.filter { $0 == .backspace(1) }.count == 2)
        #expect(!world.log.calls.contains { call in
            if case .type = call { return true }
            return false
        })
        #expect(world.eventLog.events == [.wordPartial])
    }

    @Test("П-3.14 отмена после 3-го напечатанного символа — wordPartial, напечатано ровно 3")
    func cancellationDuringTypingIsPartial() throws {
        let world = FakeWorld()
        world.reader.caret = .failed
        let word = try replacement("ghbdtn", in: abc)
        let token = OperationToken()
        let synthesizer = world.synthesizer
        synthesizer.afterCall = {
            if synthesizer.typeCallCount == 3 {
                token.cancel()
            }
        }

        let outcome = world.replaceWord.run(word, isUndo: false, settings: Settings(), token: token)

        #expect(outcome == .wordPartial)
        #expect(world.log.calls.filter { call in
            if case .type = call { return true }
            return false
        }.count == 3)
        #expect(world.eventLog.events == [.wordPartial])
    }

    @Test("П-3.15 textBeforeCaret вернул .selectionPresent — wordAborted")
    func selectionPresentAborts() throws {
        let world = FakeWorld()
        world.reader.caret = .selectionPresent
        let word = try replacement("ghbdtn", in: abc)

        let outcome = world.replaceWord.run(
            word,
            isUndo: false,
            settings: Settings(),
            token: OperationToken()
        )

        #expect(outcome == .wordAborted)
        #expect(world.log.calls == [.axTextBeforeCaret(6)])
        #expect(world.eventLog.events == [.wordAborted])
    }

    @Test("П-3.16 отказ третьего Backspace — wordPartial, удалено 3")
    func thirdBackspaceFailureIsPartial() throws {
        let world = FakeWorld()
        world.reader.caret = .failed
        world.synthesizer.backspaceFailureCall = 3
        let word = try replacement("ghbdtn", in: abc)

        let outcome = world.replaceWord.run(
            word,
            isUndo: false,
            settings: Settings(),
            token: OperationToken()
        )

        #expect(outcome == .wordPartial)
        #expect(world.log.calls.filter { $0 == .backspace(1) }.count == 3)
        #expect(!world.log.calls.contains { call in
            if case .type = call { return true }
            return false
        })
    }

    @Test("П-3.17 замена длиннее 300 ключей отвергается без вызовов портов")
    func tooLongReplacementAborts() throws {
        let world = FakeWorld()
        let word = try replacement(String(repeating: "g", count: 301), in: abc)
        #expect(word.deleteCount > 300)

        let outcome = world.replaceWord.run(
            word,
            isUndo: false,
            settings: Settings(),
            token: OperationToken()
        )

        #expect(outcome == .wordAborted)
        #expect(world.log.calls.isEmpty)
        #expect(world.eventLog.events == [.wordAborted])
    }
}
