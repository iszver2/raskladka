import Foundation
import Testing
import RaskladkaApplication
import RaskladkaDomain
import RaskladkaTestSupport

private let abc = Fixture.layout("ABC")
private let russianWin = Fixture.layout("RussianWin")
private let pair = Fixture.abcWin

private func spellKey(_ word: String, _ language: SpellLanguage) -> String {
    "\(language.rawValue)|\(word)"
}

private struct FakeSpell: SpellChecking, Sendable {
    let trueWords: Set<String>
    let guessesTable: [String: [String]]

    init(
        words: [(String, SpellLanguage)] = [],
        guesses: [(String, SpellLanguage, [String])] = []
    ) {
        var wordsSet = Set<String>()
        for (word, language) in words {
            wordsSet.insert(spellKey(word, language))
        }
        var table: [String: [String]] = [:]
        for (word, language, variants) in guesses {
            table[spellKey(word, language)] = variants
        }
        self.trueWords = wordsSet
        self.guessesTable = table
    }

    func isWord(_ text: String, language: SpellLanguage) -> Bool {
        trueWords.contains(spellKey(text, language))
    }

    func guesses(_ word: String, language: SpellLanguage) -> [String] {
        guessesTable[spellKey(word, language)] ?? []
    }
}

private struct FakeYo: YoLookup, Sendable {
    let table: [String: String]

    func restore(_ word: String) -> String? {
        table[word]
    }
}

private func makeSegment(_ text: String, in layout: KeyboardLayout = russianWin) -> WordSegment {
    let keys = typed(text, in: layout)
    return WordSegment(range: 0..<keys.count, keys: keys)
}

private func makeQuery(
    segment: WordSegment,
    settings: Settings,
    precededBySpaceInBuffer: Bool = true
) -> AutoQuery {
    AutoQuery(
        segment: segment,
        epoch: 1,
        bufferRevision: 1,
        pair: pair,
        currentLayout: segment.keys.first?.layout,
        frontmostBundleID: "com.example.app",
        settings: settings,
        precededBySpaceInBuffer: precededBySpaceInBuffer
    )
}

private func makeAdvisor(
    spell: FakeSpell,
    yo: FakeYo? = nil,
    skipBeforeDot: Set<String> = [],
    shortWords: Set<String> = [],
    exceptions: SessionExceptions = SessionExceptions()
) -> AutoCorrectionAdvisor {
    AutoCorrectionAdvisor(
        spell: spell,
        yo: {
            guard let yo else { return nil }
            return yo
        },
        skipBeforeDot: skipBeforeDot,
        shortWords: shortWords,
        exceptions: exceptions
    )
}

private func switchSettings() -> Settings {
    var settings = Settings()
    settings.autoSwitchLayout = true
    return settings
}

private func typoSettings() -> Settings {
    var settings = Settings()
    settings.autoFixTypos = true
    return settings
}

private func yoSetting() -> Settings {
    var settings = Settings()
    settings.autoYo = true
    return settings
}

@Suite("AutoCorrectionAdvisor: автопереключение")
struct AdvisorSwitchTests {
    @Test("ghbdtn → привет")
    func switchesLayout() throws {
        let segment = makeSegment("ghbdtn ", in: abc)
        let expected = try #require(
            TypedWordConversion().replacement(for: segment, pair: pair)
        )
        let spell = FakeSpell(words: [("привет", .russian)])
        let advisor = makeAdvisor(spell: spell)

        let decision = advisor.advise(makeQuery(segment: segment, settings: switchSettings()))

