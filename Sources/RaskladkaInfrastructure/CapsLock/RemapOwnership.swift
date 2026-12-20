import Foundation

/// Запись файла владения переназначением Caps Lock.
/// `phase` пишется до установки (`installing`) и подтверждается после (`installed`).
public struct RemapOwnership: Codable, Equatable, Sendable {
    public let installedAt: Date
    public let pid: Int32
    public let entry: KeyMappingEntry
    public let phase: RemapPhase

    public init(
        installedAt: Date,
        pid: Int32,
        entry: KeyMappingEntry,
        phase: RemapPhase = .installed
    ) {
        self.installedAt = installedAt
        self.pid = pid
        self.entry = entry
        self.phase = phase
    }

    private enum CodingKeys: String, CodingKey {
        case installedAt
        case pid
        case entry
        case phase
    }

    /// Файл прежней версии не содержит `phase`: считаем установку завершённой.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        installedAt = try container.decode(Date.self, forKey: .installedAt)
        pid = try container.decode(Int32.self, forKey: .pid)
        entry = try container.decode(KeyMappingEntry.self, forKey: .entry)
        phase = (try? container.decode(RemapPhase.self, forKey: .phase)) ?? .installed
    }
}
