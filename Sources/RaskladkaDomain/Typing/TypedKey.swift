import Foundation

/// Нажатие, которое дало текст и попало в буфер набора.
public struct TypedKey: Sendable, Equatable {
    /// Откуда взят текст: из таблицы раскладки или из строки события без подтверждения.
    public enum Origin: Sendable, Equatable {
        /// Текст подтверждён таблицей раскладки — его можно переводить.
        case verified
        /// Текст получен только из события — при переводе остаётся собой (FR-3.4).
        case literal
    }

    public let stroke: KeyStroke
    public let text: String
    public let layout: LayoutID
    public let origin: Origin

    public init(stroke: KeyStroke, text: String, layout: LayoutID, origin: Origin = .verified) {
        self.stroke = stroke
        self.text = text
        self.layout = layout
        self.origin = origin
    }

    public var isSpace: Bool {
        stroke.keyCode == .space
    }
}

// Диагностика не должна раскрывать набранный текст и коды клавиш.
extension TypedKey: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        "TypedKey(layout: \(layout.rawValue))"
    }

    public var debugDescription: String {
        description
    }
}
