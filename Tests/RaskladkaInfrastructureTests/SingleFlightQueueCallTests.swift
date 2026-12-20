import Foundation
import RaskladkaInfrastructure
import Testing

private final class LaunchCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func increment() {
        lock.lock()
        storage += 1
        lock.unlock()
    }
}

@Suite("SingleFlightQueueCall")
struct SingleFlightQueueCallTests {
    @Test("свободная очередь возвращает значение")
    func freeQueueReturnsValue() {
        let queue = DispatchQueue(label: "raskladka.test.singleflight.free")
        let call = SingleFlightQueueCall<Int>(queue: queue)
        let value = call.run(limitMs: 1000) { 42 }
        #expect(value == 42)
    }

    @Test("занятая очередь дольше предела даёт nil в пределах от предела до предела + 150 мс")
    func busyQueueTimesOut() {
        let queue = DispatchQueue(label: "raskladka.test.singleflight.busy")
        let call = SingleFlightQueueCall<Int>(queue: queue)
        let gate = DispatchSemaphore(value: 0)
        let entered = DispatchSemaphore(value: 0)
        queue.async {
            entered.signal()
            gate.wait()
        }
        #expect(entered.wait(timeout: .now() + 2) == .success)

        let limitMs = 50
        let started = DispatchTime.now().uptimeNanoseconds
        let value = call.run(limitMs: limitMs) { 7 }
        let elapsed = DispatchTime.now().uptimeNanoseconds - started

        #expect(value == nil)
        #expect(elapsed >= UInt64(limitMs) * 1_000_000)
        #expect(elapsed < UInt64(limitMs + 150) * 1_000_000)

        gate.signal()
        queue.sync {}
    }

    @Test("пока первая работа не выполнилась, второй вызов сразу nil и его работа не запускается")
    func pendingWorkBlocksSecondCallAndDropsLateResult() {
        let queue = DispatchQueue(label: "raskladka.test.singleflight.pending")
        let call = SingleFlightQueueCall<Int>(queue: queue)
        let gate = DispatchSemaphore(value: 0)
        let entered = DispatchSemaphore(value: 0)
        queue.async {
            entered.signal()
            gate.wait()
        }
        #expect(entered.wait(timeout: .now() + 2) == .success)

        let firstLaunches = LaunchCounter()
        let secondLaunches = LaunchCounter()
        let first = call.run(limitMs: 30) {
            firstLaunches.increment()
            return 7
        }
        #expect(first == nil)

        let started = DispatchTime.now().uptimeNanoseconds
        let second = call.run(limitMs: 1000) {
            secondLaunches.increment()
            return 8
        }
        let elapsed = DispatchTime.now().uptimeNanoseconds - started

        #expect(second == nil)
        #expect(elapsed < 10_000_000)

        gate.signal()
        queue.sync {}

        #expect(firstLaunches.value == 1)
        #expect(secondLaunches.value == 0)

        let third = call.run(limitMs: 1000) { 99 }
        #expect(third == 99)
    }
}
