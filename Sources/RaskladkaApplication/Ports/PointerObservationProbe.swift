import Foundation

/// Наблюдаются ли щелчки мыши перехватом событий.
public protocol PointerObservationProbe: Sendable {
    /// true — щелчки мыши наблюдаются, и смена поля внутри программы сбрасывает буфер.
    func isPointerObserved() -> Bool
}
