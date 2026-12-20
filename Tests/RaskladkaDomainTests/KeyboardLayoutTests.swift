import Testing
import RaskladkaDomain
import RaskladkaTestSupport

private func stroke(_ keyCode: UInt16, _ level: ModifierLevel) -> KeyStroke {
    KeyStroke(keyCode: KeyCode(rawValue: keyCode), level: level)
}

@Suite("KeyboardLayout")
struct KeyboardLayoutTests {
    @Test("Д-1.1 прямой поиск")
    func directLookup() {
        let abc = Fixture.layout("ABC")
        let russianWin = Fixture.layout("RussianWin")

        #expect(abc.text(for: stroke(12, .plain)) == "q")
        #expect(abc.text(for: stroke(12, .shift)) == "Q")
        #expect(russianWin.text(for: stroke(12, .plain)) == "й")
        #expect(russianWin.text(for: stroke(12, .shift)) == "Й")
    }

    @Test("Д-1.2 обратный поиск предпочитает Shift, а не Caps Lock")
    func reverseLookupPrefersShift() {
        let russianWin = Fixture.layout("RussianWin")

        #expect(russianWin.stroke(for: "й") == stroke(12, .plain))
        #expect(russianWin.stroke(for: "Й") == stroke(12, .shift))
        #expect(russianWin.stroke(for: "Й") != stroke(12, .caps))
    }

    @Test("Д-1.3 обратный поиск не использует Option")
    func reverseLookupIgnoresOption() {
        let russianWin = Fixture.layout("RussianWin")

        // Латинская «d» есть в «Русской – ПК» только на уровне Option.
        #expect(russianWin.stroke(for: "d") == nil)
    }

    @Test("Д-1.4 клавиша 10 — последняя при обратном поиске")
    func isoSectionGoesLast() {
        let russianWin = Fixture.layout("RussianWin")

        #expect(russianWin.stroke(for: "ё") == stroke(50, .plain))
        #expect(russianWin.stroke(for: "ё") != stroke(10, .plain))
        #expect(russianWin.stroke(for: "Ё") == stroke(10, .shift))
    }

    @Test("Д-1.5 письменность раскладки")
    func script() {
        #expect(Fixture.layout("ABC").script == .latin)
        #expect(Fixture.layout("RussianWin").script == .cyrillic)
        #expect(Fixture.layout("Russian").script == .cyrillic)
    }

    @Test("Д-1.6 ownCharacters не содержит символов уровней Option")
    func ownCharactersExcludeOption() {
        let abc = Fixture.layout("ABC")
        let russianWin = Fixture.layout("RussianWin")

        // «å» в ABC и «d» в «Русской – ПК» достижимы только через Option.
        #expect(!abc.ownCharacters.contains("å"))
        #expect(!russianWin.ownCharacters.contains("d"))
        #expect(abc.ownCharacters.contains("q"))
        #expect(russianWin.ownCharacters.contains("й"))
    }

    @Test("Д-1.10 составной Character не попадает в обратный индекс")
    func compositeTextIsNotIndexed() {
        let layout = KeyboardLayout(
            id: LayoutID(rawValue: "com.example.Composite"),
            name: "Composite",
            languages: [],
            table: [stroke(12, .plain): "и\u{0306}"]
        )

        // «й» канонически равно «и» + U+0306, но обратного нажатия для графемы нет.
        #expect(layout.stroke(for: "й") == nil)
        #expect(!layout.ownCharacters.contains("й"))
    }

    @Test("Д-1.11 мёртвые нажатия загружаются из выгрузки")
    func deadStrokesComeFromFixture() {
        let abc = Fixture.layout("ABC")

        #expect(abc.isDead(stroke(14, .option)))
        #expect(!abc.isDead(stroke(14, .plain)))
    }

    @Test("Д-1.12 равенство раскладок учитывает мёртвые нажатия")
    func equalityIncludesDeadStrokes() {
        let id = LayoutID(rawValue: "com.example.Dead")
        let table = [stroke(12, .plain): "q"]
        let live = KeyboardLayout(id: id, name: "Dead", languages: [], table: table)
        let dead = KeyboardLayout(
            id: id,
            name: "Dead",
            languages: [],
            table: table,
            deadStrokes: [stroke(14, .option)]
        )

        #expect(live != dead)
    }

    @Test("Д-1.13 клавиша 10 проигрывает при формальной коллизии порядка")
    func isoSectionLosesCollisionWithMaxKeyCode() {
        let high = KeyCode(rawValue: .max)
        let layout = KeyboardLayout(
            id: LayoutID(rawValue: "com.example.Collision"),
            name: "Collision",
            languages: [],
            table: [
                stroke(10, .plain): "x",
                stroke(high.rawValue, .plain): "x",
            ]
        )

        #expect(layout.stroke(for: "x") == KeyStroke(keyCode: high, level: .plain))
    }
}
