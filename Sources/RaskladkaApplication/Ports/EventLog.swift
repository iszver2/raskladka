import Foundation

/// Журнал событий без пользовательского текста (NFR-1.1).
public protocol EventLog: Sendable {
    func record(_ event: LogEvent)
}
