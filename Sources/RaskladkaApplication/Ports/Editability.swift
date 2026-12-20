import Foundation

/// Можно ли менять поле, в котором стоит курсор.
public enum Editability: Equatable, Sendable {
    case editable
    case readOnly
    case unknown
}
