import Foundation

/// Код клавиши в терминах macOS (`kVK_*` из Carbon/HIToolbox).
public struct KeyCode: RawRepresentable, Hashable, Sendable, Codable {
    public let rawValue: UInt16

    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(UInt16.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public extension KeyCode {
    /// F1–F20: клавиши, допустимые как клавиша исправления без модификаторов (FR-1.1).
    static let functionKeys: Set<KeyCode> = Set(
        [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
            .map { KeyCode(rawValue: UInt16($0)) }
    )

    var isFunctionKey: Bool {
        Self.functionKeys.contains(self)
    }

    /// Коды клавиш-модификаторов macOS: Command, Shift, Caps Lock, Option, Control, Fn.
    var isModifierKey: Bool {
        (54...63).contains(rawValue)
    }

    static let space = KeyCode(rawValue: 49)
    static let delete = KeyCode(rawValue: 51)
    static let returnKey = KeyCode(rawValue: 36)
    static let tab = KeyCode(rawValue: 48)
    static let escape = KeyCode(rawValue: 53)
    static let leftArrow = KeyCode(rawValue: 123)
    static let rightArrow = KeyCode(rawValue: 124)
    static let downArrow = KeyCode(rawValue: 125)
    static let upArrow = KeyCode(rawValue: 126)
    static let home = KeyCode(rawValue: 115)
    static let end = KeyCode(rawValue: 119)
    static let pageUp = KeyCode(rawValue: 116)
    static let pageDown = KeyCode(rawValue: 121)
    static let forwardDelete = KeyCode(rawValue: 117)
    static let capsLock = KeyCode(rawValue: 57)
    static let c = KeyCode(rawValue: 8)
    static let v = KeyCode(rawValue: 9)
    static let isoSection = KeyCode(rawValue: 10)
    static let f13 = KeyCode(rawValue: 105)
    static let f14 = KeyCode(rawValue: 107)
    static let f15 = KeyCode(rawValue: 113)
    static let f16 = KeyCode(rawValue: 106)
    static let f17 = KeyCode(rawValue: 64)
    static let f18 = KeyCode(rawValue: 79)
    static let f19 = KeyCode(rawValue: 80)
    static let f20 = KeyCode(rawValue: 90)
}
