import Foundation

/// Советчик автоисправлений: отвечает на запрос оценки куска.
public protocol AutoAdvising: Sendable {
    func advise(_ query: AutoQuery) -> AutoDecision?
}
