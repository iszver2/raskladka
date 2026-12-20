import Foundation
import RaskladkaDomain

/// Перевод выделенного текста (FR-4.1…FR-4.14).
public struct ConvertSelection: Sendable {
    private let reader: FocusedTextReader
    private let clipboard: ClipboardGateway
    private let synthesizer: KeySynthesizer
    private let switcher: InputSourceSwitcher
    private let sleeper: Sleeper
    private let clock: Clock
    private let eventLog: EventLog

    public init(
        reader: FocusedTextReader,
        clipboard: ClipboardGateway,
        synthesizer: KeySynthesizer,
        switcher: InputSourceSwitcher,
        sleeper: Sleeper,
        clock: Clock,
        eventLog: EventLog
    ) {
        self.reader = reader
        self.clipboard = clipboard
        self.synthesizer = synthesizer
        self.switcher = switcher
        self.sleeper = sleeper
        self.clock = clock
        self.eventLog = eventLog
    }

    /// `selection` — уже прочитанное выделение (если вызывающий прочитал его раньше),
    /// чтобы не спрашивать AX дважды.
    public func run(
        request: ConversionRequest,
        pair: LayoutPair,
        token: OperationToken,
        selection: SelectionRead? = nil
    ) -> HotkeyOutcome {
        let settings = request.settings

        // Шаг 1.
        if token.isCancelled {
            eventLog.record(.skipped(.cancelled))
            return .skipped(.cancelled)
        }
        if let bundleID = request.frontmostBundleID,
           settings.selectionDisabledBundleIDs.contains(bundleID) {
            eventLog.record(.selectionRefused(.disabledForApp))
            return .selectionRefused(.disabledForApp)
        }

        var snapshot: ClipboardSnapshot?
        var owned: Int?
        var viaAX = false
        let text: String
        var editability: Editability

        // Шаг 2.
        let read = selection ?? reader.readSelection()
        if token.isCancelled {
            eventLog.record(.skipped(.cancelled))
            return .skipped(.cancelled)
        }

        switch read {
        case .selected(let selectedText, let selectedEditability):
            switch selectedEditability {
            case .readOnly:
                eventLog.record(.selectionRefused(.notEditable))
                return .selectionRefused(.notEditable)
            case .editable:
                text = selectedText
                editability = .editable
                viaAX = true
            case .unknown:
                guard settings.allowUnverifiedSelection else {
                    eventLog.record(.selectionRefused(.unverifiedField))
                    return .selectionRefused(.unverifiedField)
                }
                text = selectedText
                editability = .unknown
                viaAX = true
            }

        case .empty:
            // Cmd+C не отправляем.
            eventLog.record(.nothingSelected)
            return .nothingSelected

        case .unsupported, .failed:
            // Запасной путь через буфер обмена — только по явному разрешению
            // и когда известна программа-адресат.
            guard settings.allowUnverifiedSelection, request.frontmostBundleID != nil else {
                eventLog.record(.selectionRefused(.unverifiedField))
                return .selectionRefused(.unverifiedField)
            }

            // Шаг 3.1.
            guard let initialSnapshot = clipboard.snapshot() else {
                eventLog.record(.selectionRefused(.clipboardUnavailable))
                return .selectionRefused(.clipboardUnavailable)
            }
            snapshot = initialSnapshot
            let initialCount = initialSnapshot.changeCount

            // Шаг 3.2.
            if token.isCancelled {
                eventLog.record(.skipped(.cancelled))
                return .skipped(.cancelled)
            }
            // С момента снимка буфер мог измениться: тогда первое изменение после
            // Cmd+C уже нельзя будет отличить от чужого.
            if clipboard.changeCount != initialCount {
                eventLog.record(.selectionRefused(.clipboardChanged))
                return .selectionRefused(.clipboardChanged)
            }
            guard synthesizer.pressCopy() else {
                eventLog.record(.nothingSelected)
                return .nothingSelected
            }

            // Шаг 3.3: абсолютный срок по монотонным часам, одно чтение счётчика на итерацию.
            // Сначала отмена и срок, потом счётчик: изменение, замеченное после срока,
            // не принимается за результат нашего Cmd+C.
            let deadline = clock.nowMs() + UInt64(Timing.clipboardPollLimitMs)
            var changedCount: Int?
            while true {
                if token.isCancelled {
                    eventLog.record(.skipped(.cancelled))
                    return .skipped(.cancelled)
                }
                if clock.nowMs() >= deadline {
                    // Буфер обмена мы не меняли — возвращать нечего.
                    eventLog.record(.nothingSelected)
                    return .nothingSelected
                }
                let current = clipboard.changeCount
                if current != initialCount {
                    changedCount = current
                    break
                }
                sleeper.sleep(milliseconds: Timing.clipboardPollStepMs)
            }
            guard let copiedCount = changedCount else {
                eventLog.record(.nothingSelected)
                return .nothingSelected
            }

            // Шаг 3.4.
            owned = copiedCount
            let copied = clipboard.readString()
            if clipboard.changeCount != copiedCount {
                // Там уже чужое, более новое содержимое: не трогаем и не возвращаем снимок.
                eventLog.record(.selectionRefused(.clipboardChanged))
                return .selectionRefused(.clipboardChanged)
            }

            // Шаг 3.5.
            guard let copied, !copied.isEmpty, TypingSafety.isSingleLine(copied) else {
                restoreOwned(snapshot, owned)
                eventLog.record(.selectionRefused(.unsafeClipboardText))
                return .selectionRefused(.unsafeClipboardText)
            }
            text = copied
            // Шаг 3.6.
            editability = .unknown
        }

        // Шаг 4.
        let source = SourceLayoutDetector().detect(
            text: text,
            pair: pair,
            current: request.currentLayout
        )
        let target = pair.other(than: source.id)
        let result = TextConverter().convert(text, from: source, to: target)

        if result == text {
            restoreOwned(snapshot, owned)
            eventLog.record(.selectionUnchanged)
            return .selectionUnchanged
        }

        // Шаг 5.
        if token.isCancelled {
            restoreOwned(snapshot, owned)
            eventLog.record(.skipped(.cancelled))
            return .skipped(.cancelled)
        }

        // Шаг 6.
        var pasted = false
        if TypingSafety.isDirectlyTypable(result, limit: settings.directTypingLimit) {
            var typedAny = false
            for character in result {
                if token.isCancelled {
                    restoreOwned(snapshot, owned)
                    return finishPartialOrCancelled(typedAny: typedAny)
                }
                if !synthesizer.type(String(character)) {
                    restoreOwned(snapshot, owned)
                    return finishTypingFailed(typedAny: typedAny)
                }
                typedAny = true
            }
        } else {
            // Вставка — только в подтверждённо редактируемое поле.
            guard editability == .editable else {
                restoreOwned(snapshot, owned)
                eventLog.record(.selectionRefused(.tooLongForTyping))
                return .selectionRefused(.tooLongForTyping)
            }

            // Шаг 6.1.
            if snapshot == nil {
                guard let currentSnapshot = clipboard.snapshot() else {
                    eventLog.record(.selectionRefused(.clipboardUnavailable))
                    return .selectionRefused(.clipboardUnavailable)
                }
                snapshot = currentSnapshot
            }
            guard let snapshot else {
                eventLog.record(.selectionRefused(.clipboardUnavailable))
                return .selectionRefused(.clipboardUnavailable)
            }
            let expected = owned ?? snapshot.changeCount

            // Отмена после снимка, до записи: буфер обмена ещё не меняли.
            if token.isCancelled {
                eventLog.record(.skipped(.cancelled))
                return .skipped(.cancelled)
            }

            // Шаг 6.2.
            switch clipboard.writeTransient(result, ifChangeCountIs: expected) {
            case .conflict:
                // Ничего не меняли: не трогаем чужое содержимое и не возвращаем снимок.
                eventLog.record(.selectionRefused(.clipboardChanged))
                return .selectionRefused(.clipboardChanged)

            case .failed(let currentCount):
                // Счётчик совпал с ожидаемым — буфер не менялся, восстанавливать
                // нечего и незачем разрушать его очисткой. Иначе по счётчику
                // собственного изменения возвращаем снимок.
                if currentCount != expected {
                    if !clipboard.restore(snapshot, ifChangeCountIs: currentCount) {
                        eventLog.record(.clipboardRestoreSkipped)
                    }
                }
                eventLog.record(.selectionRefused(.clipboardUnavailable))
                return .selectionRefused(.clipboardUnavailable)

            case .written(let writtenCount):
                owned = writtenCount

                // Шаг 6.3.
                if token.isCancelled {
                    restoreOwned(snapshot, owned)
                    eventLog.record(.skipped(.cancelled))
                    return .skipped(.cancelled)
                }
                if clipboard.changeCount != writtenCount {
                    eventLog.record(.selectionRefused(.clipboardChanged))
                    return .selectionRefused(.clipboardChanged)
                }
                // Отмена во время чтения счётчика: до Cmd+V дело не доходит.
                if token.isCancelled {
                    restoreOwned(snapshot, owned)
                    eventLog.record(.skipped(.cancelled))
                    return .skipped(.cancelled)
                }

                // Шаг 6.4.
                guard synthesizer.pressPaste() else {
                    restoreOwned(snapshot, owned)
                    eventLog.record(.selectionUnchanged)
                    return .selectionUnchanged
                }
                pasted = true

                // Шаг 6.5.
                sleeper.sleep(milliseconds: Timing.pastePauseMs)
                restoreOwned(snapshot, owned)
            }
        }

        // Шаг 7: если копировали, а вставки не было — вернуть снимок.
        if !pasted {
            restoreOwned(snapshot, owned)
        }

        // Шаг 8: текст уже изменён — отмена не даёт откатить его, но останавливает шаги 9–10.
        if token.isCancelled {
            eventLog.record(
                .selectionConverted(
                    characters: result.count,
                    to: target.id,
                    viaClipboard: !viaAX,
                    pasted: pasted
                )
            )
            return .selectionConverted(to: target.id)
        }

        // Шаг 9.
        if settings.switchLayoutAfterConversion {
            if !switcher.select(target.id) {
                eventLog.record(.layoutSwitchFailed(target.id))
            }
        }

        // Отмена во время переключения раскладки: текст уже заменён, но выделение
        // после ожидания главного потока менять нельзя — поле уже может быть другим.
        if token.isCancelled {
            eventLog.record(
                .selectionConverted(
                    characters: result.count,
                    to: target.id,
                    viaClipboard: !viaAX,
                    pasted: pasted
                )
            )
            return .selectionConverted(to: target.id)
        }

        // Шаг 10.
        if viaAX, settings.keepSelection, TypingSafety.isSingleLine(result) {
            _ = reader.selectBeforeCaret(length: result.count)
        }

        // Шаг 11.
        eventLog.record(
            .selectionConverted(
                characters: result.count,
                to: target.id,
                viaClipboard: !viaAX,
                pasted: pasted
            )
        )
        return .selectionConverted(to: target.id)
    }

    /// Отмена во время прямой печати: ничего не напечатано — «отменено», иначе — «начали».
    private func finishPartialOrCancelled(typedAny: Bool) -> HotkeyOutcome {
        if typedAny {
            eventLog.record(.selectionPartial)
            return .selectionPartial
        }
        eventLog.record(.skipped(.cancelled))
        return .skipped(.cancelled)
    }

    /// Отказ прямой печати: ничего не напечатано — «не изменилось», иначе — «начали».
    private func finishTypingFailed(typedAny: Bool) -> HotkeyOutcome {
        if typedAny {
            eventLog.record(.selectionPartial)
            return .selectionPartial
        }
        eventLog.record(.selectionUnchanged)
        return .selectionUnchanged
    }

    /// Возврат снимка, только когда известны и снимок, и счётчик, при котором он наш.
    private func restoreOwned(_ snapshot: ClipboardSnapshot?, _ owned: Int?) {
        guard let snapshot, let owned else { return }
        if !clipboard.restore(snapshot, ifChangeCountIs: owned) {
            eventLog.record(.clipboardRestoreSkipped)
        }
    }
}
