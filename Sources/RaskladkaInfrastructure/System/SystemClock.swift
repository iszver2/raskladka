import Foundation
import RaskladkaApplication

/// Монотонное время по `DispatchTime`: не зависит от календаря и перевода часов.
public struct SystemClock: Clock {
    public init() {}

    public func nowMs() -> UInt64 {
        DispatchTime.now().uptimeNanoseconds / 1_000_000
    }
}
