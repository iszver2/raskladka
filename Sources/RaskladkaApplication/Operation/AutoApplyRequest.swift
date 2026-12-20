import Foundation
import RaskladkaDomain

/// Запрос на выполнение автоисправления или его отмены.
public struct AutoApplyRequest: Sendable {
    public enum Action: Sendable, Equatable {
        case apply(AutoDecision)
        /// correction — уже обратная замена.
        case undoText(TextCorrection, kind: AutoKind, originalCore: String)
    }

    public let action: Action
    public let expectedBundleID: String?
    public let precededBySpaceInBuffer: Bool
    public let settings: Settings

    public init(
        action: Action,
        expectedBundleID: String?,
        precededBySpaceInBuffer: Bool,
        settings: Settings
    ) {
        self.action = action
        self.expectedBundleID = expectedBundleID
        self.precededBySpaceInBuffer = precededBySpaceInBuffer
        self.settings = settings
    }
}

// Диагностика не должна раскрывать исходный и исправленный текст.
extension AutoApplyRequest.Action: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        switch self {
        case .apply(let decision):
            switch decision {
            case .switchLayout(let replacement, _):
                return "apply(switchLayout, delete: \(replacement.deleteCount))"
            case .text(let correction, let kind, _):
                return "apply(text, delete: \(correction.deleteCount), kind: \(kind.rawValue))"
            }
        case .undoText(let correction, let kind, _):
            return "undoText(delete: \(correction.deleteCount), kind: \(kind.rawValue))"
        }
    }

    public var debugDescription: String {
        description
    }
}

extension AutoApplyRequest: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        "AutoApplyRequest(action: \(action),"
            + " expectedApp: \(expectedBundleID != nil),"
            + " precededBySpace: \(precededBySpaceInBuffer))"
    }

    public var debugDescription: String {
        description
    }
}
