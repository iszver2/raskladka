import Foundation

/// Состояние службы: что должно быть включено (FR-7.1).
public enum ServiceState: Equatable, Sendable {
    case paused
    case waitingForPermission
    case noLayoutPair
    /// Перехват не создаётся или система отключала его слишком часто.
    case degraded
    case running

    /// Приоритет состояний — сверху вниз, как в таблице архитектуры.
    public static func resolve(_ inputs: ServiceInputs) -> ServicePlan {
        if !inputs.enabled {
            return ServicePlan.off(.paused)
        }
        if !inputs.hasAccessibilityPermission {
            return ServicePlan.off(.waitingForPermission)
        }
        if !inputs.hasLayoutPair {
            return ServicePlan.off(.noLayoutPair)
        }
        if !inputs.tapHealthy {
            return ServicePlan.off(.degraded)
        }
        return ServicePlan(
            state: .running,
            tapEnabled: true,
            capsLockRemapped: inputs.captureCapsLock && !inputs.capsLockConflict
        )
    }
}

/// Что известно о системе и настройках на момент решения.
public struct ServiceInputs: Sendable {
    public let enabled: Bool
    public let hasAccessibilityPermission: Bool
    public let hasLayoutPair: Bool
    /// Перехват создаётся и не отключался системой слишком часто.
    public let tapHealthy: Bool
    public let captureCapsLock: Bool
    public let capsLockConflict: Bool

    public init(
        enabled: Bool,
        hasAccessibilityPermission: Bool,
        hasLayoutPair: Bool,
        tapHealthy: Bool,
        captureCapsLock: Bool,
        capsLockConflict: Bool
    ) {
        self.enabled = enabled
        self.hasAccessibilityPermission = hasAccessibilityPermission
        self.hasLayoutPair = hasLayoutPair
        self.tapHealthy = tapHealthy
        self.captureCapsLock = captureCapsLock
        self.capsLockConflict = capsLockConflict
    }
}

/// Что включить, чтобы система пришла в выбранное состояние.
public struct ServicePlan: Equatable, Sendable {
    public let state: ServiceState
    public let tapEnabled: Bool
    public let capsLockRemapped: Bool

    public init(
        state: ServiceState,
        tapEnabled: Bool,
        capsLockRemapped: Bool
    ) {
        self.state = state
        self.tapEnabled = tapEnabled
        self.capsLockRemapped = capsLockRemapped
    }

    /// Состояние, в котором ничего не включено.
    fileprivate static func off(_ state: ServiceState) -> ServicePlan {
        ServicePlan(state: state, tapEnabled: false, capsLockRemapped: false)
    }
}
