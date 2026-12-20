import Foundation
import RaskladkaInfrastructure
import Testing

/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class FlagBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }
}

@Suite("FinalReleaseGate")
struct FinalReleaseGateTests {
    @Test("застрявшее завершающее задание не держит остановку дольше срока")
    func stuckWorkTimesOutAndBlocksRestart() {
        let gate = FinalReleaseGate()
        #expect(gate.isComplete)

        let queue = DispatchQueue(label: "raskladka.test.final-release")
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let workDone = DispatchSemaphore(value: 0)

        let finished = gate.run(timeoutMs: 50, on: queue) {
            started.signal()
            _ = release.wait(timeout: .now() + 5)
            workDone.signal()
        }

        // Время вышло: остановка продолжается, но задание ещё выполняется.
        #expect(!finished)
        #expect(started.wait(timeout: .now() + 1) == .success)
        #expect(!gate.isComplete)

        // Повторное задание, пока предыдущее не закончилось, не ставится.
        let secondRan = FlagBox()
        let second = gate.run(timeoutMs: 1000, on: queue) {
            secondRan.set()
        }
        #expect(!second)
        #expect(!secondRan.isSet)

        release.signal()
        #expect(workDone.wait(timeout: .now() + 5) == .success)

        let deadline = Date().addingTimeInterval(5)
        while !gate.isComplete, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.005)
        }
        #expect(gate.isComplete)

        // После завершения старого задания новое разрешено.
        #expect(gate.run(timeoutMs: 1000, on: queue) {})
        #expect(gate.isComplete)
    }
}
