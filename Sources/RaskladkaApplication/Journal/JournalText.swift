import Foundation
import RaskladkaDomain

/// Понятные русские строки журнала; пользовательского текста здесь нет.
public enum JournalText {
    public static func describe(_ event: LogEvent) -> String {
        switch event {
        case .wordReplaced(let keys, let to, let isUndo):
            let prefix = isUndo ? "Перевод отменён" : "Слово переведено"
            return "\(prefix): клавиш \(keys) → \(layoutName(to))"
        case .wordAborted:
            return "Слово не тронуто: текст перед курсором не совпал с набранным"
        case .wordPartial:
            return "Замена слова прервана на середине"
        case .selectionConverted(let characters, let to, let viaClipboard, let pasted):
            var text = "Выделение переведено: символов \(characters) → \(layoutName(to))"
            if viaClipboard {
                text += ", прочитано через буфер обмена"
            }
            text += pasted ? ", вставлено из буфера" : ", напечатано"
            return text
        case .selectionUnchanged:
            return "Выделение не изменилось: в нём нечего переводить"
        case .selectionPartial:
            return "Замена выделения прервана на середине"
        case .selectionRefused(let reason):
            return "Отказ на выделении: \(describe(reason))"
        case .nothingSelected:
            return "Нечего переводить: нет набранного слова и нет выделения"
        case .skipped(let reason):
            return "Пропущено: \(describe(reason))"
        case .layoutSwitched(let to):
            return "Раскладка переключена → \(layoutName(to))"
        case .layoutSwitchFailed(let id):
            return "Не удалось переключить раскладку → \(layoutName(id))"
        case .layoutCorrected(let from, let to, _):
            return "Раскладка исправлена по ответу системы: \(layoutName(from)) → \(layoutName(to))"
        case .layoutDoubt(let stored, let symbol, let system):
            let systemName = system.map(layoutName) ?? "неизвестно"
            return "Буква события не совпала с раскладкой: помню \(layoutName(stored)),"
                + " буква от \(layoutName(symbol)), система сообщает \(systemName)"
        case .clipboardRestoreSkipped:
            return "Буфер обмена не возвращён: его успели изменить"
        case .operationTimedOut:
            return "Операция не уложилась в отведённое время"
        case .releaseTimedOut:
            return "Возврат придержанных клавиш затянулся"
        case .bufferRevisionChanged:
            return "Во время замены набрали ещё текст: память о слове сброшена"
        case .heldInputDiscarded(let count):
            return "Смена программы: выброшено придержанных клавиш — \(count)"
        case .mouseTapUnavailable:
            return "Перехват мыши недоступен: щелчок не сбрасывает память о слове"
        case .tapStopTimedOut:
            return "Перехват клавиш не остановился вовремя"
        case .finalReleaseTimedOut:
            return "Последние придержанные клавиши не успели отправиться"
        case .failureContext(let app, let role):
            let appName = app ?? "программа неизвестна"
            let roleName = role ?? "неизвестно"
            return "    где: \(appName), поле \(roleName)"
        case .modifiersHeld(let names):
            let list = names.isEmpty ? "неизвестно" : names.joined(separator: ", ")
            return "    зажато: \(list)"
        case .autoCorrected(let kind, let keys):
            return "Автоисправление: \(autoKindName(kind)), клавиш \(keys)"
        case .autoUndone(let kind):
            return "Автоисправление отменено: \(autoKindName(kind))."
                + " Это слово больше не трогаю до перезапуска"
        case .autoSkipped(let reason):
            return "Автоисправление не выполнено: \(autoSkipReasonName(reason))"
        case .autoPartial:
            return "Автоисправление прервано на середине"
        case .bufferLoss(let loss):
            let layout = loss.currentLayout.map(layoutName) ?? "неизвестна"
            return "    слово не запомнено: \(resetReasonName(loss.reason)),"
                + " подряд \(loss.repeats), раскладка \(layout)"
        }
    }

    public static func line(for entry: JournalEntry, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm:ss"
        return "\(formatter.string(from: entry.date))  \(describe(entry.event))"
    }

    public static func layoutName(_ id: LayoutID) -> String {
        let prefix = "com.apple.keylayout."
        if id.rawValue.hasPrefix(prefix) {
            return String(id.rawValue.dropFirst(prefix.count))
        }
        return id.rawValue
    }

    private static func describe(_ reason: RefuseReason) -> String {
        switch reason {
        case .disabledForApp:
            return "для этой программы перевод выделения выключен"
        case .notEditable:
            return "поле только для чтения"
        case .unverifiedField:
            return "поле нельзя проверить (разрешается в настройках)"
        case .clipboardChanged:
            return "буфер обмена изменился во время работы"
        case .clipboardUnavailable:
            return "буфер обмена недоступен"
        case .unsafeClipboardText:
            return "текст нельзя безопасно вернуть на место"
        case .tooLongForTyping:
            return "текст слишком длинный"
        }
    }

    private static func describe(_ reason: SkipReason) -> String {
        switch reason {
        case .secureInput:
            return "поле пароля (защищённый ввод)"
        case .noLayoutPair:
            return "нет пары раскладок"
        case .modifiersHeld:
            return "зажата клавиша-модификатор"
        case .cancelled:
            return "операция отменена"
        }
    }

    private static func resetReasonName(_ reason: BufferResetReason?) -> String {
        switch reason {
        case .shortcut:
            return "сочетание с Cmd или Ctrl"
        case .navigation:
            return "клавиша перемещения"
        case .deadKey:
            return "составной символ"
        case .unusualSpace:
            return "необычный пробел"
        case .otherLayout:
            return "буквы из другой раскладки, чем помнит программа"
        case .unknownText:
            return "буквы не из известных раскладок"
        case .mergedCharacters:
            return "символы слились"
        case .mouse:
            return "щелчок мыши"
        case .appChanged:
            return "сменилась программа"
        case .secureInput:
            return "защищённый ввод"
        case .observationInterrupted:
            return "прервано наблюдение за клавишами"
        case .service:
            return "служебный сброс"
        case nil:
            return "причина сброса не записана"
        }
    }

    private static func autoKindName(_ kind: AutoKind) -> String {
        switch kind {
        case .yo:
            return "ёфикация"
        case .typo:
            return "опечатка"
        case .layoutSwitch:
            return "раскладка"
        }
    }

    private static func autoSkipReasonName(_ reason: AutoSkipReason) -> String {
        switch reason {
        case .cancelled:
            return "операция отменена"
        case .secureInput:
            return "поле пароля"
        case .appChanged:
            return "программа сменилась"
        case .modifiersHeld:
            return "зажата клавиша-модификатор"
        case .selectionPresent:
            return "в поле есть выделение"
        case .textMismatch:
            return "текст перед курсором не совпал с набранным"
        case .unverified:
            return "текст перед курсором нельзя прочитать (разрешается в настройках)"
        }
    }
}
