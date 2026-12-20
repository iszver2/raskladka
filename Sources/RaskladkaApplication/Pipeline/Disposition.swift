import Foundation

/// Что координатор сделал с событием ввода.
public enum Disposition: Sendable, Equatable {
    case pass
    case swallow
    /// Событие забрано в очередь координатора, адаптер его не пропускает.
    case hold
}
