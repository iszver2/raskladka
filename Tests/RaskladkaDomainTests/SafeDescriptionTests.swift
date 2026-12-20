import Testing
import RaskladkaDomain
import RaskladkaTestSupport

/// Диагностические представления доменных значений не раскрывают текст и коды клавиш.
@Suite("Безопасные описания")
struct SafeDescriptionTests {
    private let secret = "секрет"
    private let latinSecret = "ctrhtn"

    @Test("Д-6.1 TypedKey, KeyPress, WordSegment, WordReplacement, TypingBuffer, InputEvent")
    func domainValuesDoNotLeakText() throws {
        let russianWin = Fixture.layout("RussianWin")
        let keys = typed(secret, in: russianWin)
        let key = try #require(keys.first)
        let segment = WordSegment(range: 0..<keys.count, keys: keys)
        let replacement = try #require(
            TypedWordConversion().replacement(for: segment, pair: Fixture.abcWin)
        )

        var buffer = TypingBuffer()
        buffer.append(key)

        let keyCode = KeyCode(rawValue: 0)
        let pressSecret = press(keyCode, text: secret, layout: russianWin)
        let pressLatin = press(keyCode, text: latinSecret, layout: russianWin)

        let values: [Any] = [
            key,
            pressSecret,
            pressLatin,
            segment,
            replacement,
            buffer,
            InputEvent.key(pressSecret),
            InputEvent.secureInputChanged(true),
        ]

        for value in values {
            assertSafe(value)
        }
    }

    private func assertSafe(_ value: Any) {
        for description in [String(describing: value), String(reflecting: value)] {
            for forbidden in [secret, latinSecret, "с", "е", "к"] {
                #expect(
                    !description.contains(forbidden),
                    "описание «\(description)» раскрывает «\(forbidden)»"
                )
            }
        }
    }
}
