import Foundation

/// Уровень модификаторов, влияющих на символ клавиши.
public enum ModifierLevel: String, CaseIterable, Codable, Sendable {
    case plain
    case shift
    case caps
    case shiftCaps
    case option
    case optionShift

    /// Уровни, участвующие в обратном поиске (FR-4.5), в порядке приоритета.
    public static let reverseLookupOrder: [ModifierLevel] = [.plain, .shift, .caps, .shiftCaps]

    public var usesOption: Bool {
        switch self {
        case .option, .optionShift:
            true
        case .plain, .shift, .caps, .shiftCaps:
            false
        }
    }

    public static func from(shift: Bool, capsLock: Bool, option: Bool) -> ModifierLevel {
        if option {
            // Caps Lock на уровне Option не учитывается.
            return shift ? .optionShift : .option
        }
        switch (shift, capsLock) {
        case (true, true):
            return .shiftCaps
        case (true, false):
            return .shift
        case (false, true):
            return .caps
        case (false, false):
            return .plain
        }
    }
}
