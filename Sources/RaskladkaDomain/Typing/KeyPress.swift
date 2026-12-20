import Foundation

/// То, что домен знает о нажатии клавиши. Событие `CGEvent` переводит в него адаптер перехвата.
public struct KeyPress: Sendable, Equatable {
    public let keyCode: KeyCode
    public let shift: Bool
    public let capsLock: Bool
    public let option: Bool
    public let command: Bool
    public let control: Bool
    public let isAutoRepeat: Bool
    /// Что нажатие дало в текущей раскладке (от системы).
    public let producedText: String
    /// Раскладка в момент нажатия.
    public let layout: LayoutID

    public init(
        keyCode: KeyCode,
        shift: Bool = false,
        capsLock: Bool = false,
        option: Bool = false,
        command: Bool = false,
        control: Bool = false,
        isAutoRepeat: Bool = false,
        producedText: String,
        layout: LayoutID
    ) {
        self.keyCode = keyCode
        self.shift = shift
        self.capsLock = capsLock
        self.option = option
        self.command = command
        self.control = control
        self.isAutoRepeat = isAutoRepeat
        self.producedText = producedText
        self.layout = layout
    }

    /// Копия нажатия с другой раскладкой.
    public func with(layout: LayoutID) -> KeyPress {
        KeyPress(
            keyCode: keyCode,
            shift: shift,
            capsLock: capsLock,
            option: option,
            command: command,
            control: control,
            isAutoRepeat: isAutoRepeat,
            producedText: producedText,
            layout: layout
        )
    }

    /// Копия нажатия с другим текстом из события.
    public func with(producedText: String) -> KeyPress {
        KeyPress(
            keyCode: keyCode,
            shift: shift,
            capsLock: capsLock,
            option: option,
            command: command,
            control: control,
            isAutoRepeat: isAutoRepeat,
            producedText: producedText,
            layout: layout
        )
    }

    /// Уровень модификаторов, влияющих на символ.
    public var level: ModifierLevel {
        ModifierLevel.from(shift: shift, capsLock: capsLock, option: option)
    }

    public var stroke: KeyStroke {
        KeyStroke(keyCode: keyCode, level: level)
    }
}

// Диагностика не должна раскрывать код клавиши и текст, который она дала.
extension KeyPress: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        "KeyPress(...)"
    }

    public var debugDescription: String {
        description
    }
}
