import Foundation

/// Последовательная очередь перевода: сценарии не идут параллельно.
public protocol ConversionScheduler: Sendable {
    func schedule(_ work: @escaping @Sendable () -> Void)
}
