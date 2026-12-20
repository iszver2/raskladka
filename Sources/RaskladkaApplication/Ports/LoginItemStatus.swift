import Foundation

/// Состояние автозапуска программы при входе в систему (FR-7.6).
public enum LoginItemStatus: Equatable, Sendable {
    case enabled
    case disabled
    /// Система ждёт подтверждения пользователя в «Объектах входа».
    case requiresApproval
    /// Узнать или изменить нельзя (программа запущена не из комплекта .app и т. п.).
    case unavailable
}
