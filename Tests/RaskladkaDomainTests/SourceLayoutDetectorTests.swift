import Testing
import RaskladkaDomain
import RaskladkaTestSupport

private let abc = Fixture.layout("ABC")
private let russianWin = Fixture.layout("RussianWin")
private let detector = SourceLayoutDetector()

@Suite("SourceLayoutDetector")
struct SourceLayoutDetectorTests {
    @Test("Д-5.1 латинское слово — ABC")
    func latinWord() {
        let layout = detector.detect(text: "ghbdtn", pair: Fixture.abcWin, current: nil)
        #expect(layout.id == abc.id)
    }

    @Test("Д-5.2 русское слово — «Русская – ПК»")
    func cyrillicWord() {
        let layout = detector.detect(text: "руддщ", pair: Fixture.abcWin, current: nil)
        #expect(layout.id == russianWin.id)
    }

    @Test("Д-5.3 смешанный текст — по большинству собственных символов")
    func mixedTextCountsCharacters() {
        let layout = detector.detect(text: "ghbdtn мир", pair: Fixture.abcWin, current: nil)
        #expect(layout.id == abc.id)
    }

    @Test("Д-5.4 ничьи символы — текущая раскладка из пары")
    func sharedCharactersUseCurrentLayout() {
        let layout = detector.detect(text: "12345 !!", pair: Fixture.abcWin, current: russianWin.id)
        #expect(layout.id == russianWin.id)
    }

    @Test("Д-5.5 ничьи символы и текущая вне пары — первая раскладка")
    func sharedCharactersWithoutCurrentUseFirst() {
        let foreign = LayoutID(rawValue: "com.apple.keylayout.Russian")

        let outside = detector.detect(text: "12345 !!", pair: Fixture.abcWin, current: foreign)
        #expect(outside.id == abc.id)

        let absent = detector.detect(text: "12345 !!", pair: Fixture.abcWin, current: nil)
        #expect(absent.id == abc.id)
    }

    @Test("Д-5.6 пустая строка — текущая раскладка")
    func emptyTextUsesCurrentLayout() {
        let layout = detector.detect(text: "", pair: Fixture.abcWin, current: abc.id)
        #expect(layout.id == abc.id)
    }

    @Test("Д-5.7 остальные символы не перевешивают: равенство решает текущая раскладка")
    func latinLetterIsNotCyrillic() {
        // По собственной букве у каждой раскладки: равенство, значит решает текущая.
        let currentRussian = detector.detect(text: "dф", pair: Fixture.abcWin, current: russianWin.id)
        #expect(currentRussian.id == russianWin.id)

        // Если бы латинская «d» считалась русской из-за уровня Option, победила бы «Русская – ПК»
        // и при текущей ABC.
        let currentLatin = detector.detect(text: "dф", pair: Fixture.abcWin, current: abc.id)
        #expect(currentLatin.id == abc.id)
    }

    @Test("Д-5.8 составной Character не считается символом раскладки")
    func compositeCharacterIsIgnored() {
        // «и» + U+0306 канонически равно русской «й»; без исключения победила бы RussianWin.
        let layout = detector.detect(
            text: "и\u{0306}",
            pair: Fixture.abcWin,
            current: nil
        )
        #expect(layout.id == abc.id)
    }
}
