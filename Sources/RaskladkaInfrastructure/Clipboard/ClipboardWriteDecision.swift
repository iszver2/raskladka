import Foundation
import RaskladkaApplication

/// Решение об условной записи в буфер обмена без `NSPasteboard`: чистые
/// счётчики и результаты шагов. Счётчик после записи не читается повторно —
/// к этому моменту там может быть уже чужая запись.
public enum ClipboardWriteDecision {
    public enum Preparation: Equatable, Sendable {
        /// Элемент полностью подготовлен до очистки.
        case ready
        /// Подготовить элемент не удалось.
        case failed
    }

    public enum Write: Equatable, Sendable {
        case succeeded
        case failed
    }

    /// Можно ли очищать буфер: счётчик не изменился с момента подготовки.
    /// Проверяется повторно непосредственно перед очисткой.
    public static func canClear(expected: Int, current: Int) -> Bool {
        current == expected
    }

    /// `clearedCount` — счётчик, который вернула очистка (`clearContents()` /
    /// `prepareForNewContents(with:)`), то есть версия нашего изменения.
    public static func decide(
        expected: Int,
        current: Int,
        preparation: Preparation,
        clearedCount: Int?,
        write: Write?
    ) -> ClipboardWrite {
        guard canClear(expected: expected, current: current) else {
            return .conflict
        }
        guard preparation == .ready else {
            // Ничего не меняли: текущий счётчик всё ещё ожидаемый.
            return .failed(changeCount: expected)
        }
        guard let own = clearedCount else {
            return .failed(changeCount: expected)
        }
        switch write {
        case .succeeded:
            return .written(changeCount: own)
        case .failed, .none:
            return .failed(changeCount: own)
        }
    }
}
