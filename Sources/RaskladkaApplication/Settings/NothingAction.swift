import Foundation

/// Что делать, если исправлять нечего (FR-4.14).
public enum NothingAction: String, Codable, Sendable {
    case doNothing
    case switchLayout
}
