import Foundation

/// Этап установки переназначения: файл владения пишется до `hidutil --set`,
/// чтобы падение между шагами не потеряло запись.
public enum RemapPhase: String, Codable, Equatable, Sendable {
    case installing
    case installed
}
