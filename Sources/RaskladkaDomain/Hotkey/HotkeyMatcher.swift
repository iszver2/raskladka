import Foundation

/// Разбирает поток событий ввода и решает судьбу нажатий клавиши исправления.
public struct HotkeyMatcher: Sendable, Equatable {
    /// Код клавиши, нажатие которой было проглочено и отпускание ещё не пришло.
    public private(set) var swallowedKeyCode: KeyCode?

    public init() {
        swallowedKeyCode = nil
    }

    public mutating func decide(_ event: InputEvent, hotkey: Hotkey) -> HotkeyDecision {
        switch event {
        case .key(let press):
            if let swallowed = swallowedKeyCode, swallowed == press.keyCode {
                if press.isAutoRepeat {
                    return .swallow
                }
                // Новое физическое нажатие: отпускание прошлого потеряно. Настоящий
                // автоповтор отличается флагом; при тех же модификаторах это повторная
                // команда, иначе — обычный набор, его нельзя проглатывать.
                if hotkey.matches(press) {
                    return .trigger
                }
                swallowedKeyCode = nil
                return .pass
            }
            guard hotkey.matches(press) else {
                return .pass
            }
            if press.isAutoRepeat {
                return .swallow
            }
            swallowedKeyCode = press.keyCode
            return .trigger

        case .keyUp(let code):
            guard swallowedKeyCode == code else {
                return .pass
            }
            swallowedKeyCode = nil
            return .swallow

        case .focusChanged:
            // Отпускание после смены программы всё ещё нужно проглотить. Если оно
            // потеряется, следующее нажатие разберётся по флагу автоповтора.
            return .pass

        case .secureInputChanged, .observationInterrupted:
            swallowedKeyCode = nil
            return .pass

        case .mouseDown:
            return .pass
        }
    }

    public mutating func reset() {
        swallowedKeyCode = nil
    }
}
