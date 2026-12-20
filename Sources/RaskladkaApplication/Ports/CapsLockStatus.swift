import Foundation

/// Состояние переназначения Caps Lock и чьё оно.
public enum CapsLockStatus: Equatable, Sendable {
    case notInstalled
    case installedByUs
    case installedByOther
    case conflict(existingDst: UInt64)
    case unknown
}
