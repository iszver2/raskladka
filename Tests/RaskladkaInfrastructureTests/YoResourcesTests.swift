import Foundation
import Testing
@testable import RaskladkaInfrastructure

@Suite("YoResources")
struct YoResourcesTests {
    @Test("loadSkipBeforeDot: комментарии, пустые строки, регистр")
    func loadsSkipBeforeDot() throws {
        let directory = try TestFiles.makeTemporaryDirectory()
        defer { TestFiles.remove(directory) }
        let url = directory.appendingPathComponent("skip.txt")
        let text = """
        # комментарий
        Мед

          МЕД   # пояснение
        \t
        точка
        """
        try Data(text.utf8).write(to: url)

        let loaded = YoResources.loadSkipBeforeDot(url: url)

        #expect(loaded == ["мед", "точка"])
    }

    @Test("loadSkipBeforeDot: файла нет → пустое множество")
    func missingFileIsEmpty() {
        let url = URL(fileURLWithPath: "/tmp/\(AppIdentity.bundleID).no-such-skip.txt")
        #expect(YoResources.loadSkipBeforeDot(url: url).isEmpty)
    }
}
