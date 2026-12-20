import Foundation

/// Файл владения переназначением Caps Lock: время, PID и поставленная запись.
/// Испорченный файл считается отсутствующим.
public struct RemapOwnershipFile: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func load() -> RemapOwnership? {
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(RemapOwnership.self, from: data)
    }

    public func save(_ ownership: RemapOwnership) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try JSONEncoder().encode(ownership)
        try data.write(to: url, options: .atomic)
    }

    public func remove() {
        try? FileManager.default.removeItem(at: url)
    }

    public var exists: Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// Испорченный файл считается отсутствующим, как и при `load()`.
    /// Файл «наш», только если он разобрался и его запись — Caps Lock → F18:
    /// чужая или повреждённая запись основанием для снятия не служит.
    public func state() -> RemapOwnershipState {
        guard exists,
              let record = load(),
              record.entry == KeyMappingEntry(src: UserKeyMapping.capsLock, dst: UserKeyMapping.f18)
        else {
            return .absent
        }
        switch record.phase {
        case .installing:
            return .installing
        case .installed:
            return .installed
        }
    }
}
