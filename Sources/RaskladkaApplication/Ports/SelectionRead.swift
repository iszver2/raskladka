import Foundation

/// Что удалось узнать о выделении через AX.
public enum SelectionRead: Equatable, Sendable {
    case selected(text: String, editability: Editability)
    case empty
    case unsupported
    case failed
}

extension SelectionRead: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        switch self {
        case .selected(let text, let editability):
            return "SelectionRead.selected(characters: \(text.count), editability: \(editability))"
        case .empty:
            return "SelectionRead.empty"
        case .unsupported:
            return "SelectionRead.unsupported"
        case .failed:
            return "SelectionRead.failed"
        }
    }

    public var debugDescription: String {
        description
    }
}
