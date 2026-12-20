import Foundation
import Testing
import RaskladkaApplication
import RaskladkaInfrastructure

@Suite("AutoResources")
struct AutoResourcesTests {
    @Test("prepare с выключенными функциями ничего не грузит")
    func disabledDoesNothing() {
        let resources = AutoResources(resourceDirectory: Self.yoDirectory())
        resources.prepare(for: Settings())
        Thread.sleep(forTimeInterval: 0.1)
        #expect(resources.yoLookup() == nil)
    }

    @Test("список коротких слов загружается при создании")
    func loadsShortWords() {
        let resourcesRoot = Self.yoDirectory().deletingLastPathComponent()
        let resources = AutoResources(resourceDirectory: resourcesRoot)
        #expect(resources.shortWords.contains("что"))
        #expect(resources.shortWords.contains("the"))
        #expect(!resources.shortWords.contains("#"))
    }

    @Test("prepare с autoYo загружает словарь в фоне, и «еще» становится «ещё»")
    func loadsYoDictionary() throws {
        let resources = AutoResources(resourceDirectory: Self.yoDirectory())
        #expect(resources.skipBeforeDot.contains("мед"))
        #expect(resources.yoLookup() == nil)

        var settings = Settings()
        settings.autoYo = true
        resources.prepare(for: settings)

        let deadline = Date().addingTimeInterval(5)
        var lookup = resources.yoLookup()
        while lookup == nil, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
            lookup = resources.yoLookup()
        }
        let yo = try #require(lookup)
        #expect(yo.restore("еще") == "ещё")
    }

    private static func yoDirectory(filePath: String = #filePath) -> URL {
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
            .appendingPathComponent("Resources/Yo")
    }
}
