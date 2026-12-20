import Foundation

/// Запись журнала: когда произошло событие и само событие без пользовательского текста.
public struct JournalEntry: Equatable, Sendable {
    public let date: Date
    public let event: LogEvent

    public init(date: Date, event: LogEvent) {
        self.date = date
        self.event = event
    }
}
