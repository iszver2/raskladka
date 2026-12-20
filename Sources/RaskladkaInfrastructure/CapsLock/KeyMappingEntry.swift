import Foundation

/// Одна запись `UserKeyMapping`: код HID источника и назначения.
public struct KeyMappingEntry: Equatable, Codable, Sendable {
    public let src: UInt64
    public let dst: UInt64

    public init(src: UInt64, dst: UInt64) {
        self.src = src
        self.dst = dst
    }
}
