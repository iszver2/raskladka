import Testing
import RaskladkaDomain
import RaskladkaTestSupport

private let abc = Fixture.layout("ABC")
private let russianWin = Fixture.layout("RussianWin")
private let russian = Fixture.layout("Russian")
private let converter = TextConverter()

struct ConversionCase: Sendable {
    let from: String
    let to: String
    let input: String
    let expected: String
}

@Suite("TextConverter")
struct TextConverterTests {
    @Test(
        "Д-6.1 контрольные примеры из reference/layout-tables.md",
        arguments: [
            ConversionCase(from: "ABC", to: "RussianWin", input: "ghbdtn? vbh", expected: "привет, мир"),
            ConversionCase(from: "ABC", to: "Russian", input: "ghbdtn? vbh", expected: "привет? мир"),
            ConversionCase(from: "ABC", to: "Russian", input: "ghbdtn^ vbh", expected: "привет, мир"),
            ConversionCase(from: "ABC", to: "RussianWin", input: "k.,jdm gj-heccrb", expected: "любовь по-русски"),
            ConversionCase(from: "ABC", to: "RussianWin", input: "Ghbdtn? rfr ltkf&", expected: "Привет, как дела?"),
            ConversionCase(from: "RussianWin", to: "ABC", input: "Привет, как дела?", expected: "Ghbdtn? rfr ltkf&"),
            ConversionCase(from: "RussianWin", to: "ABC", input: "руддщ цщкдв", expected: "hello world"),
            ConversionCase(from: "ABC", to: "RussianWin", input: "~`", expected: "\u{00CB}\u{0451}"),
            ConversionCase(from: "RussianWin", to: "ABC", input: "\u{0451}\u{0401}", expected: "`±"),
        ]
    )
    func controlExamples(_ example: ConversionCase) {
        let result = converter.convert(
            example.input,
            from: Fixture.layout(example.from),
            to: Fixture.layout(example.to)
        )
        #expect(result == example.expected)
    }

    @Test("Д-6.2 пробельные символы сохраняются")
    func whitespaceIsKept() {
        #expect(converter.convert("gh bdtn", from: abc, to: russianWin) == "пр ивет")
        #expect(converter.convert("ghb\ndtn", from: abc, to: russianWin) == "при\nвет")
        #expect(converter.convert("ghb\tdtn", from: abc, to: russianWin) == "при\tвет")
        #expect(converter.convert("\n\t ", from: abc, to: russianWin) == "\n\t ")
    }

    @Test("Д-6.3 символа нет в исходной раскладке — он остаётся")
    func unknownCharactersAreKept() {
        let input = "ghbdtn 😀 € 漢"
        #expect(converter.convert(input, from: abc, to: russianWin) == "привет 😀 € 漢")
    }

    @Test("Д-6.4 составные символы не разрываются и сохраняют скаляры")
    func compositeCharactersAreKept() {
        // Канонически «и\u{0306}» равно табличной «й», но на экране это два скаляра.
        let input = "и\u{0306} е\u{0308} Е\u{0308}"
        let result = converter.convert(input, from: russianWin, to: abc)
        #expect(Array(result.unicodeScalars) == Array(input.unicodeScalars))

        let emoji = "👍🏽"
        let emojiResult = converter.convert(emoji, from: abc, to: russianWin)
        #expect(Array(emojiResult.unicodeScalars) == Array(emoji.unicodeScalars))
    }

    @Test("Д-6.5 перевод символа туда и обратно")
    func roundTripCharacters() {
        // Клавиша 10 (ISO, § в ABC) — единственное исключение. В «Русской – ПК» её символ «ё»
        // достижим и клавишей 50; обратный поиск предпочитает 50 (FR-4.7), поэтому «§» → «ё» → «`».
        let exceptions: Set<Character> = ["§"]

        // Множество берём прямо из выгрузки: удаление символа из обратного индекса
        // не должно незаметно сокращать проверяемые данные.
        let abcCharacters = Set(Fixture.characters(of: "ABC", levels: [.plain, .shift]))
        let russianCharacters = Set(
            Fixture.characters(of: "RussianWin", levels: [.plain, .shift])
        )

        var failed: [Character] = []
        for character in abcCharacters {
            let text = String(character)
            let forward = converter.convert(text, from: abc, to: russianWin)
            let back = converter.convert(forward, from: russianWin, to: abc)
            if back != text, !exceptions.contains(character) {
                failed.append(character)
            }
        }
        for character in russianCharacters {
            let text = String(character)
            let forward = converter.convert(text, from: russianWin, to: abc)
            let back = converter.convert(forward, from: abc, to: russianWin)
            if back != text, !exceptions.contains(character) {
                failed.append(character)
            }
        }

        #expect(failed.isEmpty, "не переводятся туда и обратно: \(failed)")
    }

    @Test("Д-6.6 пустая строка — пустая строка")
    func emptyText() {
        #expect(converter.convert("", from: abc, to: russianWin) == "")
        #expect(converter.convert("", from: russian, to: abc) == "")
    }

    @Test("Д-6.7 10 000 символов переводятся быстрее 50 мс")
    func performance() {
        let input = String(repeating: "руддщ цщкд", count: 1_000)
        #expect(input.count == 10_000)

        let clock = ContinuousClock()
        let elapsed = clock.measure {
            _ = converter.convert(input, from: russianWin, to: abc)
        }

        #expect(elapsed < .milliseconds(50), "перевод занял \(elapsed)")
    }
}
