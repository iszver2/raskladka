import Foundation

/// Пара раскладок, между которыми переводится текст.
public struct LayoutPair: Equatable, Sendable {
    public let first: KeyboardLayout
    public let second: KeyboardLayout

    /// `nil`, если раскладки совпадают: перевод между одной и той же раскладкой бессмыслен,
    /// а словари по идентификаторам пары требуют разных ключей.
    public init?(first: KeyboardLayout, second: KeyboardLayout) {
        guard first.id != second.id else { return nil }
        self.first = first
        self.second = second
    }

    public func layout(_ id: LayoutID) -> KeyboardLayout? {
        if first.id == id {
            return first
        }
        if second.id == id {
            return second
        }
        return nil
    }

    public func other(than id: LayoutID) -> KeyboardLayout {
        if id == first.id {
            return second
        }
        if id == second.id {
            return first
        }
        return first
    }

    public func contains(_ id: LayoutID) -> Bool {
        first.id == id || second.id == id
    }

    /// Одна латинская и одна кириллическая раскладки с предпочтениями (FR-5.2).
    /// Латинская всегда `first`, кириллическая — `second`, независимо от порядка в списке.
    public static func automatic(from enabled: [KeyboardLayout]) -> LayoutPair? {
        guard let latin = preferred(in: enabled, script: .latin, ids: latinPreferences),
              let cyrillic = preferred(in: enabled, script: .cyrillic, ids: cyrillicPreferences)
        else { return nil }

        return LayoutPair(first: latin, second: cyrillic)
    }

    private static let latinPreferences = [
        "com.apple.keylayout.ABC",
        "com.apple.keylayout.US",
    ]

    private static let cyrillicPreferences = [
        "com.apple.keylayout.RussianWin",
        "com.apple.keylayout.Russian",
    ]

    private static func preferred(
        in enabled: [KeyboardLayout],
        script: Script,
        ids: [String]
    ) -> KeyboardLayout? {
        let candidates = enabled.filter { $0.script == script }
        for id in ids {
            if let match = candidates.first(where: { $0.id.rawValue == id }) {
                return match
            }
        }
        return candidates.first
    }

    /// Пара, заданная вручную: ровно два разных идентификатора из включённых раскладок.
    public static func manual(ids: [LayoutID], from enabled: [KeyboardLayout]) -> LayoutPair? {
        guard ids.count == 2, ids[0] != ids[1] else { return nil }
        guard let first = enabled.first(where: { $0.id == ids[0] }),
              let second = enabled.first(where: { $0.id == ids[1] })
        else { return nil }
        return LayoutPair(first: first, second: second)
    }
}
