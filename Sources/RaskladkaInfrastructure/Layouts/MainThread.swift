import Foundation

/// Выполнение работы на главном потоке: TIS, AppKit и защищённый ввод этого требуют.
public enum MainThread {
    public static func run<T: Sendable>(_ work: @Sendable () -> T) -> T {
        if Thread.isMainThread {
            return work()
        }
        return DispatchQueue.main.sync(execute: work)
    }
}
