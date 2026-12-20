import Testing
import RaskladkaApplication
import RaskladkaInfrastructure

@Suite("SystemSpellChecker")
struct SystemSpellCheckerTests {
    @Test("Проверка слов и варианты через NSSpellChecker")
    func checksWords() {
        let checker = SystemSpellChecker()
        #expect(checker.isWord("привет", language: .russian))
        #expect(!checker.isWord("ghbdtn", language: .english))
        #expect(checker.guesses("попросл", language: .russian).contains("попросил"))
    }
}
