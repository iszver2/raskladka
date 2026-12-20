import Testing
import RaskladkaDomain
import RaskladkaTestSupport

private let abc = Fixture.layout("ABC")
private let russianWin = Fixture.layout("RussianWin")
private let russian = Fixture.layout("Russian")
private let converter = TypedWordConversion()

private func segment(_ text: String, in layout: KeyboardLayout) -> WordSegment {
    let keys = typed(text, in: layout)
    return WordSegment(range: 0..<keys.count, keys: keys)
}

private func segment(_ keys: [TypedKey]) -> WordSegment {
    WordSegment(range: 0..<keys.count, keys: keys)
}

@Suite("TypedWordConversion")
struct TypedWordConversionTests {
    @Test("Д-4.1 английское слово переводится в русское")
    func latinWordToCyrillic() throws {
        let word = segment("ghbdtn", in: abc)
        let replacement = try #require(converter.replacement(for: word, pair: Fixture.abcWin))

        #expect(replacement.range == word.range)
        #expect(replacement.deleteCount == 6)
        #expect(replacement.expectedText == "ghbdtn")
        #expect(replacement.insertText == "привет")
        #expect(replacement.targetLayout == russianWin.id)
    }

    @Test("Д-4.2 русское слово переводится в английское")
    func cyrillicWordToLatin() throws {
        let word = segment("руддщ", in: russianWin)
        let replacement = try #require(converter.replacement(for: word, pair: Fixture.abcWin))

        #expect(replacement.deleteCount == 5)
        #expect(replacement.expectedText == "руддщ")
        #expect(replacement.insertText == "hello")
        #expect(replacement.targetLayout == abc.id)
    }

    @Test("Д-4.3 хвостовой пробел переводится вместе со словом")
    func trailingSpaceIsKept() throws {
        let word = segment("ghbdtn ", in: abc)
        let replacement = try #require(converter.replacement(for: word, pair: Fixture.abcWin))

        #expect(replacement.deleteCount == 7)
        #expect(replacement.expectedText == "ghbdtn ")
        #expect(replacement.insertText == "привет ")
        #expect(replacement.targetLayout == russianWin.id)
    }

    @Test("Д-4.4 регистр сохраняется")
    func caseIsPreserved() throws {
        let word = segment("Ghbdtn", in: abc)
        let replacement = try #require(converter.replacement(for: word, pair: Fixture.abcWin))

        #expect(replacement.insertText == "Привет")
    }

    @Test("Д-4.5 дефис и знаки препинания — часть слова")
    func punctuationIsPartOfWord() throws {
        let love = try #require(
            converter.replacement(for: segment("k.,jdm", in: abc), pair: Fixture.abcWin)
        )
        #expect(love.insertText == "любовь")

