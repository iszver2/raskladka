import Foundation

/// Активная программа: её идентификатор нужен для списков исключений (FR-2.7, FR-4.10).
public protocol FrontmostAppProbe: Sendable {
    func frontmostBundleID() -> String?
}
