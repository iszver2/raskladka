import Testing
import RaskladkaDomain
import RaskladkaTestSupport

@Suite("LayoutPair")
struct LayoutPairTests {
    @Test("Д-1.7 automatic составляет пару из включённых раскладок")
    func automatic() {
        let abc = Fixture.layout("ABC")
        let russianWin = Fixture.layout("RussianWin")
        let us = Fixture.layout("US")

        let pair = LayoutPair.automatic(from: [abc, russianWin])
        #expect(pair?.first.id == abc.id)
        #expect(pair?.second.id == russianWin.id)

        #expect(LayoutPair.automatic(from: [abc]) == nil)
        #expect(LayoutPair.automatic(from: [abc, us]) == nil)
    }

    @Test("Д-1.9 automatic предпочитает ABC и RussianWin, латинская всегда first")
    func automaticPreferences() {
        let abc = Fixture.layout("ABC")
        let us = Fixture.layout("US")
        let russian = Fixture.layout("Russian")
        let russianWin = Fixture.layout("RussianWin")

        let preferred = LayoutPair.automatic(from: [us, abc, russian, russianWin])
        #expect(preferred?.first.id == abc.id)
        #expect(preferred?.second.id == russianWin.id)

        let simple = LayoutPair.automatic(from: [us, russian])
        #expect(simple?.first.id == us.id)
        #expect(simple?.second.id == russian.id)

        // Латинская всегда first, даже если в списке стоит второй.
        let reversed = LayoutPair.automatic(from: [russianWin, abc])
        #expect(reversed?.first.id == abc.id)
        #expect(reversed?.second.id == russianWin.id)

        // Кириллица — RussianWin предпочтительнее Russian, независимо от порядка.
        let cyrillicPreference = LayoutPair.automatic(from: [russian, russianWin, us])
        #expect(cyrillicPreference?.first.id == us.id)
        #expect(cyrillicPreference?.second.id == russianWin.id)
    }

    @Test("Д-1.8 other(than:) и посторонний идентификатор")
    func otherThan() {
        let abc = Fixture.layout("ABC")
        let russianWin = Fixture.layout("RussianWin")
        let pair = Fixture.abcWin
        let stranger = LayoutID(rawValue: "com.example.Stranger")

        #expect(pair.other(than: abc.id).id == russianWin.id)
        #expect(pair.other(than: russianWin.id).id == abc.id)
        #expect(pair.other(than: stranger).id == abc.id)
    }

    @Test("поиск и проверка вхождения раскладки в пару")
    func lookupAndContains() {
        let abc = Fixture.layout("ABC")
        let russianWin = Fixture.layout("RussianWin")
        let pair = Fixture.abcWin
        let stranger = LayoutID(rawValue: "com.example.Stranger")

        #expect(pair.layout(abc.id)?.id == abc.id)
        #expect(pair.layout(russianWin.id)?.id == russianWin.id)
        #expect(pair.layout(stranger) == nil)
        #expect(pair.contains(abc.id))
        #expect(pair.contains(russianWin.id))
        #expect(!pair.contains(stranger))
    }

    @Test("manual требует ровно две разные включённые раскладки")
    func manual() {
        let abc = Fixture.layout("ABC")
        let russianWin = Fixture.layout("RussianWin")
        let enabled = [abc, russianWin]

        let pair = LayoutPair.manual(ids: [russianWin.id, abc.id], from: enabled)
        #expect(pair?.first.id == russianWin.id)
        #expect(pair?.second.id == abc.id)

        #expect(LayoutPair.manual(ids: [abc.id], from: enabled) == nil)
        #expect(LayoutPair.manual(ids: [abc.id, abc.id], from: enabled) == nil)
        #expect(LayoutPair.manual(ids: [abc.id, LayoutID(rawValue: "com.example.Stranger")], from: enabled) == nil)
    }
}
