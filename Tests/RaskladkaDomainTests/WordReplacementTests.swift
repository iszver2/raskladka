import Testing
import RaskladkaDomain

private let target = LayoutID(rawValue: "com.apple.keylayout.ABC")

private func key(_ text: String, code: UInt16 = 0) -> TypedKey {
    TypedKey(
        stroke: KeyStroke(keyCode: KeyCode(rawValue: code), level: .plain),
        text: text,
        layout: target
    )
}

@Suite("WordReplacement")
struct WordReplacementTests {
    @Test("Д-4.14 запись не создаётся, если пуст список старых ключей")
    func rejectsEmptyOldKeys() {
        #expect(
            WordReplacement(range: 0..<0, oldKeys: [], newKeys: [], targetLayout: target) == nil
        )
    }

    @Test("Д-4.14 запись не создаётся при разном числе старых и новых ключей")
    func rejectsDifferentKeyCounts() {
        #expect(
            WordReplacement(
                range: 0..<1,
                oldKeys: [key("a")],
                newKeys: [key("b"), key("c")],
                targetLayout: target
            ) == nil
        )
    }

    @Test("Д-4.14 запись не создаётся при несовпадении длины диапазона")
    func rejectsRangeLengthMismatch() {
        #expect(
            WordReplacement(
                range: 0..<1,
                oldKeys: [key("a"), key("b")],
                newKeys: [key("c"), key("d")],
                targetLayout: target
            ) == nil
        )
    }

    @Test("Д-4.14 запись не создаётся, если текст старых ключей короче их числа")
    func rejectsMergedOldText() {
        #expect(
            WordReplacement(
                range: 0..<2,
                oldKeys: [key("e"), key("\u{0301}")],
                newKeys: [key("a"), key("b")],
                targetLayout: target
            ) == nil
        )
    }

    @Test("Д-4.14 запись не создаётся, если текст новых ключей короче их числа")
    func rejectsMergedNewText() {
        #expect(
            WordReplacement(
                range: 0..<2,
                oldKeys: [key("a"), key("b")],
                newKeys: [key("e"), key("\u{0301}")],
                targetLayout: target
            ) == nil
        )
    }

    @Test("Д-4.14 согласованная запись создаётся и отменяется без перепроверок")
    func validReplacementAndUndo() throws {
        let replacement = try #require(
            WordReplacement(
                range: 0..<2,
                oldKeys: [key("a"), key("b")],
                newKeys: [key("c"), key("d")],
                targetLayout: target
            )
        )

        let undo = replacement.undo(restoring: LayoutID(rawValue: "com.apple.keylayout.RussianWin"))
        #expect(undo.oldKeys == replacement.newKeys)
        #expect(undo.newKeys == replacement.oldKeys)
        #expect(undo.range == replacement.range)
    }
}
