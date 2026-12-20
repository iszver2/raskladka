import Testing
import RaskladkaDomain
import RaskladkaTestSupport

private let policy = BufferPolicy()
private let abcWin = Fixture.abcWin
private let abc = abcWin.first
private let russianWin = abcWin.second
private let russian = Fixture.layout("Russian")
private let layouts: [LayoutID: KeyboardLayout] = [abc.id: abc, russianWin.id: russianWin]
private let threeLayouts: [LayoutID: KeyboardLayout] = [
    abc.id: abc,
    russianWin.id: russianWin,
    russian.id: russian,
]

private let keyQ = KeyCode(rawValue: 12)
private let keyA = KeyCode(rawValue: 0)
private let keyE = KeyCode(rawValue: 14)
private let keypadOne = KeyCode(rawValue: 83)
private let keypadEnter = KeyCode(rawValue: 76)

private func typedKey(
    _ keyCode: KeyCode,
    _ text: String,
    level: ModifierLevel = .plain,
    layout: LayoutID? = nil,
    origin: TypedKey.Origin = .verified
) -> TypedKey {
    TypedKey(
        stroke: KeyStroke(keyCode: keyCode, level: level),
        text: text,
        layout: layout ?? abc.id,
        origin: origin
    )
}

private let navigationKeyCodes: [KeyCode] = [
    .leftArrow,
    .rightArrow,
    .downArrow,
    .upArrow,
    .home,
    .end,
    .pageUp,
    .pageDown,
    .forwardDelete,
]

