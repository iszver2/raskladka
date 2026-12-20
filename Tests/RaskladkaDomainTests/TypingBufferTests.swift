import Testing
import RaskladkaDomain
import RaskladkaTestSupport

private let abc = Fixture.layout("ABC")
private let russianWin = Fixture.layout("RussianWin")

private func makeBuffer(
    _ text: String,
    in layout: KeyboardLayout = Fixture.layout("ABC"),
    capacity: Int = 512
) -> TypingBuffer {
    var buffer = TypingBuffer(capacity: capacity)
    for key in typed(text, in: layout) {
        buffer.append(key)
    }
    return buffer
}

@Suite("TypingBuffer")
struct TypingBufferTests {
    @Test("Д-3.1 пустой буфер — слова нет")
    func emptyBufferHasNoWord() {
        #expect(TypingBuffer().lastWord() == nil)
    }

    @Test("Д-3.2 одно слово")
    func singleWord() {
        let segment = makeBuffer("ghbdtn").lastWord()

        #expect(segment?.keys.count == 6)
        #expect(segment?.range == 0..<6)
        #expect(segment?.text == "ghbdtn")
    }

    @Test("Д-3.3 хвостовые пробелы входят в сегмент")
    func trailingSpaces() {
        let oneSpace = makeBuffer("ghbdtn ").lastWord()
        #expect(oneSpace?.keys.count == 7)
        #expect(oneSpace?.range == 0..<7)
        #expect(oneSpace?.text == "ghbdtn ")

        let threeSpaces = makeBuffer("ghbdtn   ").lastWord()
        #expect(threeSpaces?.keys.count == 9)
        #expect(threeSpaces?.range == 0..<9)
        #expect(threeSpaces?.text == "ghbdtn   ")
    }

    @Test("Д-3.4 последнее слово из двух")
    func lastOfTwoWords() {
        let word = makeBuffer("rfr ltkf").lastWord()
        #expect(word?.range == 4..<8)
        #expect(word?.text == "ltkf")

        let withTrailingSpace = makeBuffer("rfr ltkf ").lastWord()
        #expect(withTrailingSpace?.range == 4..<9)
        #expect(withTrailingSpace?.text == "ltkf ")
    }

    @Test("Д-3.5 буфер из одних пробелов — слова нет")
    func onlySpacesHasNoWord() {
        #expect(makeBuffer("    ").lastWord() == nil)
    }

    @Test("Д-3.6 дефис и знаки препинания — часть слова")
    func punctuationIsPartOfWord() {
        let hyphen = makeBuffer("gj-heccrb").lastWord()
        #expect(hyphen?.keys.count == 9)
        #expect(hyphen?.text == "gj-heccrb")

        let punctuation = makeBuffer("k.,jdm").lastWord()
        #expect(punctuation?.keys.count == 6)
        #expect(punctuation?.text == "k.,jdm")
    }

    @Test("Д-3.7 removeLast на пустом буфере ничего не делает")
    func removeLastOnEmptyBuffer() {
        var buffer = TypingBuffer()
        let revision = buffer.revision

        buffer.removeLast()

        #expect(buffer.isEmpty)
        #expect(buffer.keys.isEmpty)
        #expect(buffer.revision == revision)
    }

    @Test("Д-3.8 при переполнении отбрасываются самые старые")
    func overflowDropsOldest() {
        let keys = typed("ghbdtn", in: abc)
        var buffer = TypingBuffer(capacity: 4)
        for key in keys {
            buffer.append(key)
        }

        #expect(buffer.keys.count == 4)
        #expect(buffer.keys.map(\.text) == ["b", "d", "t", "n"])
        #expect(buffer.hasUnknownPrefix)
    }

    @Test("Д-3.9 вытесненное начало слова не переводится, новое слово находится")
    func overflowHidesTruncatedWord() {
        var buffer = TypingBuffer(capacity: 4)
        for key in typed("ghbdtn", in: abc) {
            buffer.append(key)
        }
        #expect(buffer.hasUnknownPrefix)
        #expect(buffer.lastWord() == nil)

        for key in typed(" ab", in: abc) {
            buffer.append(key)
        }

        let segment = buffer.lastWord()
        #expect(segment?.range == 2..<4)
        #expect(segment?.text == "ab")
    }

    @Test("Д-3.10 reset снимает hasUnknownPrefix")
    func resetClearsUnknownPrefix() {
        var buffer = TypingBuffer(capacity: 4)
        for key in typed("ghbdtn", in: abc) {
            buffer.append(key)
        }
        #expect(buffer.hasUnknownPrefix)

        buffer.reset()
        #expect(!buffer.hasUnknownPrefix)
        #expect(buffer.isEmpty)

        // На пустом буфере с признаком reset тоже снимает его и увеличивает ревизию.
        var emptied = TypingBuffer(capacity: 1)
        let keys = typed("ab", in: abc)
        emptied.append(keys[0])
        emptied.append(keys[1])
        emptied.removeLast()
        #expect(emptied.isEmpty)
        #expect(emptied.hasUnknownPrefix)

        let revision = emptied.revision
        emptied.reset()

        #expect(!emptied.hasUnknownPrefix)
        #expect(emptied.revision > revision)
    }

    @Test("Д-3.11 revision растёт при append, removeLast, reset, replace")
    func revisionGrowsOnChange() throws {
        var buffer = makeBuffer("ab")
        let afterFirstAppends = buffer.revision
        #expect(afterFirstAppends > 0)

        let extra = typed("c", in: abc)
        try #require(extra.count == 1)
        buffer.append(extra[0])
        let afterAppend = buffer.revision
        #expect(afterAppend > afterFirstAppends)

        buffer.removeLast()
        let afterRemove = buffer.revision
        #expect(afterRemove > afterAppend)

        let segment = try #require(buffer.lastWord())
        let replacement = typed("йц", in: russianWin)
        #expect(replacement.count == segment.range.count)
        let replaced = buffer.replace(segment, with: replacement, ifRevision: buffer.revision)
        #expect(replaced)
        let afterReplace = buffer.revision
        #expect(afterReplace > afterRemove)

        buffer.apply(.none)
        #expect(buffer.revision == afterReplace)

        buffer.reset()
        #expect(buffer.revision > afterReplace)
        #expect(buffer.isEmpty)
    }

