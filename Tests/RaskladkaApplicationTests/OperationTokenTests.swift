import Foundation
import Testing
import RaskladkaApplication

@Suite("OperationToken")
struct OperationTokenTests {
    @Test("OperationToken: отмена из другого потока видна здесь")
    func cancelFromOtherThread() {
        let token = OperationToken()
        #expect(!token.isCancelled)

        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            token.cancel()
            token.cancel()
            done.signal()
        }
        #expect(done.wait(timeout: .now() + 5) == .success)
        #expect(token.isCancelled)
    }

    @Test("OperationToken: отмена здесь видна в другом потоке")
    func cancelSeenByOtherThread() {
        let token = OperationToken()
        let seen = DispatchSemaphore(value: 0)

        DispatchQueue.global().async {
            while !token.isCancelled {
                Thread.sleep(forTimeInterval: 0.001)
            }
            seen.signal()
        }

        token.cancel()
        #expect(seen.wait(timeout: .now() + 5) == .success)
        #expect(token.isCancelled)
    }
}
