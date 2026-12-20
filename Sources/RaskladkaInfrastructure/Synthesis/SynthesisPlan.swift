import CoreGraphics
import Foundation

/// Что отправить в систему: пары «нажатие–отпускание». План строится целиком до
/// создания событий, поэтому ошибка в середине не оставляет полуотправленный текст.
public struct SynthesisPlan: Equatable, Sendable {
    public struct Pair: Equatable, Sendable {
        /// Виртуальный код клавиши macOS.
        public let keyCode: UInt16
        /// Единицы UTF-16 одного `Character`; пусто — строку не задаём.
        public let utf16: [UniChar]
        /// Флаги события (`CGEventFlags.rawValue`).
        public let flags: UInt64

        public init(keyCode: UInt16, utf16: [UniChar] = [], flags: UInt64 = 0) {
            self.keyCode = keyCode
            self.utf16 = utf16
            self.flags = flags
        }
    }

    public let pairs: [Pair]

    public init(pairs: [Pair]) {
        self.pairs = pairs
    }

    public static func text(_ text: String) -> SynthesisPlan {
        SynthesisPlan(
            pairs: text.map { character in
                Pair(keyCode: 0, utf16: Array(String(character).utf16))
            }
        )
    }

    public static func backspaces(_ times: Int) -> SynthesisPlan {
        guard times > 0 else { return SynthesisPlan(pairs: []) }
        return SynthesisPlan(
            pairs: Array(repeating: Pair(keyCode: 51), count: times)
        )
    }

    public static func copy() -> SynthesisPlan {
        SynthesisPlan(pairs: [Pair(keyCode: 8, flags: CGEventFlags.maskCommand.rawValue)])
    }

    public static func paste() -> SynthesisPlan {
        SynthesisPlan(pairs: [Pair(keyCode: 9, flags: CGEventFlags.maskCommand.rawValue)])
    }
}
