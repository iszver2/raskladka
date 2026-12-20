import Foundation

/// Нажатие клавиши на определённом уровне модификаторов.
public struct KeyStroke: Hashable, Sendable {
    public let keyCode: KeyCode
    public let level: ModifierLevel

    public init(keyCode: KeyCode, level: ModifierLevel) {
        self.keyCode = keyCode
        self.level = level
    }
}
