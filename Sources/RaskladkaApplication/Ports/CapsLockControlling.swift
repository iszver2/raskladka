import Foundation

/// Переназначение Caps Lock → F18 (FR-1.3, FR-5.5).
public protocol CapsLockControlling: Sendable {
    func status() -> CapsLockStatus
    /// Итоговое состояние после попытки установки.
    func install() -> CapsLockStatus
    /// `false` — снять не удалось, запись могла остаться.
    func uninstall() -> Bool
}
