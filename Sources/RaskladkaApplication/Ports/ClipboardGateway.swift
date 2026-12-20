import Foundation

/// Буфер обмена как запасной путь чтения и замены текста (FR-4.11).
///
/// Проверка счётчика и запись не атомарны относительно других программ: между ними
/// другая программа может успеть записать своё. Это наилучшее доступное приближение,
/// а не гарантия сохранности чужого содержимого.
public protocol ClipboardGateway: Sendable {
    var changeCount: Int { get }
    /// `nil` — доступ запрещён, слишком велик, нечитаем.
    func snapshot() -> ClipboardSnapshot?
    func readString() -> String?
    func writeTransient(_ text: String, ifChangeCountIs expected: Int) -> ClipboardWrite
    /// Возвращает снимок, только если с момента ожидаемого изменения никто не менял буфер.
    func restore(_ snapshot: ClipboardSnapshot, ifChangeCountIs expected: Int) -> Bool
}
