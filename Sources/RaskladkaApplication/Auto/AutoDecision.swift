import Foundation
import RaskladkaDomain

/// Решение советчика: что и как исправить.
public enum AutoDecision: Sendable, Equatable {
    case switchLayout(WordReplacement, originalCore: String)
    case text(TextCorrection, kind: AutoKind, originalCore: String)

    public var kind: AutoKind {
        switch self {
        case .switchLayout:
            return .layoutSwitch
        case .text(_, let kind, _):
            return kind
        }
    }

    /// Ядро исходного слова в нижнем регистре.
    public var originalCore: String {
        switch self {
        case .switchLayout(_, let originalCore):
            return originalCore
        case .text(_, _, let originalCore):
            return originalCore
        }
    }
}

// Диагностика не должна раскрывать исходный и исправленный текст.
extension AutoDecision: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        switch self {
        case .switchLayout(let replacement, _):
            return "AutoDecision.switchLayout(keys: \(replacement.deleteCount))"
        case .text(let correction, let kind, _):
            return "AutoDecision.text(delete: \(correction.deleteCount),"
                + " insert: \(correction.insertText.count), kind: \(kind.rawValue))"
        }
    }

    public var debugDescription: String {
        description
    }
}
