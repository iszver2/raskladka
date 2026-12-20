import Foundation
import Testing
import RaskladkaInfrastructure

/// Потокобезопасный журнал выполненных работ.
/// `@unchecked Sendable`: состояние под `NSLock`.
private final class WorkRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Int] = []

    var values: [Int] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func record(_ value: Int) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }
}

@Suite("LatestOnlyScheduler")
struct LatestOnlySchedulerTests {
    @Test("Пока первая работа выполняется, новая вытесняет ждущую")
    func latestReplacesPending() {
        let scheduler = LatestOnlyScheduler()
        let recorder = WorkRecorder()
        let firstStarted = DispatchSemaphore(value: 0)
        let releaseFirst = DispatchSemaphore(value: 0)
        let thirdDone = DispatchSemaphore(value: 0)

        scheduler.submitLatest {
            recorder.record(1)
            firstStarted.signal()
            releaseFirst.wait()
        }
        #expect(firstStarted.wait(timeout: .now() + 5) == .success)

        scheduler.submitLatest {
            recorder.record(2)
        }
        scheduler.submitLatest {
            recorder.record(3)
            thirdDone.signal()
        }

        releaseFirst.signal()
        #expect(thirdDone.wait(timeout: .now() + 5) == .success)
        #expect(recorder.values == [1, 3])
    }
}
