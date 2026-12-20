import Foundation
import RaskladkaDomain

/// Наблюдаемое состояние службы для интерфейса и журнала.
public struct ServiceSnapshot: Sendable, Equatable {
    /// Растёт при каждом изменении снимка. Потребитель отбрасывает снимок
    /// с номером меньше уже показанного: уведомления могут прийти не по порядку.
    public let revision: UInt64
    public let state: ServiceState
    public let capsLock: CapsLockStatus
    /// Последнее снятие Caps Lock не удалось: запись могла остаться.
    public let capsLockRemoveFailed: Bool
    public let pair: LayoutPair?
    public let settingsIssues: [SettingsIssue]

    public init(
        revision: UInt64,
        state: ServiceState,
        capsLock: CapsLockStatus,
        capsLockRemoveFailed: Bool,
        pair: LayoutPair?,
        settingsIssues: [SettingsIssue]
    ) {
        self.revision = revision
        self.state = state
        self.capsLock = capsLock
        self.capsLockRemoveFailed = capsLockRemoveFailed
        self.pair = pair
        self.settingsIssues = settingsIssues
    }
}
