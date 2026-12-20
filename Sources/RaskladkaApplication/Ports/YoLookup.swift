import Foundation

/// Поиск слова с восстановленной «ё» по словарю.
public protocol YoLookup: Sendable {
    /// Слово с восстановленной «ё» или nil. `word` — ядро как набрано (любой регистр), без «ё».
    func restore(_ word: String) -> String?
}