        #expect(decision == .switchLayout(expected, originalCore: "ghbdtn"))
        #expect(expected.insertText == "привет ")
    }

    @Test("ghbdtn? → привет,")
    func switchesWithTrailingPunctuation() throws {
        let segment = makeSegment("ghbdtn? ", in: abc)
        let expected = try #require(
            TypedWordConversion().replacement(for: segment, pair: pair)
        )
        let spell = FakeSpell(words: [("привет", .russian)])
        let advisor = makeAdvisor(spell: spell)

        let decision = advisor.advise(makeQuery(segment: segment, settings: switchSettings()))

        #expect(decision == .switchLayout(expected, originalCore: "ghbdtn"))
        #expect(expected.insertText == "привет, ")
    }

    @Test("слово верно в исходной раскладке → nil")
    func refusesCorrectTypedWord() {
        let segment = makeSegment("ghbdtn ", in: abc)
        let spell = FakeSpell(words: [
            ("ghbdtn", .english),
            ("привет", .russian),
        ])
        let advisor = makeAdvisor(spell: spell)

        #expect(
            advisor.advise(makeQuery(segment: segment, settings: switchSettings())) == nil
        )
    }

    @Test("переведённое не слово → nil")
    func refusesNonWordConversion() {
        let segment = makeSegment("ghbdtn ", in: abc)
        let spell = FakeSpell()
        let advisor = makeAdvisor(spell: spell)

        #expect(
            advisor.advise(makeQuery(segment: segment, settings: switchSettings())) == nil
        )
    }

    @Test("ядро короче 3 → nil")
    func refusesShortCore() {
        let segment = makeSegment("ok ", in: abc)
        let spell = FakeSpell(words: [
            ("щл", .russian),
        ])
        let advisor = makeAdvisor(spell: spell)

        #expect(
            advisor.advise(makeQuery(segment: segment, settings: switchSettings())) == nil
        )
    }

    @Test("трёхбуквенное слово из списка частых → переключение")
    func switchesCommonShortWord() throws {
        let segment = makeSegment("xnj ", in: abc)
        let expected = try #require(
            TypedWordConversion().replacement(for: segment, pair: pair)
        )
        let spell = FakeSpell(words: [("что", .russian)])
        let advisor = makeAdvisor(spell: spell, shortWords: ["что"])

        let decision = advisor.advise(makeQuery(segment: segment, settings: switchSettings()))

        #expect(decision == .switchLayout(expected, originalCore: "xnj"))
        #expect(expected.insertText == "что ")
    }

    @Test("трёхбуквенное слово не из списка частых → nil")
    func refusesNonCommonShortWord() {
        let segment = makeSegment("tls ", in: abc)
        let spell = FakeSpell(words: [("еды", .russian)])
        let advisor = makeAdvisor(spell: spell, shortWords: ["что"])

        #expect(
            advisor.advise(makeQuery(segment: segment, settings: switchSettings())) == nil
        )
    }

    @Test("исключение сеанса → nil")
    func refusesException() {
        let segment = makeSegment("ghbdtn ", in: abc)
        let spell = FakeSpell(words: [("привет", .russian)])
        let exceptions = SessionExceptions()
        exceptions.add("ghbdtn")
        let advisor = makeAdvisor(spell: spell, exceptions: exceptions)

        #expect(
            advisor.advise(makeQuery(segment: segment, settings: switchSettings())) == nil
        )
    }

    @Test("функция выключена → nil")
    func refusesWhenDisabled() {
        let segment = makeSegment("ghbdtn ", in: abc)
        let spell = FakeSpell(words: [("привет", .russian)])
        let advisor = makeAdvisor(spell: spell)

        #expect(
            advisor.advise(makeQuery(segment: segment, settings: Settings())) == nil
        )
    }

    @Test("цифры в куске → nil")
    func refusesDigits() {
        let segment = makeSegment("ghbdtn123 ", in: abc)
        let spell = FakeSpell(words: [
            ("ghbdtn123", .english),
            ("привет123", .russian),
        ])
        let advisor = makeAdvisor(spell: spell)

        #expect(
            advisor.advise(makeQuery(segment: segment, settings: switchSettings())) == nil
        )
    }

    @Test("смешанные раскладки в сегменте → nil")
    func refusesMixedLayouts() {
        var keys = typed("ghbdtn ", in: abc)
        let first = keys[0]
        keys[0] = TypedKey(
            stroke: first.stroke,
            text: first.text,
            layout: russianWin.id,
            origin: first.origin
        )
        let segment = WordSegment(range: 0..<keys.count, keys: keys)
        let spell = FakeSpell(words: [("привет", .russian)])
        let advisor = makeAdvisor(spell: spell)

        #expect(
            advisor.advise(makeQuery(segment: segment, settings: switchSettings())) == nil
        )
    }

    @Test("literal-клавиша → nil")
    func refusesLiteralKey() {
        var keys = typed("ghbdtn ", in: abc)
        let first = keys[0]
        keys[0] = TypedKey(
            stroke: first.stroke,
            text: first.text,
            layout: first.layout,
            origin: .literal
        )
        let segment = WordSegment(range: 0..<keys.count, keys: keys)
        let spell = FakeSpell(words: [("привет", .russian)])
        let advisor = makeAdvisor(spell: spell)

        #expect(
            advisor.advise(makeQuery(segment: segment, settings: switchSettings())) == nil
        )
    }

    @Test("два хвостовых пробела → nil")
    func refusesTwoSpaces() {
        let segment = makeSegment("ghbdtn  ", in: abc)
        let spell = FakeSpell(words: [("привет", .russian)])
        let advisor = makeAdvisor(spell: spell)

        #expect(
            advisor.advise(makeQuery(segment: segment, settings: switchSettings())) == nil
        )
    }
}