        let inRussian = try #require(
            converter.replacement(for: segment("gj-heccrb", in: abc), pair: Fixture.abcWin)
        )
        #expect(inRussian.insertText == "по-русски")
    }

    @Test("Д-4.6 знак препинания зависит от русской раскладки пары")
    func punctuationDependsOnRussianLayout() throws {
        let win = try #require(
            converter.replacement(for: segment("ghbdtn?", in: abc), pair: Fixture.abcWin)
        )
        #expect(win.insertText == "привет,")

        let plain = try #require(
            converter.replacement(for: segment("ghbdtn?", in: abc), pair: Fixture.abcRu)
        )
        #expect(plain.insertText == "привет?")
    }

    @Test("Д-4.7 раскладка вне пары — цель первая раскладка пары")
    func layoutOutsidePairFallsBackToFirst() throws {
        let word = segment("руддщ", in: russian)
        let replacement = try #require(converter.replacement(for: word, pair: Fixture.abcWin))

        #expect(replacement.targetLayout == abc.id)
        #expect(replacement.insertText == "hello")
    }

    @Test("Д-4.8 нажатие без символа в целевой раскладке вставляется как было")
    func untranslatableKeysKeepTheirText() throws {
        // В ABC на уровне Option нет клавиши 14 — она «мёртвая», в «Русской – ПК» даёт «ў».
        let optionKey = TypedKey(
            stroke: KeyStroke(keyCode: KeyCode(rawValue: 14), level: .option),
            text: "ў",
            layout: russianWin.id
        )
        let fromRussian = try #require(
            converter.replacement(for: segment([optionKey]), pair: Fixture.abcWin)
        )
        #expect(fromRussian.insertText == "ў")

        // Клавиши цифрового блока в таблицах нет — вставке остаётся исходный символ.
        let keypadKey = TypedKey(
            stroke: KeyStroke(keyCode: KeyCode(rawValue: 83), level: .plain),
            text: "1",
            layout: abc.id
        )
        let keypad = try #require(
            converter.replacement(for: segment([keypadKey]), pair: Fixture.abcWin)
        )
        #expect(keypad.insertText == "1")
    }

    @Test("Д-4.9 undo меняет ключи местами и ставит указанную раскладку")
    func undoSwapsKeys() throws {
        let replacement = try #require(
            converter.replacement(for: segment("ghbdtn", in: abc), pair: Fixture.abcWin)
        )
        let undo = replacement.undo(restoring: abc.id)

        #expect(undo.deleteCount == replacement.newKeys.count)
        #expect(undo.expectedText == "привет")
        #expect(undo.insertText == "ghbdtn")
        #expect(undo.targetLayout == abc.id)
        #expect(undo.oldKeys == replacement.newKeys)
        #expect(undo.newKeys == replacement.oldKeys)
    }

    @Test("Д-4.10 смешанное слово переводится по последней клавише, отмена возвращает как было")
    func mixedLayoutWordAndItsUndo() throws {
        var keys = typed("q", in: abc)
        keys.append(
            TypedKey(
                stroke: KeyStroke(keyCode: KeyCode(rawValue: 12), level: .plain),
                text: "й",
                layout: russianWin.id
            )
        )
        let word = segment(keys)

        let replacement = try #require(converter.replacement(for: word, pair: Fixture.abcWin))
        #expect(replacement.insertText == "qq")
        #expect(replacement.targetLayout == abc.id)

        let undo = replacement.undo(restoring: russianWin.id)
        #expect(undo.newKeys == keys)
        #expect(undo.insertText == "qй")
        #expect(undo.targetLayout == russianWin.id)
    }

    @Test("Д-4.11 исходная раскладка — по последней непробельной клавише")
    func sourceLayoutIgnoresTrailingSpaces() throws {
        var keys = typed("ghbdtn", in: abc)
        keys.append(
            TypedKey(
                stroke: KeyStroke(keyCode: .space, level: .plain),
                text: " ",
                layout: russianWin.id
            )
        )
        let word = segment(keys)

        let replacement = try #require(converter.replacement(for: word, pair: Fixture.abcWin))
        #expect(replacement.targetLayout == russianWin.id)
        #expect(replacement.insertText == "привет ")
    }

    @Test("Д-4.12 длины и диапазон записи совпадают с сегментом не с начала буфера")
    func replacementInvariants() throws {
        let keys = typed("rfr ltkf", in: abc)
        let word = WordSegment(range: 4..<keys.count, keys: Array(keys[4...]))
        let replacement = try #require(converter.replacement(for: word, pair: Fixture.abcWin))

        #expect(replacement.range == 4..<8)
        #expect(replacement.deleteCount == replacement.oldKeys.count)
        #expect(replacement.newKeys.count == replacement.oldKeys.count)
        #expect(replacement.range == word.range)
    }

    @Test("Д-4.13 ключ с литеральным текстом не переводится")
    func literalKeyKeepsItsText() throws {
        let stranger = LayoutID(rawValue: "com.example.Stranger")
        let key = TypedKey(
            stroke: KeyStroke(keyCode: KeyCode(rawValue: 12), level: .plain),
            text: "α",
            layout: stranger,
            origin: .literal
        )

        let replacement = try #require(
            converter.replacement(for: segment([key]), pair: Fixture.abcWin)
        )
        #expect(replacement.insertText == "α")
        #expect(replacement.newKeys.first?.text == "α")
        #expect(replacement.newKeys.first?.origin == .literal)
    }
}
