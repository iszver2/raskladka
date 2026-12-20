import Foundation

/// Возврат нажатий, задержанных перехватом на время операции.
public protocol HeldInputReleaser: Sendable {
    /// Попросить вернуть задержанные нажатия. Вызов не блокируется.
    func requestRelease()
}
