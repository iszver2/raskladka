import Foundation
import RaskladkaDomain

/// Переключение раскладки системы.
public protocol InputSourceSwitcher: Sendable {
    func select(_ id: LayoutID) -> Bool
}