@Suite("AutoCorrectionAdvisor: опечатка")
struct AdvisorTypoTests {
    @Test("попросл → попросил")
    func fixesOmission() throws {
        let segment = makeSegment("попросл ")
        let spell = FakeSpell(
            words: [("попросил", .russian)],
            guesses: [("попросл", .russian, ["попросил", "попорол"])]
        )
        let advisor = makeAdvisor(spell: spell)
        let correction = try #require(
            TextCorrection(
                expectedText: "попросл ",
                insertText: "попросил ",
                switchTo: nil,
                restoreLayout: nil,
                kinds: [.typo]
            )
        )

        let decision = advisor.advise(makeQuery(segment: segment, settings: typoSettings()))

        #expect(decision == .text(correction, kind: .typo, originalCore: "попросл"))
    }

    @Test("с краями пунктуации")
    func fixesWithPunctuation() throws {
        let segment = makeSegment("(попросл), ")
        let spell = FakeSpell(
            words: [("попросил", .russian)],
            guesses: [("попросл", .russian, ["попросил"])]
        )
        let advisor = makeAdvisor(spell: spell)
        let correction = try #require(
            TextCorrection(
                expectedText: "(попросл), ",
                insertText: "(попросил), ",
                switchTo: nil,
                restoreLayout: nil,
                kinds: [.typo]
            )
        )

        let decision = advisor.advise(makeQuery(segment: segment, settings: typoSettings()))

        #expect(decision == .text(correction, kind: .typo, originalCore: "попросл"))
    }

    @Test("слово верно → nil")
    func refusesCorrectWord() {
        let segment = makeSegment("попросл ")
        let spell = FakeSpell(
            words: [("попросл", .russian)],
            guesses: [("попросл", .russian, ["попросил"])]
        )
        let advisor = makeAdvisor(spell: spell)

        #expect(
            advisor.advise(makeQuery(segment: segment, settings: typoSettings())) == nil
        )
    }

    @Test("исключение → nil")
    func refusesException() {
        let segment = makeSegment("попросл ")
        let spell = FakeSpell(
            words: [("попросил", .russian)],
            guesses: [("попросл", .russian, ["попросил"])]
        )
        let exceptions = SessionExceptions()
        exceptions.add("Попросл")
        let advisor = makeAdvisor(spell: spell, exceptions: exceptions)

        #expect(
            advisor.advise(makeQuery(segment: segment, settings: typoSettings())) == nil
        )
    }

    @Test("исправленное не слово → nil")
    func refusesNonWordCandidate() {
        let segment = makeSegment("попросл ")
        let spell = FakeSpell(
            guesses: [("попросл", .russian, ["попросил"])]
        )
        let advisor = makeAdvisor(spell: spell)

        #expect(
            advisor.advise(makeQuery(segment: segment, settings: typoSettings())) == nil
        )
    }
}

