import Foundation

/// Что удалось узнать о тексте перед курсором через AX.
public enum CaretRead: Equatable, Sendable {
    case text(String)
    /// Есть непустое выделение: текста «перед курсором» в привычном смысле нет.
    case selectionPresent
    case unsupported
    case failed
}

extension CaretRead: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        switch self {
        case .text(let value):
            return "CaretRead.text(\(value.count))"
        case .selectionPresent:
            return "CaretRead.selectionPresent"
        case .unsupported:
            return "CaretRead.unsupported"
        case .failed:
            return "CaretRead.failed"
        }
    }

    public var debugDescription: String {
        description
    }
}
