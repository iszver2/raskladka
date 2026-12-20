import Foundation

/// Что сделать при установке переназначения, по текущему списку системы.
public enum InstallDecision: Equatable, Sendable {
    case install(newList: [KeyMappingEntry])
    case useExisting
    case conflict(existingDst: UInt64)
}
