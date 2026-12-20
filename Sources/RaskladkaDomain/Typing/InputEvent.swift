import Foundation

/// Событие ввода, о котором домену сообщает адаптер перехвата.
public enum InputEvent: Sendable, Equatable {
    case key(KeyPress)
    case keyUp(KeyCode)
    case mouseDown
    /// Сменилась активная программа.
    case focusChanged
    case secureInputChanged(Bool)
    /// Перехват отключался (сон, блокировка): часть нажатий могла пройти мимо.
    case observationInterrupted
}

extension InputEvent: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        switch self {
        case .key:
            return "InputEvent.key"
        case .keyUp:
            return "InputEvent.keyUp"
        case .mouseDown:
            return "InputEvent.mouseDown"
        case .focusChanged:
            return "InputEvent.focusChanged"
        case .secureInputChanged:
            return "InputEvent.secureInputChanged"
        case .observationInterrupted:
            return "InputEvent.observationInterrupted"
        }
    }

    public var debugDescription: String {
        description
    }
}
