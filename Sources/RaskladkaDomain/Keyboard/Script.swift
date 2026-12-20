import Foundation

/// Письменность, к которой относится раскладка.
public enum Script: Equatable, Sendable {
    case latin
    case cyrillic
    case other
}
