import Foundation
import RaskladkaDomain

/// Короткий звуковой отклик на исход нажатия клавиши исправления.
public enum SoundCue: Hashable, Sendable, CaseIterable {
    case convertedToFirst   // текст переведён в первую раскладку пары
    case convertedToSecond  // текст переведён во вторую раскладку пары
    case undone             // перевод отменён повторным нажатием
    case refused            // не получилось или программа отказалась
    case nothing            // нажатие дошло, переводить нечего
    case autoCorrected      // сработало текстовое автоисправление

    /// `nil` — молчим.
    public static func cue(for outcome: HotkeyOutcome, pair: LayoutPair?) -> SoundCue? {
        switch outcome {
        case .wordReplaced(let replacement, let isUndo):
            if isUndo {
                return .undone
            }
            return converted(to: replacement.targetLayout, pair: pair)
        case .selectionConverted(let to):
            return converted(to: to, pair: pair)
        case .wordAborted, .wordPartial, .selectionPartial, .selectionUnchanged:
            return .refused
        case .selectionRefused:
            return .refused
        case .skipped(.secureInput), .skipped(.noLayoutPair):
            return .refused
        case .skipped(.modifiersHeld):
            return .refused
        case .skipped(.cancelled):
            return nil
        case .nothingSelected:
            return .nothing
        case .layoutSwitched:
            return nil
        case .autoSwitched(let replacement, _):
            return converted(to: replacement.targetLayout, pair: pair)
        case .autoTextCorrected:
            return .autoCorrected
        case .autoTextUndone:
            return .undone
        case .autoPartial:
            return .refused
        case .autoSkipped:
            return nil
        }
    }

    private static func converted(to target: LayoutID, pair: LayoutPair?) -> SoundCue {
        if let pair, target == pair.second.id {
            return .convertedToSecond
        }
        return .convertedToFirst
    }
}
