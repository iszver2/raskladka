import Foundation

/// Пауза между шагами сценария.
public protocol Sleeper: Sendable {
    func sleep(milliseconds: Int)
}
