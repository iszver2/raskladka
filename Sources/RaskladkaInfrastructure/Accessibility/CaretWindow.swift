import Foundation

/// Расчёт окна UTF-16 перед курсором. Чистая функция: строку диапазона даёт
/// вызывающий, поэтому алгоритм проверяется без macOS.
public enum CaretWindow {
    /// Дальше этого окна расширять нельзя.
    public static let maximumWindow = 512

    /// Возвращает последние `length` значений `Character` перед курсором.
    /// `nil` — нужное число символов не набралось, а начало текста не достигнуто.
    public static func extract(
        caret: Int,
        length: Int,
        stringForRange: (Range<Int>) -> String?
    ) -> String? {
        let position = max(0, caret)
        guard length > 0 else { return "" }

        var window = min(position, length * 4 + 8)
        while true {
            let start = max(0, position - window)
            let range = start..<position
            guard let text = stringForRange(range) else { return nil }

            let characters = Array(text)
            if characters.count >= length {
                return String(characters.suffix(length))
            }
            if start == 0 {
                // Текст короче запрошенного: возвращаем весь.
                return text
            }
            if window >= maximumWindow {
                return nil
            }
            window = min(window * 2, maximumWindow)
        }
    }
}
