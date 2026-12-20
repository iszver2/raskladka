import Foundation

/// Активен ли защищённый ввод (FR-6.1).
public protocol SecureInputProbe: Sendable {
    func isSecureInputActive() -> Bool
}
