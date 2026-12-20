import Foundation
import RaskladkaDomain

/// Список включённых раскладок и текущая раскладка.
public protocol LayoutCatalog: Sendable {
    func enabledLayouts() -> [KeyboardLayout]
    func currentLayoutID() -> LayoutID?
}
