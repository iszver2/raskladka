import Foundation

/// Синтез клавиатурных событий. «Получилось ли в чужой программе» не знает никто.
public protocol KeySynthesizer: Sendable {
    func waitForModifiersReleased(timeoutMs: Int) -> Bool
    func pressBackspace(times: Int) -> Bool
    func type(_ text: String) -> Bool
    func pressCopy() -> Bool
    func pressPaste() -> Bool
    /// Зажатые сейчас модификаторы: `"command"`, `"control"`, `"option"` в этом порядке.
    func heldModifiers() -> [String]
}
