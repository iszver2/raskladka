import Foundation
import Testing
import RaskladkaApplication
import RaskladkaDomain

private let abc = LayoutID(rawValue: "com.apple.keylayout.ABC")
private let russianWin = LayoutID(rawValue: "com.apple.keylayout.RussianWin")

@Suite("Текст журнала")
struct JournalTextTests {
    @Test("перевод слова и отмена")
    func wordReplaced() {
        #expect(
            JournalText.describe(.wordReplaced(keys: 6, to: abc, isUndo: false))
                == "Слово переведено: клавиш 6 → ABC"
        )
        #expect(
            JournalText.describe(.wordReplaced(keys: 6, to: abc, isUndo: true))
                == "Перевод отменён: клавиш 6 → ABC"
        )
    }

    @Test("варианты перевода выделения")
    func selectionConverted() {
        #expect(
            JournalText.describe(.selectionConverted(
                characters: 5,
                to: abc,
                viaClipboard: false,
                pasted: false
            )) == "Выделение переведено: символов 5 → ABC, напечатано"
        )
        #expect(
            JournalText.describe(.selectionConverted(
                characters: 5,
                to: abc,
                viaClipboard: true,
                pasted: false
            )) == "Выделение переведено: символов 5 → ABC, прочитано через буфер обмена, напечатано"
        )
        #expect(
            JournalText.describe(.selectionConverted(
                characters: 5,
                to: abc,
                viaClipboard: true,
                pasted: true
            )) == "Выделение переведено: символов 5 → ABC, прочитано через буфер обмена, вставлено из буфера"
        )
    }

    @Test("нечего переводить")
    func nothingSelected() {
        #expect(
            JournalText.describe(.nothingSelected)
                == "Нечего переводить: нет набранного слова и нет выделения"
        )
    }

    @Test("все причины отказа на выделении")
    func refusalReasons() {
        #expect(
            JournalText.describe(.selectionRefused(.disabledForApp))
                == "Отказ на выделении: для этой программы перевод выделения выключен"
        )
        #expect(
            JournalText.describe(.selectionRefused(.notEditable))
                == "Отказ на выделении: поле только для чтения"
        )
        #expect(
            JournalText.describe(.selectionRefused(.unverifiedField))
                == "Отказ на выделении: поле нельзя проверить (разрешается в настройках)"
        )
        #expect(
            JournalText.describe(.selectionRefused(.clipboardChanged))
                == "Отказ на выделении: буфер обмена изменился во время работы"
        )
        #expect(
            JournalText.describe(.selectionRefused(.clipboardUnavailable))
                == "Отказ на выделении: буфер обмена недоступен"
        )
        #expect(
            JournalText.describe(.selectionRefused(.unsafeClipboardText))
                == "Отказ на выделении: текст нельзя безопасно вернуть на место"
        )
        #expect(
            JournalText.describe(.selectionRefused(.tooLongForTyping))
                == "Отказ на выделении: текст слишком длинный"
        )
    }

    @Test("все причины пропуска")
    func skipReasons() {
        #expect(
            JournalText.describe(.skipped(.secureInput))
                == "Пропущено: поле пароля (защищённый ввод)"
        )
        #expect(
            JournalText.describe(.skipped(.noLayoutPair))
                == "Пропущено: нет пары раскладок"
        )
        #expect(
            JournalText.describe(.skipped(.modifiersHeld))
                == "Пропущено: зажата клавиша-модификатор"
        )
        #expect(
            JournalText.describe(.skipped(.cancelled))
                == "Пропущено: операция отменена"
        )
    }

    @Test("контекст неудачи и зажатые модификаторы")
    func failureContextAndModifiers() {
        #expect(
            JournalText.describe(.failureContext(app: "com.example.App", role: "AXTextArea"))
                == "    где: com.example.App, поле AXTextArea"
        )
        #expect(
            JournalText.describe(.failureContext(app: nil, role: nil))
                == "    где: программа неизвестна, поле неизвестно"
        )
        #expect(
            JournalText.describe(.modifiersHeld(names: ["Cmd", "Option"]))
                == "    зажато: Cmd, Option"
        )
        #expect(
            JournalText.describe(.modifiersHeld(names: []))
                == "    зажато: неизвестно"
        )
    }

    @Test("выброс придержанных клавиш")
    func heldInputDiscarded() {
        #expect(
            JournalText.describe(.heldInputDiscarded(count: 7))
                == "Смена программы: выброшено придержанных клавиш — 7"
        )
    }

    @Test("остальные события")
    func otherEvents() {
        #expect(
            JournalText.describe(.wordAborted)
                == "Слово не тронуто: текст перед курсором не совпал с набранным"
        )
        #expect(JournalText.describe(.wordPartial) == "Замена слова прервана на середине")
        #expect(
            JournalText.describe(.selectionUnchanged)
                == "Выделение не изменилось: в нём нечего переводить"
        )
        #expect(
            JournalText.describe(.selectionPartial)
                == "Замена выделения прервана на середине"
        )
        #expect(JournalText.describe(.layoutSwitched(to: abc)) == "Раскладка переключена → ABC")
        #expect(
            JournalText.describe(.layoutSwitchFailed(abc))
                == "Не удалось переключить раскладку → ABC"
        )
        #expect(
            JournalText.describe(.clipboardRestoreSkipped)
                == "Буфер обмена не возвращён: его успели изменить"
        )
        #expect(
            JournalText.describe(.operationTimedOut)
                == "Операция не уложилась в отведённое время"
        )
        #expect(
            JournalText.describe(.releaseTimedOut)
                == "Возврат придержанных клавиш затянулся"
        )
        #expect(
            JournalText.describe(.bufferRevisionChanged)
                == "Во время замены набрали ещё текст: память о слове сброшена"
        )
        #expect(
            JournalText.describe(.mouseTapUnavailable)
                == "Перехват мыши недоступен: щелчок не сбрасывает память о слове"
        )
        #expect(
            JournalText.describe(.tapStopTimedOut)
                == "Перехват клавиш не остановился вовремя"
        )
        #expect(
            JournalText.describe(.finalReleaseTimedOut)
                == "Последние придержанные клавиши не успели отправиться"
        )
    }

    @Test("автоисправления")
    func autoCorrections() {
        #expect(
            JournalText.describe(.autoCorrected(kind: .yo, keys: 4))
                == "Автоисправление: ёфикация, клавиш 4"
        )
        #expect(
            JournalText.describe(.autoCorrected(kind: .typo, keys: 8))
                == "Автоисправление: опечатка, клавиш 8"
        )
        #expect(
            JournalText.describe(.autoCorrected(kind: .layoutSwitch, keys: 7))
                == "Автоисправление: раскладка, клавиш 7"
        )
        #expect(
            JournalText.describe(.autoUndone(kind: .yo))
                == "Автоисправление отменено: ёфикация. Это слово больше не трогаю до перезапуска"
        )
        #expect(
            JournalText.describe(.autoUndone(kind: .typo))
                == "Автоисправление отменено: опечатка. Это слово больше не трогаю до перезапуска"
        )
        #expect(
            JournalText.describe(.autoSkipped(reason: .cancelled))
                == "Автоисправление не выполнено: операция отменена"
        )
        #expect(
            JournalText.describe(.autoSkipped(reason: .secureInput))
                == "Автоисправление не выполнено: поле пароля"
        )
        #expect(
            JournalText.describe(.autoSkipped(reason: .appChanged))
                == "Автоисправление не выполнено: программа сменилась"
        )
        #expect(
            JournalText.describe(.autoSkipped(reason: .modifiersHeld))
                == "Автоисправление не выполнено: зажата клавиша-модификатор"
        )
        #expect(
            JournalText.describe(.autoSkipped(reason: .selectionPresent))
                == "Автоисправление не выполнено: в поле есть выделение"
        )
        #expect(
            JournalText.describe(.autoSkipped(reason: .textMismatch))
                == "Автоисправление не выполнено: текст перед курсором не совпал с набранным"
        )
        #expect(
            JournalText.describe(.autoSkipped(reason: .unverified))
                == "Автоисправление не выполнено: текст перед курсором нельзя прочитать (разрешается в настройках)"
        )
        #expect(
            JournalText.describe(.autoPartial)
                == "Автоисправление прервано на середине"
        )
    }

    @Test("строка с временем UTC")
    func lineUsesTimeZone() throws {
        let utc = try #require(TimeZone(secondsFromGMT: 0))
        let entry = JournalEntry(date: Date(timeIntervalSince1970: 3723), event: .nothingSelected)

        let line = JournalText.line(for: entry, timeZone: utc)

        #expect(line.hasPrefix("01:02:03  "))
        #expect(line == "01:02:03  Нечего переводить: нет набранного слова и нет выделения")
    }

    @Test("имя раскладки без приставки и как есть")
    func layoutName() {
        #expect(JournalText.layoutName(LayoutID(rawValue: "com.apple.keylayout.ABC")) == "ABC")
        #expect(JournalText.layoutName(LayoutID(rawValue: "RussianWin")) == "RussianWin")
    }

    @Test("раскладка исправлена по ответу системы")
    func layoutCorrectedLine() {
        #expect(
            JournalText.describe(.layoutCorrected(from: abc, to: russianWin, system: abc))
                == "Раскладка исправлена по ответу системы: ABC → RussianWin"
        )
        #expect(
            JournalText.describe(.layoutCorrected(from: abc, to: russianWin, system: nil))
                == "Раскладка исправлена по ответу системы: ABC → RussianWin"
        )
    }

    @Test("буква события не совпала с раскладкой: с системной раскладкой и без")
    func layoutDoubtLine() {
        #expect(
            JournalText.describe(
                .layoutDoubt(stored: abc, symbol: russianWin, system: abc)
            )
                == "Буква события не совпала с раскладкой: помню ABC, буква от RussianWin,"
                + " система сообщает ABC"
        )
        #expect(
            JournalText.describe(
                .layoutDoubt(stored: abc, symbol: russianWin, system: nil)
            )
                == "Буква события не совпала с раскладкой: помню ABC, буква от RussianWin,"
                + " система сообщает неизвестно"
        )
    }

    @Test("потеря буфера: otherLayout, nil и разные строки для всех причин")
    func bufferLossLines() {
        #expect(
            JournalText.describe(.bufferLoss(
                BufferLoss(reason: .otherLayout, repeats: 6, currentLayout: abc)
            ))
                == "    слово не запомнено: буквы из другой раскладки, чем помнит программа,"
                + " подряд 6, раскладка ABC"
        )
        #expect(
            JournalText.describe(.bufferLoss(
                BufferLoss(reason: nil, repeats: 0, currentLayout: abc)
            ))
                == "    слово не запомнено: причина сброса не записана, подряд 0, раскладка ABC"
        )

        let reasons: [BufferResetReason?] = [nil] + BufferResetReason.allCases.map(Optional.some)
        let lines = Set(reasons.map { reason in
            JournalText.describe(.bufferLoss(
                BufferLoss(reason: reason, repeats: 1, currentLayout: abc)
            ))
        })
        #expect(lines.count == reasons.count)
    }
}