private let textlessKeyCodes: [KeyCode] =
    [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
        .map { KeyCode(rawValue: UInt16($0)) }
    + (54...63).map { KeyCode(rawValue: UInt16($0)) }

@Suite("BufferPolicy")
struct BufferPolicyTests {
    @Test("Д-2.1 буква, совпавшая с таблицей, добавляется в буфер")
    func letterAppends() {
        let event = InputEvent.key(press(keyQ, layout: abc))

        #expect(policy.effect(of: event, layouts: layouts) == .append(typedKey(keyQ, "q")))
    }

    @Test("Д-2.2 пробел добавляется с текстом « »")
    func spaceAppends() {
        #expect(
            policy.effect(of: .key(press(.space, layout: abc)), layouts: layouts)
                == .append(typedKey(.space, " "))
        )
    }

    @Test("пробел с пустой строкой, U+00A0 или другим текстом сбрасывает буфер")
    func spaceWithUnexpectedTextResets() {
        let variants: [KeyPress] = [
            press(.space, text: "", layout: abc),
            press(.space, text: "\u{00A0}", layout: abc, option: true),
            press(.space, text: "xy", layout: abc),
        ]

        for press in variants {
            #expect(policy.effect(of: .key(press), layouts: layouts) == .reset)
        }
    }

    @Test("Д-2.3 Backspace без модификаторов удаляет последнее")
    func plainBackspaceRemoves() {
        #expect(
            policy.effect(of: .key(press(.delete, layout: abc)), layouts: layouts) == .removeLast
        )
    }

    @Test("Д-2.4 Option+Backspace и Cmd+Backspace сбрасывают буфер")
    func modifiedBackspaceResets() {
        #expect(
            policy.effect(of: .key(press(.delete, layout: abc, option: true)), layouts: layouts)
                == .reset
        )
        #expect(
            policy.effect(of: .key(press(.delete, layout: abc, command: true)), layouts: layouts)
                == .reset
        )
    }

    @Test("Д-2.5 стрелки и служебные перемещения сбрасывают буфер", arguments: navigationKeyCodes)
    func navigationKeysReset(_ keyCode: KeyCode) {
        #expect(
            policy.effect(of: .key(press(keyCode, layout: abc)), layouts: layouts) == .reset
        )
    }

    @Test(
        "Д-2.6 Return, Tab, Escape и цифровой Enter сбрасывают буфер",
        arguments: zip(
            [KeyCode.returnKey, .tab, .escape, keypadEnter],
            ["\r", "\t", "\u{1B}", "\r"]
        )
    )
    func controlKeysReset(_ keyCode: KeyCode, _ text: String) {
        #expect(
            policy.effect(of: .key(press(keyCode, text: text, layout: abc)), layouts: layouts)
                == .reset
        )
    }

    @Test("Д-2.7 любая клавиша с Cmd или Ctrl сбрасывает буфер")
    func commandAndControlReset() {
        #expect(
            policy.effect(of: .key(press(keyQ, layout: abc, command: true)), layouts: layouts)
                == .reset
        )
        // Обычная строка события: сброс даёт именно Ctrl, а не управляющий символ.
        #expect(
            policy.effect(of: .key(press(keyQ, text: "a", layout: abc, control: true)), layouts: layouts)
                == .reset
        )
    }

    @Test("Д-2.8 мышь, смена программы, защищённый ввод и прерывание наблюдения сбрасывают буфер")
    func environmentChangesReset() {
        let events: [InputEvent] = [
            .mouseDown,
            .focusChanged,
            .secureInputChanged(true),
            .secureInputChanged(false),
            .observationInterrupted,
        ]

        for event in events {
            #expect(policy.effect(of: event, layouts: layouts) == .reset)
        }
    }

    @Test("Д-2.9 мёртвая клавиша и управляющие символы сбрасывают буфер")
    func deadKeyResets() {
        // Option+E в ABC — мёртвая клавиша, текста не даёт.
        #expect(
            policy.effect(of: .key(press(keyE, layout: abc, option: true)), layouts: layouts)
                == .reset
        )
        #expect(
            policy.effect(of: .key(press(keyA, text: "\u{01}", layout: abc)), layouts: layouts)
                == .reset
        )
        // macOS кодирует функциональные клавиши символами области частного использования.
        #expect(
            policy.effect(of: .key(press(keyA, text: "\u{F700}", layout: abc)), layouts: layouts)
                == .reset
        )
    }

    @Test("Д-2.10 расхождение строки события с таблицей сбрасывает буфер")
    func tableMismatchResets() {
        // Клавиша 12 помечена ABC, а строка — «й»: кэш раскладки отстал.
        #expect(
            policy.effect(of: .key(press(keyQ, text: "й", layout: abc)), layouts: layouts)
                == .reset
        )
    }

    @Test("Д-2.11 отпускание клавиши буфер не меняет")
    func keyUpDoesNothing() {
        #expect(policy.effect(of: .keyUp(keyQ), layouts: layouts) == .none)
    }

    @Test("Д-2.12 автоповтор буквы добавляется в буфер")
    func autoRepeatAppends() {
        let event = InputEvent.key(press(keyQ, layout: abc, isAutoRepeat: true))

        #expect(policy.effect(of: event, layouts: layouts) == .append(typedKey(keyQ, "q")))
    }

    @Test("Д-2.13 Shift+буква добавляется с уровнем shift")
    func shiftedLetterAppends() {
        let event = InputEvent.key(press(keyQ, layout: abc, shift: true))

        #expect(
            policy.effect(of: event, layouts: layouts)
                == .append(typedKey(keyQ, "Q", level: .shift))
        )
    }

    @Test(
        "Д-2.14 функциональные клавиши и модификаторы без текста буфер не трогают",
        arguments: textlessKeyCodes
    )
    func functionKeysDoNothing(_ keyCode: KeyCode) {
        #expect(
            policy.effect(of: .key(press(keyCode, layout: abc)), layouts: layouts) == .none
        )
    }

    @Test("Д-2.15 клавиша цифрового блока вне таблицы добавляется")
    func keypadKeyAppends() {
        let event = InputEvent.key(press(keypadOne, text: "1", layout: abc))

        #expect(
            policy.effect(of: event, layouts: layouts)
                == .append(typedKey(keypadOne, "1", origin: .literal))
        )
    }

    @Test("Д-2.16 клавиша вне таблицы с двумя символами или управляющим символом сбрасывает")
    func invalidTextResets() {
        #expect(
            policy.effect(of: .key(press(keypadOne, text: "12", layout: abc)), layouts: layouts)
                == .reset
        )
        #expect(
            policy.effect(of: .key(press(keypadOne, text: "\u{01}", layout: abc)), layouts: layouts)
                == .reset
        )
        #expect(
            policy.effect(of: .key(press(keypadOne, text: "\u{F700}", layout: abc)), layouts: layouts)
                == .reset
        )
    }

    @Test("Д-2.17 раскладка нажатия не из известных, строка — один печатный символ")
    func unknownLayoutAppends() {
        let stranger = LayoutID(rawValue: "com.example.Stranger")
        let event = InputEvent.key(press(keyQ, text: "q", layoutID: stranger))

        #expect(
            policy.effect(of: event, layouts: layouts)
                == .append(typedKey(keyQ, "q", layout: stranger, origin: .literal))
        )
    }

    @Test("Д-2.18 один Character из двух скаляров сбрасывает буфер")
    func combinedCharacterResets() {
        // «и» + U+0306 канонически равно табличному «й», но это два скаляра.
        let canonical = InputEvent.key(
            press(keyQ, text: "и\u{0306}", layout: russianWin)
        )
        #expect(policy.effect(of: canonical, layouts: layouts) == .reset)

        let stranger = LayoutID(rawValue: "com.example.Stranger")
        let unknown = InputEvent.key(press(keyE, text: "e\u{0301}", layoutID: stranger))
        #expect(policy.effect(of: unknown, layouts: layouts) == .reset)
    }

    @Test("Д-2.19 после мёртвой клавиши составной символ не совпадает с таблицей")
    func textAfterDeadKeyResets() {
        // Option+E — мёртвая клавиша; следующая клавиша 14 даёт «é», а таблица — «e».
        let event = InputEvent.key(press(keyE, text: "\u{00E9}", layout: abc))

        #expect(policy.effect(of: event, layouts: layouts) == .reset)
    }

    @Test("отдельный комбинируемый знак из неизвестной раскладки не попадает в буфер")
    func standaloneCombiningMarkResets() {
        let stranger = LayoutID(rawValue: "com.example.Stranger")
        let e = press(keyE, text: "e", layoutID: stranger)
        #expect(
            policy.effect(of: .key(e), layouts: layouts)
                == .append(typedKey(keyE, "e", layout: stranger, origin: .literal))
        )

        // U+0301 сам по себе приклеится к предыдущей «e» и сломает счёт Backspace.
        let accent = press(keyE, text: "\u{0301}", layoutID: stranger)
        #expect(policy.effect(of: .key(accent), layouts: layouts) == .reset)
    }

    @Test("региональные индикаторы, variation selector, ZWJ и U+2028 сбрасывают буфер")
    func joiningAndInvisibleScalarsReset() {
        let stranger = LayoutID(rawValue: "com.example.Stranger")
        let texts = ["\u{1F1E6}", "\u{FE0F}", "\u{200D}", "\u{2028}"]

        for text in texts {
            let event = InputEvent.key(press(keyA, text: text, layoutID: stranger))
            #expect(policy.effect(of: event, layouts: layouts) == .reset)
        }
    }

    @Test("U+F8FF подтверждён таблицей ABC, без подтверждения — сбрасывает")
    func privateUseScalarNeedsConfirmation() {
        let confirmed = press(
            KeyCode(rawValue: 40),
            layout: abc,
            shift: true,
            option: true
        )
        #expect(
            policy.effect(of: .key(confirmed), layouts: layouts)
                == .append(typedKey(KeyCode(rawValue: 40), "\u{F8FF}", level: .optionShift))
        )

        let stranger = LayoutID(rawValue: "com.example.Stranger")
        let unconfirmed = InputEvent.key(
            press(KeyCode(rawValue: 40), text: "\u{F8FF}", layoutID: stranger)
        )
        #expect(policy.effect(of: unconfirmed, layouts: layouts) == .reset)
    }

    @Test("мёртвая клавиша с непустой строкой события сбрасывает буфер")
    func deadKeyWithTextResets() {
        // В ABC клавиша 14 на уровне Option — мёртвая, хотя событие может нести «´».
        let event = InputEvent.key(press(keyE, text: "´", layout: abc, option: true))

        #expect(policy.effect(of: event, layouts: layouts) == .reset)
    }

    @Test("причины сброса для клавиш и пробела")
    func resetReasonsForKeys() {
        let cases: [(InputEvent, BufferResetReason)] = [
            (.key(press(keyQ, layout: abc, command: true)), .shortcut),
            (.key(press(keyQ, layout: abc, control: true)), .shortcut),
            (.key(press(.leftArrow, layout: abc)), .navigation),
            (.key(press(.delete, layout: abc, option: true)), .navigation),
            (.key(press(keyE, layout: abc, option: true)), .deadKey),
            (.key(press(.space, text: "\u{00A0}", layout: abc, option: true)), .unusualSpace),
            // Запомнена ABC, а пришла русская буква с той же клавиши.
            (.key(press(keyQ, text: "й", layout: abc)), .otherLayout),
            (.key(press(keyQ, text: "ю", layout: abc)), .unknownText),
        ]

        for (event, expected) in cases {
            #expect(policy.effect(of: event, layouts: layouts) == .reset)
            #expect(policy.resetReason(of: event, layouts: layouts) == expected)
        }
    }

    @Test("observedLayout: русская буква при ABC → RussianWin, латинская при RussianWin → ABC")
    func observedLayoutFindsOtherPairLayout() {
        let russianPress = press(keyQ, text: "й", layout: abc)
        #expect(policy.observedLayout(of: russianPress, layouts: layouts, pair: abcWin) == russianWin.id)

        let shiftedRussian = press(keyQ, text: "Й", layout: abc, shift: true)
        #expect(
            policy.observedLayout(of: shiftedRussian, layouts: layouts, pair: abcWin)
                == russianWin.id
        )

        let latinPress = press(keyQ, text: "q", layout: russianWin)
        #expect(policy.observedLayout(of: latinPress, layouts: layouts, pair: abcWin) == abc.id)

        let shiftedLatin = press(keyQ, text: "Q", layout: russianWin, shift: true)
        #expect(
            policy.observedLayout(of: shiftedLatin, layouts: layouts, pair: abcWin) == abc.id
        )
    }

    @Test("observedLayout: nil без противоречия или без однозначного ответа")
    func observedLayoutReturnsNilWhenNoContradiction() {
        let matching = press(keyQ, layout: abc)
        #expect(policy.observedLayout(of: matching, layouts: layouts, pair: abcWin) == nil)

        let shiftKey = KeyCode(rawValue: 23)
        // «%» есть и в ABC, и в RussianWin, а в запомненной «Русской» на этом месте «:».
        let shared = press(shiftKey, text: "%", layout: russian, shift: true)
        #expect(policy.observedLayout(of: shared, layouts: threeLayouts, pair: abcWin) == nil)

        let command = press(keyQ, text: "й", layout: abc, command: true)
        #expect(policy.observedLayout(of: command, layouts: layouts, pair: abcWin) == nil)

        let space = press(.space, layout: abc)
        #expect(policy.observedLayout(of: space, layouts: layouts, pair: abcWin) == nil)

        let arrow = press(.leftArrow, layout: abc)
        #expect(policy.observedLayout(of: arrow, layouts: layouts, pair: abcWin) == nil)

        // «%» на Option+23 даёт только «Русская», которой нет в паре.
        let outsidePair = press(shiftKey, text: "%", layout: abc, option: true)
        #expect(
            policy.observedLayout(of: outsidePair, layouts: threeLayouts, pair: abcWin) == nil
        )

        let stranger = LayoutID(rawValue: "com.example.Stranger")
        let unknownLayout = press(keyQ, text: "й", layoutID: stranger)
        #expect(
            policy.observedLayout(of: unknownLayout, layouts: layouts, pair: abcWin) == nil
        )
    }

    @Test("observedLayout: запомнена третья раскладка вне пары")
    func observedLayoutWithThirdStoredLayout() {
        let fromThird = press(keyQ, text: "q", layout: russian)
        #expect(
            policy.observedLayout(of: fromThird, layouts: threeLayouts, pair: abcWin) == abc.id
        )

        let shiftKey = KeyCode(rawValue: 23)
        let sharedInPair = press(shiftKey, text: "%", layout: russian, shift: true)
        #expect(
            policy.observedLayout(of: sharedInPair, layouts: threeLayouts, pair: abcWin) == nil
        )
    }

    @Test("textByStoredLayout: текст по запомненной раскладке, когда символ указывает на другую")
    func textByStoredLayoutReturnsStoredCharacter() throws {
        let stroke = try #require(abc.stroke(for: "t"))
        let shiftStroke = try #require(abc.stroke(for: "T"))

        let russianWithABCStored = press(stroke.keyCode, text: "е", layout: abc)
        #expect(
            policy.textByStoredLayout(of: russianWithABCStored, layouts: layouts, pair: abcWin)
                == "t"
        )

        let latinWithRussianStored = press(stroke.keyCode, text: "t", layout: russianWin)
        #expect(
            policy.textByStoredLayout(of: latinWithRussianStored, layouts: layouts, pair: abcWin)
                == "е"
        )

        let shiftedRussianWithABCStored = press(
            shiftStroke.keyCode,
            text: "Е",
            layout: abc,
            shift: true
        )
        #expect(
            policy.textByStoredLayout(
                of: shiftedRussianWithABCStored,
                layouts: layouts,
                pair: abcWin
            ) == "T"
        )

        let shiftedLatinWithRussianStored = press(
            shiftStroke.keyCode,
            text: "T",
            layout: russianWin,
            shift: true
        )
        #expect(
            policy.textByStoredLayout(
                of: shiftedLatinWithRussianStored,
                layouts: layouts,
                pair: abcWin
            ) == "Е"
        )
    }

    @Test("textByStoredLayout: nil без спора и для неоднозначных нажатий")
    func textByStoredLayoutReturnsNilWithoutSingleVisibleScalar() throws {
        let stroke = try #require(abc.stroke(for: "t"))
        let shiftKey = KeyCode(rawValue: 23)

        let matching = press(stroke.keyCode, layout: abc)
        #expect(policy.textByStoredLayout(of: matching, layouts: layouts, pair: abcWin) == nil)

        let space = press(.space, layout: abc)
        #expect(policy.textByStoredLayout(of: space, layouts: layouts, pair: abcWin) == nil)

        let command = press(stroke.keyCode, text: "е", layout: abc, command: true)
        #expect(policy.textByStoredLayout(of: command, layouts: layouts, pair: abcWin) == nil)

        let arrow = press(.leftArrow, layout: abc)
        #expect(policy.textByStoredLayout(of: arrow, layouts: layouts, pair: abcWin) == nil)

        let shared = press(shiftKey, text: "%", layout: russian, shift: true)
        #expect(
            policy.textByStoredLayout(of: shared, layouts: threeLayouts, pair: abcWin) == nil
        )

        let outsidePair = press(keyQ, text: "ю", layout: abc)
        #expect(
            policy.textByStoredLayout(of: outsidePair, layouts: layouts, pair: abcWin) == nil
        )

        let stranger = LayoutID(rawValue: "com.example.Stranger")
        let unknownLayout = press(keyQ, text: "й", layoutID: stranger)
        #expect(
            policy.textByStoredLayout(of: unknownLayout, layouts: layouts, pair: abcWin) == nil
        )

        let dead = press(keyE, text: "´", layout: abc, option: true)
        #expect(policy.textByStoredLayout(of: dead, layouts: layouts, pair: abcWin) == nil)
    }

    @Test("with(producedText:) сохраняет остальные поля нажатия")
    func keyPressWithProducedTextKeepsFields() {
        let original = press(
            keyQ,
            text: "й",
            layout: abc,
            shift: true,
            capsLock: true,
            option: true,
            command: true,
            control: true,
            isAutoRepeat: true
        )
        let changed = original.with(producedText: "q")

        #expect(changed.producedText == "q")
        #expect(changed.keyCode == original.keyCode)
        #expect(changed.shift == original.shift)
        #expect(changed.capsLock == original.capsLock)
        #expect(changed.option == original.option)
        #expect(changed.command == original.command)
        #expect(changed.control == original.control)
        #expect(changed.isAutoRepeat == original.isAutoRepeat)
        #expect(changed.layout == original.layout)
    }

    @Test("resetReason равен nil ровно тогда, когда эффект не reset")
    func resetReasonMatchesResetEffect() {
        let events: [InputEvent] = [
            .key(press(keyQ, layout: abc)),
            .key(press(.delete, layout: abc)),
            .keyUp(keyQ),
            .key(press(keyQ, layout: abc, command: true)),
            .key(press(.leftArrow, layout: abc)),
            .key(press(keyE, layout: abc, option: true)),
            .key(press(.space, text: "", layout: abc)),
            .key(press(keyQ, text: "й", layout: abc)),
            .key(press(keyQ, text: "ю", layout: abc)),
        ]

        for event in events {
            let isReset = policy.effect(of: event, layouts: layouts) == .reset
            #expect((policy.resetReason(of: event, layouts: layouts) != nil) == isReset)
        }
    }
}
