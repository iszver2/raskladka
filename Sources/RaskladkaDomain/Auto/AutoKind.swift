import Foundation

/// Вид автоисправления.
public enum AutoKind: String, Sendable, CaseIterable, Codable {
    case yo
    case typo
    case layoutSwitch
}
