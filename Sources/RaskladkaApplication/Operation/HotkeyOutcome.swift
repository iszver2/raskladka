import Foundation
import RaskladkaDomain

/// Чем закончилась обработка клавиши исправления.
public enum HotkeyOutcome: Equatable, Sendable {
    case skipped(SkipReason)
    case wordReplaced(WordReplacement, isUndo: Bool)
    /// Текст перед курсором не тот; ничего не менялось.
    case wordAborted
    /// Начали менять и не закончили.
    case wordPartial
    case selectionConverted(to: LayoutID)
    case selectionUnchanged
    /// Замена выделения начата и не закончена.
    case selectionPartial
    case nothingSelected
    case selectionRefused(RefuseReason)
    case layoutSwitched
    case autoSwitched(WordReplacement, originalCore: String)
    case autoTextCorrected(TextCorrection, kind: AutoKind, originalCore: String)
    case autoTextUndone(kind: AutoKind, originalCore: String)
    case autoSkipped(AutoSkipReason)
    case autoPartial

    /// Неудачный исход: нажатие не дало результата, о котором стоит молчать.
    public var isFailure: Bool {
        switch self {
        case .wordAborted, .wordPartial, .selectionPartial, .selectionUnchanged,
             .nothingSelected, .selectionRefused,
             .skipped(.modifiersHeld), .skipped(.secureInput), .skipped(.noLayoutPair):
            return true
        case .autoPartial:
            return true
        case .wordReplaced, .selectionConverted, .layoutSwitched, .skipped(.cancelled),
             .autoSwitched, .autoTextCorrected, .autoTextUndone, .autoSkipped:
            return false
        }
    }
}

extension HotkeyOutcome: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        switch self {
        case .skipped(let reason):
            return "HotkeyOutcome.skipped(\(reason))"
        case .wordReplaced(let replacement, let isUndo):
            return "HotkeyOutcome.wordReplaced(keys: \(replacement.deleteCount), isUndo: \(isUndo))"
        case .wordAborted:
            return "HotkeyOutcome.wordAborted"
        case .wordPartial:
            return "HotkeyOutcome.wordPartial"
        case .selectionConverted(let to):
            return "HotkeyOutcome.selectionConverted(to: \(to.rawValue))"
        case .selectionUnchanged:
            return "HotkeyOutcome.selectionUnchanged"
        case .selectionPartial:
            return "HotkeyOutcome.selectionPartial"
        case .nothingSelected:
            return "HotkeyOutcome.nothingSelected"
        case .selectionRefused(let reason):
            return "HotkeyOutcome.selectionRefused(\(reason))"
        case .layoutSwitched:
            return "HotkeyOutcome.layoutSwitched"
        case .autoSwitched(let replacement, _):
            return "HotkeyOutcome.autoSwitched(keys: \(replacement.deleteCount))"
        case .autoTextCorrected(let correction, let kind, _):
            return "HotkeyOutcome.autoTextCorrected(delete: \(correction.deleteCount),"
                + " kind: \(kind.rawValue))"
        case .autoTextUndone(let kind, _):
            return "HotkeyOutcome.autoTextUndone(kind: \(kind.rawValue))"
        case .autoSkipped(let reason):
            return "HotkeyOutcome.autoSkipped(\(reason))"
        case .autoPartial:
            return "HotkeyOutcome.autoPartial"
        }
    }

    public var debugDescription: String {
        description
    }
}