@Suite("AutoCorrectionAdvisor: ёфикация")
struct AdvisorYoTests {
    @Test("еще → ещё")
    func restoresYo() throws {
        let segment = makeSegment("еще ")
        let spell = FakeSpell()
        let advisor = makeAdvisor(spell: spell, yo: FakeYo(table: ["еще": "ещё"]))
        let correction = try #require(
            TextCorrection(
                expectedText: "еще ",
                insertText: "ещё ",
                switchTo: nil,
                restoreLayout: nil,
                kinds: [.yo]
            )
        )

        let decision = advisor.advise(makeQuery(segment: segment, settings: yoSetting()))

        #expect(decision == .text(correction, kind: .yo, originalCore: "еще"))
    }

    @Test("Еще, → Ещё,")
    func restoresYoWithPunctuation() throws {
        let segment = makeSegment("Еще, ")
        let spell = FakeSpell()
        let advisor = makeAdvisor(spell: spell, yo: FakeYo(table: ["Еще": "Ещё"]))
        let correction = try #require(
            TextCorrection(
                expectedText: "Еще, ",
                insertText: "Ещё, ",
                switchTo: nil,
                restoreLayout: nil,
                kinds: [.yo]
            )
        )

        let decision = advisor.advise(makeQuery(segment: segment, settings: yoSetting()))

        #expect(decision == .text(correction, kind: .yo, originalCore: "еще"))
    }

    @Test("словарь не загружен → nil")
    func silentWithoutDictionary() {
        let segment = makeSegment("еще ")
        let spell = FakeSpell()
        let advisor = makeAdvisor(spell: spell, yo: nil)

        #expect(
            advisor.advise(makeQuery(segment: segment, settings: yoSetting())) == nil
        )
    }

    @Test("сокращение перед точкой не ёфицируется")
    func skipsBeforeDot() throws {
        let spell = FakeSpell()
        let fakeYo = FakeYo(table: ["мед": "мёд"])
        let advisor = makeAdvisor(
            spell: spell,
            yo: fakeYo,
            skipBeforeDot: ["мед"]
        )

        #expect(
            advisor.advise(
                makeQuery(segment: makeSegment("мед. "), settings: yoSetting())
            ) == nil
        )

        let correction = try #require(
            TextCorrection(
                expectedText: "мед ",
                insertText: "мёд ",
                switchTo: nil,
                restoreLayout: nil,
                kinds: [.yo]
            )
        )
        let decision = advisor.advise(
            makeQuery(segment: makeSegment("мед "), settings: yoSetting())
        )
        #expect(decision == .text(correction, kind: .yo, originalCore: "мед"))
    }

    @Test("латиница не ёфицируется")
    func skipsLatin() {
        let segment = makeSegment("hello ", in: abc)
        let spell = FakeSpell()
        let advisor = makeAdvisor(spell: spell, yo: FakeYo(table: ["hello": "hёllo"]))

        #expect(
            advisor.advise(makeQuery(segment: segment, settings: yoSetting())) == nil
        )
    }

    @Test("порядок правил: опечатка раньше ёфикации")
    func typoBeforeYo() throws {
        let segment = makeSegment("попросл ")
        let spell = FakeSpell(
            words: [("попросил", .russian)],
            guesses: [("попросл", .russian, ["попросил"])]
        )
        let advisor = makeAdvisor(
            spell: spell,
            yo: FakeYo(table: ["попросл": "попросёл"])
        )
        var settings = Settings()
        settings.autoFixTypos = true
        settings.autoYo = true

        let decision = advisor.advise(makeQuery(segment: segment, settings: settings))

        #expect(decision?.kind == .typo)
        #expect(decision?.originalCore == "попросл")
        if case .text(let correction, _, _) = decision {
            #expect(correction.insertText == "попросил ")
        } else {
            Issue.record("ожидалась текстовая замена")
        }
    }
}
