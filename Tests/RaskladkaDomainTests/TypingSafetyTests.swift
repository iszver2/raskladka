import Testing
import RaskladkaDomain

struct SingleLineCase: Sendable {
    let text: String
    let expected: Bool
    let reason: String
}

@Suite("TypingSafety")
struct TypingSafetyTests {
    @Test(
        "Д-6.8 isSingleLine",
        arguments: [
            SingleLineCase(text: "abc", expected: true, reason: "обычный текст"),
            SingleLineCase(text: "abc\ndef", expected: false, reason: "перевод строки"),
            SingleLineCase(text: "abc\rdef", expected: false, reason: "возврат каретки"),
            SingleLineCase(text: "abc\tdef", expected: false, reason: "табуляция"),
            SingleLineCase(text: "abc\u{2028}def", expected: false, reason: "разделитель строк"),
            SingleLineCase(text: "abc\u{0007}", expected: false, reason: "C0"),
            SingleLineCase(text: "abc\u{007F}", expected: false, reason: "Delete"),
            SingleLineCase(text: "abc\u{0085}", expected: false, reason: "C1"),
            SingleLineCase(text: "", expected: true, reason: "пустая строка"),
        ]
    )
    func singleLine(_ example: SingleLineCase) {
        #expect(
            TypingSafety.isSingleLine(example.text) == example.expected,
            "\(example.reason)"
        )
    }

    @Test("Д-6.8 U+2029 — тоже разделитель строки")
    func paragraphSeparator() {
        #expect(!TypingSafety.isSingleLine("abc\u{2029}def"))
    }

    @Test("Д-6.9 isDirectlyTypable учитывает предел и однострочность")
    func directlyTypable() {
        let twoHundred = String(repeating: "a", count: 200)
        let twoHundredOne = String(repeating: "a", count: 201)

        #expect(TypingSafety.isDirectlyTypable(twoHundred, limit: 200))
        #expect(!TypingSafety.isDirectlyTypable(twoHundredOne, limit: 200))
        #expect(!TypingSafety.isDirectlyTypable("abc\ndef", limit: 200))
        #expect(!TypingSafety.isDirectlyTypable("a", limit: 0))
        #expect(!TypingSafety.isDirectlyTypable("", limit: 200))
    }
}
