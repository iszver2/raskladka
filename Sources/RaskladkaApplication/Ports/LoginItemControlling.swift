import Foundation

/// Управление автозапуском программы при входе в систему (FR-7.6).
public protocol LoginItemControlling: Sendable {
    func status() -> LoginItemStatus
    /// Возвращает состояние после попытки.
    func setEnabled(_ enabled: Bool) -> LoginItemStatus
}
