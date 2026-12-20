import Foundation
import Testing
import RaskladkaApplication

private final class JournalTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: TimeInterval

    init(start: TimeInterval) {
        self.current = start
    }

    func nextDate() -> Date {
        lock.lock()
        defer { lock.unlock() }
        let date = Date(timeIntervalSince1970: current)
        current += 1
        return date
    }
}

@Suite("Журнал событий")
struct EventJournalTests {
    @Test("записи возвращаются от старых к новым с временем из часов")
    func entriesUseOrderAndClock() {
        let next = FakeEventLog()
        let clock = JournalTestClock(start: 1000)
        let journal = EventJournal(next: next, capacity: 10, now: { clock.nextDate() })

        journal.record(.nothingSelected)
        journal.record(.wordAborted)
        journal.record(.operationTimedOut)

        let entries = journal.entries()
        #expect(entries.map(\.event) == [.nothingSelected, .wordAborted, .operationTimedOut])
        #expect(entries.map(\.date) == [
            Date(timeIntervalSince1970: 1000),
            Date(timeIntervalSince1970: 1001),
            Date(timeIntervalSince1970: 1002),
        ])
    }

    @Test("сверх capacity вытесняются самые старые, capacity меньше 1 равна 1")
    func evictsOldest() {
        let journal = EventJournal(next: nil, capacity: 3, now: { Date(timeIntervalSince1970: 0) })
        journal.record(.wordAborted)
        journal.record(.wordPartial)
        journal.record(.selectionPartial)
        journal.record(.nothingSelected)

        #expect(journal.entries().map(\.event) == [
            .wordPartial,
            .selectionPartial,
            .nothingSelected,
        ])

        let tiny = EventJournal(next: nil, capacity: 0, now: { Date(timeIntervalSince1970: 0) })
        tiny.record(.wordAborted)
        tiny.record(.wordPartial)
        #expect(tiny.entries().map(\.event) == [.wordPartial])
    }

    @Test("clear опустошает журнал")
    func clearRemovesEntries() {
        let journal = EventJournal(next: nil, capacity: 10, now: { Date(timeIntervalSince1970: 0) })
        journal.record(.wordAborted)
        journal.record(.wordPartial)

        journal.clear()

        #expect(journal.entries().isEmpty)
    }

    @Test("каждое событие доходит до next, включая вытесненные")
    func forwardsEveryEventToNext() {
        let next = FakeEventLog()
        let journal = EventJournal(next: next, capacity: 2, now: { Date(timeIntervalSince1970: 0) })
        let events: [LogEvent] = [
            .wordAborted,
            .wordPartial,
            .selectionPartial,
            .nothingSelected,
        ]

        for event in events {
            journal.record(event)
        }

        #expect(journal.entries().map(\.event) == [.selectionPartial, .nothingSelected])
        #expect(next.events == events)
    }

    @Test("next == nil не роняет запись")
    func nilNext() {
        let journal = EventJournal(next: nil, capacity: 2, now: { Date(timeIntervalSince1970: 0) })
        journal.record(.nothingSelected)
        #expect(journal.entries().map(\.event) == [.nothingSelected])
    }

    @Test("четыре потока по 200 записей при capacity 1000 дают 800 записей")
    func concurrentRecords() {
        let next = FakeEventLog()
        let journal = EventJournal(next: next, capacity: 1000, now: { Date(timeIntervalSince1970: 0) })
        let group = DispatchGroup()

        for thread in 0..<4 {
            DispatchQueue.global().async(group: group) {
                for index in 0..<200 {
                    journal.record(.heldInputDiscarded(count: thread * 200 + index))
                }
            }
        }
        group.wait()

        #expect(journal.entries().count == 800)
        #expect(next.events.count == 800)
    }
}
