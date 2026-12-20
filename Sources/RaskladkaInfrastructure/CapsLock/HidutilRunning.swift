import Foundation

/// Запуск `/usr/bin/hidutil`: в тестах подменяется, чтобы промоделировать отказы и сбои.
public protocol HidutilRunning: Sendable {
    /// Вывод `hidutil property --get UserKeyMapping`; `nil` — команда не выполнилась.
    func get() -> String?
    /// `hidutil property --set`; `false` — команда вернула ошибку.
    func set(_ argument: String) -> Bool
}
