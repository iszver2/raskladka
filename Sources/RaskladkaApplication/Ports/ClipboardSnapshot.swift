import Foundation

/// Содержимое буфера обмена: все типы всех элементов и счётчик на момент снимка.
public struct ClipboardSnapshot: Equatable, Sendable {
    public let items: [[String: Data]]
    /// Счётчик изменений `NSPasteboard` в момент согласованного чтения элементов.
    public let changeCount: Int

    public init(items: [[String: Data]], changeCount: Int) {
        self.items = items
        self.changeCount = changeCount
    }
}
