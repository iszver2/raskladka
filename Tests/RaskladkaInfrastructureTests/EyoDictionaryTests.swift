import Foundation
import Testing
import RaskladkaInfrastructure

@Suite("EyoDictionary")
struct EyoDictionaryTests {
    private static let sample = """
    # образец словаря
    ещё
    её
    зелён(ый|ая|)
    _киёв # город
    Ёлкин(|а|е)
    """

    @Test("Малый образец: слово, варианты, имя, _слово")
    func smallSample() {
        let dictionary = EyoDictionary(text: Self.sample)
        #expect(dictionary.count == 9)
        #expect(dictionary.restore("еще") == "ещё")
        #expect(dictionary.restore("Еще") == "Ещё")
        #expect(dictionary.restore("ЕЩЕ") == "ЕЩЁ")
        #expect(dictionary.restore("ее") == "её")
        #expect(dictionary.restore("Ее") == "Её")
        #expect(dictionary.restore("ЕЕ") == "ЕЁ")
        #expect(dictionary.restore("зеленый") == "зелёный")
        #expect(dictionary.restore("зеленая") == "зелёная")
        #expect(dictionary.restore("зелен") == "зелён")
        #expect(dictionary.restore("Елкин") == "Ёлкин")
        #expect(dictionary.restore("ЕЛКИН") == "ЁЛКИН")
        #expect(dictionary.restore("елкин") == nil)
        #expect(dictionary.restore("киев") == "киёв")
        #expect(dictionary.restore("Киев") == nil)
        #expect(dictionary.restore("КИЕВ") == nil)
        #expect(dictionary.restore("ещё") == nil)
        #expect(dictionary.restore("Ёлкин") == nil)
        #expect(dictionary.restore("кот") == nil)
    }

    @Test("Настоящий словарь")
    func realDictionary() throws {
        let url = Self.packageRoot().appendingPathComponent("Resources/Yo/safe.txt")
        let dictionary = try #require(EyoDictionary(contentsOf: url))
        #expect(dictionary.count > 100_000)
        #expect(dictionary.restore("еще") == "ещё")
        #expect(dictionary.restore("ее") == "её")
        #expect(dictionary.restore("зеленый") == "зелёный")
        #expect(dictionary.restore("все") == nil)
        #expect(dictionary.restore("небо") == nil)
    }

    @Test("Несуществующий файл — nil")
    func missingFile() {
        let url = URL(fileURLWithPath: "/tmp/\(AppIdentity.bundleID).no-such-yo-dictionary.txt")
        #expect(EyoDictionary(contentsOf: url) == nil)
    }

    private static func packageRoot(filePath: String = #filePath) -> URL {
        let fileURL: URL
        if filePath.hasPrefix("/") {
            fileURL = URL(fileURLWithPath: filePath)
        } else {
            fileURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent(filePath)
        }
        return fileURL.deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
