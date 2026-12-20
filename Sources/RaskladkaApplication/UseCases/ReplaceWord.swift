import Foundation
import RaskladkaDomain

/// Перевод последнего слова и его точная отмена (FR-3.4…FR-3.7, FR-3.9).
public struct ReplaceWord: Sendable {
    /// Предел длины замены: вместе с ожиданиями и печатью операция должна
    /// укладываться в бюджет до сторожа.
    private static let maxReplacementKeys = 300

    private let reader: FocusedTextReader
    private let switcher: InputSourceSwitcher
    private let synthesizer: KeySynthesizer
    private let eventLog: EventLog

    public init(
        reader: FocusedTextReader,
        switcher: InputSourceSwitcher,
        synthesizer: KeySynthesizer,
        eventLog: EventLog
    ) {
        self.reader = reader
        self.switcher = switcher
        self.synthesizer = synthesizer
        self.eventLog = eventLog
    }

    public func run(
        _ replacement: WordReplacement,
        isUndo: Bool,
        settings: Settings,
        token: OperationToken
    ) -> HotkeyOutcome {
        // Шаг 1: отменённая операция не трогает порты вообще.
        if token.isCancelled {
            eventLog.record(.skipped(.cancelled))
            return .skipped(.cancelled)
        }

        // Слишком длинная замена не укладывается в бюджет операции: отказ до
        // первого удаления, пока экран ещё цел.
        if replacement.deleteCount > Self.maxReplacementKeys {
            eventLog.record(.wordAborted)
            return .wordAborted
        }

        // Шаг 2: сверка текста перед курсором, где AX её поддерживает.
        if settings.verifyBeforeReplace {
            switch reader.textBeforeCaret(length: replacement.deleteCount) {
            case .text(let before) where before != replacement.expectedText:
                eventLog.record(.wordAborted)
                return .wordAborted
            case .selectionPresent:
                // Выделение важнее буфера: Backspace стёр бы его.
                eventLog.record(.wordAborted)
                return .wordAborted
            case .text, .unsupported, .failed:
                break
            }
        }

        // Шаг 3.
        if token.isCancelled {
            eventLog.record(.skipped(.cancelled))
            return .skipped(.cancelled)
        }

        // Шаг 4: переключение раскладки — единственный шаг, который может ждать главный поток.
        if settings.switchLayoutAfterConversion {
            if !switcher.select(replacement.targetLayout) {
                eventLog.record(.layoutSwitchFailed(replacement.targetLayout))
            }
        }

        // Шаг 5.
        if token.isCancelled {
            eventLog.record(.skipped(.cancelled))
            return .skipped(.cancelled)
        }

        // Шаг 6: удаление по одному символу с проверкой отмены перед каждым.
        for index in 0..<replacement.deleteCount {
            if token.isCancelled {
                if index == 0 {
                    eventLog.record(.skipped(.cancelled))
                    return .skipped(.cancelled)
                }
                eventLog.record(.wordPartial)
                return .wordPartial
            }
            if !synthesizer.pressBackspace(times: 1) {
                if index == 0 {
                    eventLog.record(.wordAborted)
                    return .wordAborted
                }
                eventLog.record(.wordPartial)
                return .wordPartial
            }
        }

        // Шаг 7: печать по одному Character, тоже с проверкой отмены перед каждым.
        for character in replacement.insertText {
            if token.isCancelled {
                eventLog.record(.wordPartial)
                return .wordPartial
            }
            if !synthesizer.type(String(character)) {
                eventLog.record(.wordPartial)
                return .wordPartial
            }
        }

        // Шаг 8.
        eventLog.record(
            .wordReplaced(
                keys: replacement.deleteCount,
                to: replacement.targetLayout,
                isUndo: isUndo
            )
        )
        return .wordReplaced(replacement, isUndo: isUndo)
    }
}
