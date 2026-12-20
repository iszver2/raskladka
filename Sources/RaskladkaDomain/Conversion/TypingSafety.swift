import Foundation

/// Можно ли печатать текст событиями клавиш (FR-4.4, FR-4.8).
public enum TypingSafety: Equatable, Sendable {
    /// В тексте нет управляющих символов и разделителей строк.
    public static func isSingleLine(_ text: String) -> Bool {
        !text.unicodeScalars.contains { scalar in
            let value = scalar.value
            return value < 0x20
                || value == 0x7F
                || (0x80...0x9F).contains(value)
                || value == 0x2028
                || value == 0x2029
        }
    }

    /// Текст непустой, однострочный и не длиннее предела.
    public static func isDirectlyTypable(_ text: String, limit: Int) -> Bool {
        !text.isEmpty && text.count <= limit && isSingleLine(text)
    }
}
