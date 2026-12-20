import Testing
import RaskladkaDomain
import RaskladkaTestSupport

private let abc = Fixture.layout("ABC")
private let russianWin = Fixture.layout("RussianWin")
private let policy = BufferPolicy()
private let converter = TypedWordConversion()
private let layouts: [LayoutID: KeyboardLayout] = [abc.id: abc, russianWin.id: russianWin]

/// Прогоняет текст через `BufferPolicy` и `TypingBuffer`, как это делает перехват событий.
private func buffer(from text: String, in layout: KeyboardLayout) -> TypingBuffer {
    var buffer = TypingBuffer()
    for key in typed(text, in: layout) {
        let press = KeyPress(
            keyCode: key.stroke.keyCode,
            shift: key.stroke.level == .shift,
            capsLock: key.stroke.level == .caps,
            option: key.stroke.level.usesOption,
            producedText: key.text,
            layout: key.layout
        )
        buffer.apply(policy.effect(of: .key(press), layouts: layouts))
    }
    return buffer
}

@Suite("Сквозной набор")
struct EndToEndTypingTests {
    @Test("Д-3.17 ghbdtn: буфер → замена → отмена возвращает исходные ключи")
    func wordRoundTrip() throws {
        let originalKeys = typed("ghbdtn", in: abc)
        var buffer = buffer(from: "ghbdtn", in: abc)
        #expect(buffer.keys == originalKeys)

        let word = try #require(buffer.lastWord())
        #expect(word.range == 0..<6)
        let replacement = try #require(
            converter.replacement(for: word, pair: Fixture.abcWin)
        )
        let replaced = buffer.replace(
            replacement.oldSegment,
            with: replacement.newKeys,
            ifRevision: buffer.revision
        )
        #expect(replaced)
        #expect(buffer.keys.map(\.text).joined() == "привет")

        let undo = replacement.undo(restoring: abc.id)
        let restored = buffer.replace(
            undo.oldSegment,
            with: undo.newKeys,
            ifRevision: buffer.revision
        )
        #expect(restored)
        #expect(buffer.keys == originalKeys)
    }

    @Test("Д-3.18 слово после другого слова: замена и отмена на ненулевом диапазоне")
    func wordAfterAnotherWordRoundTrip() throws {
        let originalKeys = typed("rfr ltkf", in: abc)
        var buffer = buffer(from: "rfr ltkf", in: abc)
        #expect(buffer.keys == originalKeys)

        let word = try #require(buffer.lastWord())
        #expect(word.range == 4..<8)
        let replacement = try #require(
            converter.replacement(for: word, pair: Fixture.abcWin)
        )
        #expect(replacement.range == 4..<8)
        let replaced = buffer.replace(
            replacement.oldSegment,
            with: replacement.newKeys,
            ifRevision: buffer.revision
        )
        #expect(replaced)
        #expect(buffer.keys.map(\.text).joined() == "rfr дела")

        let undo = replacement.undo(restoring: abc.id)
        let restored = buffer.replace(
            undo.oldSegment,
            with: undo.newKeys,
            ifRevision: buffer.revision
        )
        #expect(restored)
        #expect(buffer.keys == originalKeys)
    }
}
