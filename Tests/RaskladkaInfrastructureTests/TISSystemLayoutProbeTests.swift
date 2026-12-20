import Foundation
import RaskladkaApplication
import RaskladkaDomain
import Testing

@testable import RaskladkaInfrastructure

@Suite("TISSystemLayoutProbe")
struct TISSystemLayoutProbeTests {
    private let a = LayoutID(rawValue: "a")
    private let b = LayoutID(rawValue: "b")

    @Test("ответ системы сразу попадает в кэш")
    func answerUpdatesCache() {
        let queue = DispatchQueue(label: "raskladka.test.probe.free")
        let cache = CurrentLayoutCache(current: a)
        let probe = TISSystemLayoutProbe(read: { [b] in b }, cache: cache, queue: queue)
        #expect(probe.currentLayout(waitingUpToMs: 1000) == b)
        #expect(cache.current == b)
    }

    @Test("система не знает раскладку: ответа нет, кэш не тронут")
    func unknownAnswerKeepsCache() {
        let queue = DispatchQueue(label: "raskladka.test.probe.unknown")
        let cache = CurrentLayoutCache(current: a)
        let probe = TISSystemLayoutProbe(read: { nil }, cache: cache, queue: queue)
        #expect(probe.currentLayout(waitingUpToMs: 1000) == nil)
        #expect(cache.current == a)
    }

    @Test("опоздавший ответ вызывающему не достаётся, но кэш обновляет в порядке очереди")
    func lateAnswerStillUpdatesCache() {
        let queue = DispatchQueue(label: "raskladka.test.probe.late")
        let cache = CurrentLayoutCache(current: a)
        let probe = TISSystemLayoutProbe(read: { [b] in b }, cache: cache, queue: queue)
        let gate = DispatchSemaphore(value: 0)
        let entered = DispatchSemaphore(value: 0)
        queue.async {
            entered.signal()
            gate.wait()
        }
        #expect(entered.wait(timeout: .now() + 2) == .success)

        #expect(probe.currentLayout(waitingUpToMs: 30) == nil)
        #expect(cache.current == a)

        // Более позднее событие той же очереди (как уведомление системы) пишет после
        // опоздавшего чтения и потому остаётся последним.
        let c = LayoutID(rawValue: "c")
        let seenBefore = LockedLayout()
        queue.async {
            seenBefore.set(cache.current)
            cache.set(c)
        }
        gate.signal()
        queue.sync {}
        #expect(seenBefore.value == b)
        #expect(cache.current == c)
    }
}

private final class LockedLayout: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: LayoutID?

    var value: LayoutID? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func set(_ id: LayoutID) {
        lock.lock()
        stored = id
        lock.unlock()
    }
}
