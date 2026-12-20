import Foundation
import RaskladkaApplication

/// Пауза между шагами сценария.
public struct ThreadSleeper: Sleeper {
    public init() {}

    public func sleep(milliseconds: Int) {
        Thread.sleep(forTimeInterval: Double(milliseconds) / 1000)
    }
}
