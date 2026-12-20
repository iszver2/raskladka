import Testing
import RaskladkaApplication

@Suite("SessionExceptions")
struct SessionExceptionsTests {
    @Test("регистр не важен")
    func caseInsensitive() {
        let exceptions = SessionExceptions()
        exceptions.add("Слово")
        #expect(exceptions.contains("слово"))
        #expect(exceptions.contains("СЛОВО"))
        #expect(exceptions.contains("СлОвО"))
        #expect(exceptions.count == 1)
    }

    @Test("вытеснение сверх 500")
    func evictsOldest() {
        let exceptions = SessionExceptions()
        for index in 0..<501 {
            exceptions.add("word\(index)")
        }
        #expect(exceptions.count == 500)
        #expect(!exceptions.contains("word0"))
        #expect(exceptions.contains("word1"))
        #expect(exceptions.contains("word500"))
    }
}