    @Test("Д-3.12 replace с верной ревизией заменяет ключи сегмента")
    func replaceReplacesKeys() throws {
        var buffer = makeBuffer("ghbdtn")
        let segment = try #require(buffer.lastWord())
        let replacement = typed("привет", in: russianWin)

        #expect(replacement.count == 6)
        let replaced = buffer.replace(segment, with: replacement, ifRevision: buffer.revision)
        #expect(replaced)
        #expect(buffer.keys.count == 6)
        #expect(buffer.keys.map(\.text) == ["п", "р", "и", "в", "е", "т"])
        #expect(buffer.keys.allSatisfy { $0.layout == russianWin.id })
    }

    @Test("Д-3.13 неверная ревизия, диапазон, длина или ключи ничего не меняют")
    func replaceValidation() throws {
        var buffer = makeBuffer("ghbdtn")
        let before = buffer
        let segment = try #require(buffer.lastWord())
        let replacement = typed("привет", in: russianWin)

        let staleRevision = buffer.replace(
            segment,
            with: replacement,
            ifRevision: buffer.revision &- 1
        )
        #expect(staleRevision == false)

        let three = typed("abc", in: abc)
        try #require(three.count == 3)
        try #require(replacement.count == 6)

        let outOfBoundsSegment = WordSegment(range: 5..<8, keys: three)
        let outOfBounds = buffer.replace(
            outOfBoundsSegment,
            with: three,
            ifRevision: buffer.revision
        )
        #expect(outOfBounds == false)

        // Настоящий сегмент; неверна только длина новых ключей.
        let shortReplacement = Array(replacement.dropLast())
        let wrongLength = buffer.replace(
            segment,
            with: shortReplacement,
            ifRevision: buffer.revision
        )
        #expect(wrongLength == false)
        #expect(buffer == before)

        let differentKeys = typed("йц", in: russianWin)
        let mismatchedSegment = WordSegment(range: 0..<2, keys: differentKeys)
        let mismatched = buffer.replace(
            mismatchedSegment,
            with: differentKeys,
            ifRevision: buffer.revision
        )
        #expect(mismatched == false)

        #expect(buffer == before)
    }

    @Test("Д-3.14 replace принимает только непустой хвостовой сегмент")
    func replaceRequiresTailSegment() throws {
        var buffer = makeBuffer("ab")
        let keys = typed("ab", in: abc)
        let before = buffer

        let head = WordSegment(range: 0..<1, keys: [keys[0]])
        let replacedHead = buffer.replace(head, with: [keys[0]], ifRevision: buffer.revision)
        #expect(replacedHead == false)

        let empty = WordSegment(range: 2..<2, keys: [])
        let replacedEmpty = buffer.replace(empty, with: [], ifRevision: buffer.revision)
        #expect(replacedEmpty == false)

        #expect(buffer == before)
    }

    @Test("Д-3.15 склейка соседних текстов в одну графему сбрасывает буфер")
    func graphemeMergeResets() {
        var buffer = TypingBuffer()
        buffer.append(
            TypedKey(
                stroke: KeyStroke(keyCode: KeyCode(rawValue: 14), level: .plain),
                text: "e",
                layout: abc.id
            )
        )
        buffer.append(
            TypedKey(
                stroke: KeyStroke(keyCode: KeyCode(rawValue: 14), level: .option),
                text: "\u{0301}",
                layout: abc.id
            )
        )

        #expect(buffer.isEmpty)
    }

    @Test("Д-3.19 markUnknownPrefix увеличивает ревизию и скрывает первое слово")
    func markUnknownPrefixHidesFirstWord() throws {
        var buffer = makeBuffer("ab")
        let revision = buffer.revision

        buffer.markUnknownPrefix()

        #expect(buffer.hasUnknownPrefix)
        #expect(buffer.revision > revision)
        #expect(buffer.keys.map(\.text).joined() == "ab")
        #expect(buffer.lastWord() == nil)

        for key in typed(" cd", in: abc) {
            buffer.append(key)
        }
        let segment = try #require(buffer.lastWord())
        #expect(segment.text == "cd")
    }

    @Test("Д-3.20 losesWordStart истинна только для потери буквы")
    func resetReasonLosesWordStart() {
        let losing: Set<BufferResetReason> = [
            .otherLayout, .unknownText, .mergedCharacters, .deadKey,
        ]
        for reason in BufferResetReason.allCases {
            #expect(reason.losesWordStart == losing.contains(reason))
        }
    }

    @Test("Д-3.16 isGraphemeSafe: одно нажатие — одна графема")
    func graphemeSafetyOfSegment() {
        let normal = WordSegment(range: 0..<2, keys: typed("ab", in: abc))
        #expect(normal.isGraphemeSafe)

        let composite = WordSegment(
            range: 0..<2,
            keys: [
                TypedKey(
                    stroke: KeyStroke(keyCode: KeyCode(rawValue: 14), level: .plain),
                    text: "e",
                    layout: abc.id
                ),
                TypedKey(
                    stroke: KeyStroke(keyCode: KeyCode(rawValue: 14), level: .option),
                    text: "\u{0301}",
                    layout: abc.id
                ),
            ]
        )
        #expect(!composite.isGraphemeSafe)
    }
}
