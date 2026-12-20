import Foundation

/// Правила FR-2: что событие ввода делает с буфером набора.
public struct BufferPolicy: Sendable, Equatable {
    public init() {}

    /// `layouts` — известные программе раскладки, обычно обе из пары.
    public func effect(
        of event: InputEvent,
        layouts: [LayoutID: KeyboardLayout]
    ) -> BufferEffect {
        resolve(event, layouts: layouts).effect
    }

    /// Причина сброса; `nil`, если событие не сбрасывает буфер.
    public func resetReason(
        of event: InputEvent,
        layouts: [LayoutID: KeyboardLayout]
    ) -> BufferResetReason? {
        let result = resolve(event, layouts: layouts)
        guard result.effect == .reset else { return nil }
        return result.reason
    }

    /// Раскладка пары, на которую указывает символ события, если запомненная раскладка
    /// ему противоречит; это не раскладка, которой набрано нажатие. `nil` — противоречия
    /// нет или однозначного ответа нет.
    public func observedLayout(
        of press: KeyPress,
        layouts: [LayoutID: KeyboardLayout],
        pair: LayoutPair
    ) -> LayoutID? {
        guard resetReason(of: .key(press), layouts: layouts) == .otherLayout,
              TypedText.isSingleVisibleScalar(press.producedText)
        else {
            return nil
        }
        let produced = Array(press.producedText.unicodeScalars)
        var match: LayoutID?
        for layout in [pair.first, pair.second] where layout.id != press.layout {
            guard !layout.isDead(press.stroke),
                  let text = layout.text(for: press.stroke),
                  Array(text.unicodeScalars) == produced
            else {
                continue
            }
            if match != nil {
                return nil
            }
            match = layout.id
        }
        return match
    }

    /// Текст нажатия по таблице запомненной раскладки, когда символ события указывает на другую
    /// раскладку пары. `nil` — спора нет, либо записи в таблице нет, либо она не один видимый скаляр.
    public func textByStoredLayout(
        of press: KeyPress,
        layouts: [LayoutID: KeyboardLayout],
        pair: LayoutPair
    ) -> String? {
        guard observedLayout(of: press, layouts: layouts, pair: pair) != nil,
              let text = layouts[press.layout]?.text(for: press.stroke),
              TypedText.isSingleVisibleScalar(text)
        else {
            return nil
        }
        return text
    }

    private func resolve(
        _ event: InputEvent,
        layouts: [LayoutID: KeyboardLayout]
    ) -> (effect: BufferEffect, reason: BufferResetReason?) {
        switch event {
        case .keyUp(_):
            return (.none, nil)
        case .mouseDown:
            return (.reset, .mouse)
        case .focusChanged:
            return (.reset, .appChanged)
        case .secureInputChanged(_):
            return (.reset, .secureInput)
        case .observationInterrupted:
            return (.reset, .observationInterrupted)
        case .key(let press):
            return resolveKey(press, layouts: layouts)
        }
    }

    private func resolveKey(
        _ press: KeyPress,
        layouts: [LayoutID: KeyboardLayout]
    ) -> (effect: BufferEffect, reason: BufferResetReason?) {
        if press.command || press.control {
            return (.reset, .shortcut)
        }
        if press.keyCode == .delete {
            return press.option ? (.reset, .navigation) : (.removeLast, nil)
        }
        if Self.resettingKeyCodes.contains(press.keyCode) {
            return (.reset, .navigation)
        }
        if press.keyCode.isFunctionKey || press.keyCode.isModifierKey {
            return (.none, nil)
        }
        // Мёртвая клавиша начинает составной ввод: на экране ещё не слова.
        if layouts[press.layout]?.isDead(press.stroke) == true {
            return (.reset, .deadKey)
        }
        if press.keyCode == .space {
            // Только ровно U+0020: пустая строка, неразрывный пробел при Option
            // и любой другой текст означают, что на экране не то, что мы думаем.
            guard press.producedText == " " else { return (.reset, .unusualSpace) }
            return (
                .append(TypedKey(stroke: press.stroke, text: " ", layout: press.layout)),
                nil
            )
        }

        if let expected = layouts[press.layout]?.text(for: press.stroke) {
            // Сравниваем скаляры, а не `String`: «й» и «и\u{0306}» в Swift равны,
            // хотя на экране это разное число символов.
            guard Array(expected.unicodeScalars) == Array(press.producedText.unicodeScalars),
                  TypedText.isSingleVisibleScalar(press.producedText)
            else {
                // Кэш раскладки отстал, идёт составной ввод или метод ввода.
                return (.reset, resetReasonForMismatch(press, layouts: layouts))
            }
            return (
                .append(
                    TypedKey(stroke: press.stroke, text: press.producedText, layout: press.layout)
                ),
                nil
            )
        }

        // Записи нет: цифровой блок или раскладка не из известных. Текст берём из события,
        // но только если он действительно один видимый символ и не служебный код macOS.
        guard TypedText.isSingleVisibleScalar(press.producedText),
              let scalar = press.producedText.unicodeScalars.first,
              !(0xF700...0xF8FF).contains(scalar.value)
        else {
            return (.reset, .unknownText)
        }
        return (
            .append(
                TypedKey(
                    stroke: press.stroke,
                    text: press.producedText,
                    layout: press.layout,
                    origin: .literal
                )
            ),
            nil
        )
    }

    private func resetReasonForMismatch(
        _ press: KeyPress,
        layouts: [LayoutID: KeyboardLayout]
    ) -> BufferResetReason {
        let produced = Array(press.producedText.unicodeScalars)
        for (id, layout) in layouts where id != press.layout {
            if let other = layout.text(for: press.stroke),
               Array(other.unicodeScalars) == produced {
                return .otherLayout
            }
        }
        return .unknownText
    }

    /// Клавиши, после которых текст в месте ввода меняется не «по букве» — буфер не актуален.
    private static let resettingKeyCodes: Set<KeyCode> = [
        .returnKey,
        .tab,
        .escape,
        .leftArrow,
        .rightArrow,
        .downArrow,
        .upArrow,
        .home,
        .end,
        .pageUp,
        .pageDown,
        .forwardDelete,
        KeyCode(rawValue: 76), // цифровой Enter
    ]
}
