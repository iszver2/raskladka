import RaskladkaDomain

/// Строка → последовательность ключей по обратному поиску в раскладке.
/// Пробел — клавиша `space` уровня `plain`: обратного поиска для него нет.
public func typed(_ text: String, in layout: KeyboardLayout) -> [TypedKey] {
    var keys: [TypedKey] = []
    for character in text {
        if character == " " {
            keys.append(
                TypedKey(
                    stroke: KeyStroke(keyCode: .space, level: .plain),
                    text: " ",
                    layout: layout.id
                )
            )
            continue
        }
        guard let stroke = layout.stroke(for: character) else {
            preconditionFailure("В раскладке \(layout.name) нет символа «\(character)»: тестовые данные неполны")
        }
        keys.append(TypedKey(stroke: stroke, text: String(character), layout: layout.id))
    }
    return keys
}

/// Краткая запись нажатия для тестов политики буфера.
/// По умолчанию текст берётся из таблицы раскладки для этого нажатия; можно задать явно.
public func press(
    _ keyCode: KeyCode,
    text: String? = nil,
    layout: KeyboardLayout,
    shift: Bool = false,
    capsLock: Bool = false,
    option: Bool = false,
    command: Bool = false,
    control: Bool = false,
    isAutoRepeat: Bool = false
) -> KeyPress {
    let level = ModifierLevel.from(shift: shift, capsLock: capsLock, option: option)
    let producedText: String
    if let text {
        producedText = text
    } else if keyCode == .space {
        // Обычный пробел система отдаёт ровно как U+0020, его нет в таблице раскладки.
        producedText = " "
    } else {
        producedText = layout.text(for: KeyStroke(keyCode: keyCode, level: level)) ?? ""
    }
    return KeyPress(
        keyCode: keyCode,
        shift: shift,
        capsLock: capsLock,
        option: option,
        command: command,
        control: control,
        isAutoRepeat: isAutoRepeat,
        producedText: producedText,
        layout: layout.id
    )
}

/// Нажатие в раскладке, которой нет среди известных программе: текст задаётся явно.
public func press(
    _ keyCode: KeyCode,
    text: String,
    layoutID: LayoutID,
    shift: Bool = false,
    capsLock: Bool = false,
    option: Bool = false,
    command: Bool = false,
    control: Bool = false,
    isAutoRepeat: Bool = false
) -> KeyPress {
    KeyPress(
        keyCode: keyCode,
        shift: shift,
        capsLock: capsLock,
        option: option,
        command: command,
        control: control,
        isAutoRepeat: isAutoRepeat,
        producedText: text,
        layout: layoutID
    )
}
