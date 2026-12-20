import Foundation
import RaskladkaInfrastructure
import Testing

@Test("И-10: одновременно работает один экземпляр")
func singleInstanceLock() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    let url = directory.appendingPathComponent("raskladka.lock")
    let first = SingleInstanceLock(url: url)
    let second = SingleInstanceLock(url: url)

    #expect(first.acquire())
    #expect(!second.acquire())

    first.release()
    #expect(second.acquire())

    second.release()
}
