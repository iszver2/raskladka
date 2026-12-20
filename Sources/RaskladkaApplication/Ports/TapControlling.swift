import Foundation

/// Перехват событий ввода.
public protocol TapControlling: Sendable {
    /// `false` — перехват создать не удалось.
    func start() -> Bool
    /// После возврата перехват снят, все задержанные нажатия отправлены.
    func stop()
    var isRunning: Bool { get }
}
