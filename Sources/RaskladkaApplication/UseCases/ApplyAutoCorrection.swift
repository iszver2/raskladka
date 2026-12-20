import Foundation
import RaskladkaDomain

extension ApplyAutoCorrection: AutoApplying {}

/// Безопасное выполнение автоисправления и его отмены (п. 1.4 проекта).
public struct ApplyAutoCorrection: Sendable {
    public enum VerifyResult: Equatable, Sendable {
        case matched
        case mismatch
        case selection
        case unavailable
    }

    private let secureInput: SecureInputProbe
    private let frontmost: FrontmostAppProbe
    private let synthesizer: KeySynthesizer
    private let reader: FocusedTextReader
    private let switcher: InputSourceSwitcher
    private let eventLog: EventLog
    private let pointer: PointerObservationProbe

    public init(
        secureInput: SecureInputProbe,
        frontmost: FrontmostAppProbe,
        synthesizer: KeySynthesizer,
        reader: FocusedTextReader,
        switcher: InputSourceSwitcher,
        eventLog: EventLog,
        pointer: PointerObservationProbe
    ) {
        self.secureInput = secureInput
        self.frontmost = frontmost
        self.synthesizer = synthesizer
        self.reader = reader
        self.switcher = switcher
        self.eventLog = eventLog
        self.pointer = pointer
    }

    public func run(_ request: AutoApplyRequest, token: OperationToken) -> HotkeyOutcome {
        // Шаг 1.
        if token.isCancelled {
            return skip(.cancelled)
        }

        // Шаг 2.
        if secureInput.isSecureInputActive() {
            return skip(.secureInput)
        }

        // Шаг 3.
        if frontmost.frontmostBundleID() != request.expectedBundleID {
            return skip(.appChanged)
        }

        // Шаг 4.
        if case .undoText = request.action {
            guard synthesizer.waitForModifiersReleased(timeoutMs: Timing.modifiersTimeoutMs) else {
                return skip(.modifiersHeld)
            }
            if token.isCancelled {
                return skip(.cancelled)
            }
        } else if !synthesizer.heldModifiers().isEmpty {
            return skip(.modifiersHeld)
        }

        let expectedText: String
        let insertText: String
        let targetLayout: LayoutID?
        let isTextAction: Bool
        switch request.action {
        case .apply(.switchLayout(let replacement, _)):
            expectedText = replacement.expectedText
            insertText = replacement.insertText
            targetLayout = replacement.targetLayout
            isTextAction = false
        case .apply(.text(let correction, _, _)):
            expectedText = correction.expectedText
            insertText = correction.insertText
            targetLayout = nil
            isTextAction = true
        case .undoText(let correction, _, _):
            expectedText = correction.expectedText
            insertText = correction.insertText
            targetLayout = nil
            isTextAction = true
        }

        // Шаг 5: сверка текста перед курсором.
        let read = reader.textBeforeCaret(length: expectedText.count + 1)
        var needsPointerRecheck = false
        switch Self.verify(read: read, expected: expectedText) {
        case .matched:
            break
        case .mismatch:
            return skip(.textMismatch)
        case .selection:
            return skip(.selectionPresent)
        case .unavailable:
            if !request.settings.autoAllowUnverified {
                return skip(.unverified)
            }
            if isTextAction && !request.precededBySpaceInBuffer {
                return skip(.unverified)
            }
            guard pointer.isPointerObserved() else {
                return skip(.unverified)
            }
            if case .selected(let text, _) = reader.readSelection(), !text.isEmpty {
                return skip(.selectionPresent)
            }
            needsPointerRecheck = true
        }

        // Шаг 6.
        if token.isCancelled {
            return skip(.cancelled)
        }
        if needsPointerRecheck && !pointer.isPointerObserved() {
            return skip(.unverified)
        }

        if let targetLayout, !switcher.select(targetLayout) {
            eventLog.record(.layoutSwitchFailed(targetLayout))
        }

        let deleteCount = expectedText.count
        for index in 0..<deleteCount {
            if token.isCancelled {
                if index == 0 {
                    return skip(.cancelled)
                }
                eventLog.record(.autoPartial)
                return .autoPartial
            }
            if !synthesizer.pressBackspace(times: 1) {
                if index == 0 {
                    return skip(.cancelled)
                }
                eventLog.record(.autoPartial)
                return .autoPartial
            }
        }

        for character in insertText {
            if token.isCancelled {
                eventLog.record(.autoPartial)
                return .autoPartial
            }
            if !synthesizer.type(String(character)) {
                eventLog.record(.autoPartial)
                return .autoPartial
            }
        }

        switch request.action {
        case .apply(.switchLayout(let replacement, let originalCore)):
            eventLog.record(.autoCorrected(kind: .layoutSwitch, keys: deleteCount))
            return .autoSwitched(replacement, originalCore: originalCore)
        case .apply(.text(let correction, let kind, let originalCore)):
            eventLog.record(.autoCorrected(kind: kind, keys: deleteCount))
            return .autoTextCorrected(correction, kind: kind, originalCore: originalCore)
        case .undoText(_, let kind, let originalCore):
            eventLog.record(.autoUndone(kind: kind))
            return .autoTextUndone(kind: kind, originalCore: originalCore)
        }
    }

    /// Чистая проверка прочитанного текста перед курсором.
    public static func verify(read: CaretRead, expected: String) -> VerifyResult {
        switch read {
        case .selectionPresent:
            return .selection
        case .unsupported, .failed:
            return .unavailable
        case .text(let text):
            let expectedCharacters = Array(expected)
            let textCharacters = Array(text)
            guard textCharacters.count >= expectedCharacters.count else {
                return .mismatch
            }
            let tailStart = textCharacters.count - expectedCharacters.count
            guard Array(textCharacters[tailStart...]) == expectedCharacters else {
                return .mismatch
            }
            if textCharacters.count > expectedCharacters.count {
                let before = textCharacters[tailStart - 1]
                guard before.isWhitespace || before.isNewline else {
                    return .mismatch
                }
            }
            return .matched
        }
    }

    private func skip(_ reason: AutoSkipReason) -> HotkeyOutcome {
        eventLog.record(.autoSkipped(reason: reason))
        switch reason {
        case .cancelled:
            break
        case .secureInput:
            eventLog.record(.failureContext(app: frontmost.frontmostBundleID(), role: nil))
        case .appChanged, .modifiersHeld, .selectionPresent, .textMismatch, .unverified:
            eventLog.record(
                .failureContext(app: frontmost.frontmostBundleID(), role: reader.focusedRole())
            )
        }
        return .autoSkipped(reason)
    }
}

/// Короткое имя результата сверки для вызывающих и тестов.
public typealias VerifyResult = ApplyAutoCorrection.VerifyResult
