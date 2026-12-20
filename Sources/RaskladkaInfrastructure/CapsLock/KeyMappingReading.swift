import Foundation

/// Итог чтения `UserKeyMapping`, сведённый по всем службам HID.
public struct KeyMappingReading: Equatable, Sendable {
    public let entries: [KeyMappingEntry]
    /// Запись Caps Lock → F18 есть лишь у части служб, принимающих переназначение.
    public let capsLockRemapPartial: Bool

    public init(entries: [KeyMappingEntry], capsLockRemapPartial: Bool) {
        self.entries = entries
        self.capsLockRemapPartial = capsLockRemapPartial
    }
}
