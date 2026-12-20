import Foundation

/// Что известно о файле владения переназначением Caps Lock.
public enum RemapOwnershipState: Equatable, Sendable {
    /// Файла нет (или он испорчен и считается отсутствующим).
    case absent
    /// Установка начата, но ещё не подтверждена.
    case installing
    /// Установка подтверждена.
    case installed
}
