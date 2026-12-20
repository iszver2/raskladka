import Foundation
import RaskladkaDomain

/// Точка входа сценария по клавише исправления (FR-3.10, FR-4.14, FR-6.1, FR-6.5).
public struct HandleHotkey: Sendable {
    private let secureInput: SecureInputProbe
    private let synthesizer: KeySynthesizer
    private let reader: FocusedTextReader
    private let switcher: InputSourceSwitcher
    private let eventLog: EventLog
    private let replaceWord: ReplaceWord
    private let convertSelection: ConvertSelection

    public init(
        secureInput: SecureInputProbe,
        synthesizer: KeySynthesizer,
        reader: FocusedTextReader,
        switcher: InputSourceSwitcher,
        eventLog: EventLog,
        replaceWord: ReplaceWord,
        convertSelection: ConvertSelection
    ) {
        self.secureInput = secureInput
        self.synthesizer = synthesizer
        self.reader = reader
        self.switcher = switcher
        self.eventLog = eventLog
        self.replaceWord = replaceWord
        self.convertSelection = convertSelection
    }

    public func run(_ request: ConversionRequest, token: OperationToken) -> HotkeyOutcome {
        let outcome = perform(request, token: token)
        if outcome.isFailure {
            let role: String?
            if case .skipped(.secureInput) = outcome {
                // В поле пароля лишние запросы AX не нужны.
                role = nil
            } else {
                role = reader.focusedRole()
            }
            eventLog.record(.failureContext(app: request.frontmostBundleID, role: role))
            if let loss = request.bufferLoss, outcome != .skipped(.secureInput) {
                eventLog.record(.bufferLoss(loss))
            }
        }
        return outcome
    }

    private func perform(_ request: ConversionRequest, token: OperationToken) -> HotkeyOutcome {
        // Шаг 1.
        if token.isCancelled {
            eventLog.record(.skipped(.cancelled))
            return .skipped(.cancelled)
        }

        // Шаг 2.
        if secureInput.isSecureInputActive() {
            eventLog.record(.skipped(.secureInput))
            return .skipped(.secureInput)
        }

        // Шаг 3.
        guard let pair = request.pair else {
            eventLog.record(.skipped(.noLayoutPair))
            return .skipped(.noLayoutPair)
        }

        // Шаг 4.
        guard synthesizer.waitForModifiersReleased(timeoutMs: Timing.modifiersTimeoutMs) else {
            eventLog.record(.modifiersHeld(names: synthesizer.heldModifiers()))
            eventLog.record(.skipped(.modifiersHeld))
            return .skipped(.modifiersHeld)
        }
        if token.isCancelled {
            eventLog.record(.skipped(.cancelled))
            return .skipped(.cancelled)
        }

        // Шаг 5: кандидат на замену слова — запись отмены или перевод последнего слова.
        let candidate: WordReplacement?
        if let undo = request.undo {
            candidate = undo
        } else if let word = request.buffer.lastWord() {
            candidate = TypedWordConversion().replacement(for: word, pair: pair)
        } else {
            candidate = nil
        }

        // Шаг 6.
        var preloadedSelection: SelectionRead?
        if let candidate {
            let selection = reader.readSelection()
            if case .selected(let text, _) = selection, !text.isEmpty {
                // Реальное выделение важнее буфера и записи отмены: Backspace стёр бы его.
                preloadedSelection = selection
            } else {
                return replaceWord.run(
                    candidate,
                    isUndo: request.undo != nil,
                    settings: request.settings,
                    token: token
                )
            }
        }

        // Шаг 7.
        let outcome = convertSelection.run(
            request: request,
            pair: pair,
            token: token,
            selection: preloadedSelection
        )

        if case .nothingSelected = outcome,
           request.settings.whenNothingToConvert == .switchLayout {
            if token.isCancelled {
                return .nothingSelected
            }
            let current = request.currentLayout ?? pair.second.id
            let target = pair.other(than: current)
            if switcher.select(target.id) {
                eventLog.record(.layoutSwitched(to: target.id))
                return .layoutSwitched
            }
            return .nothingSelected
        }

        return outcome
    }
}
