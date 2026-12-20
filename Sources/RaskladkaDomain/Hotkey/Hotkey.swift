import Foundation

/// Клавиша исправления: код клавиши и точный набор модификаторов.
public struct Hotkey: Equatable, Sendable, Codable {
    public let keyCode: KeyCode
    public let command: Bool
    public let control: Bool
    public let option: Bool
    public let shift: Bool

    public init(
        keyCode: KeyCode,
        command: Bool = false,
        control: Bool = false,
        option: Bool = false,
        shift: Bool = false
    ) {
        self.keyCode = keyCode
        self.command = command
        self.control = control
        self.option = option
        self.shift = shift
    }

    private enum CodingKeys: String, CodingKey {
        case keyCode
        case command
        case control
        case option
        case shift
    }

    /// Отсутствующие поля флагов читаются как `false`; без `keyCode` настройка неполна.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        keyCode = try container.decode(KeyCode.self, forKey: .keyCode)
        command = try container.decodeIfPresent(Bool.self, forKey: .command) ?? false
        control = try container.decodeIfPresent(Bool.self, forKey: .control) ?? false
        option = try container.decodeIfPresent(Bool.self, forKey: .option) ?? false
        shift = try container.decodeIfPresent(Bool.self, forKey: .shift) ?? false
    }
}

public extension Hotkey {
    static let f18 = Hotkey(keyCode: .f18)

    /// FR-1.1: F1–F20 допустимы с любыми модификаторами, остальным нужен Cmd, Ctrl или Option.
    /// Клавиши-модификаторы недопустимы всегда, один Shift — не модификатор сочетания.
    var isValid: Bool {
        if keyCode.isModifierKey {
            return false
        }
        if keyCode.isFunctionKey {
            return true
        }
        return command || control || option
    }

    /// Совпадение точное: лишний или недостающий модификатор — не то же нажатие. Caps Lock не учитывается.
    func matches(_ press: KeyPress) -> Bool {
        keyCode == press.keyCode
            && command == press.command
            && control == press.control
            && option == press.option
            && shift == press.shift
    }
}
