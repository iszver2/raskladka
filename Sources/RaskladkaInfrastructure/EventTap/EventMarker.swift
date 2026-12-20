import CoreGraphics
import Foundation

/// Откуда пришло событие, если смотреть на метку в `eventSourceUserData`.
public enum MarkedOrigin: Sendable, Equatable {
    case user
    case typedByUs
    case released(generation: UInt64)
}

/// Метки собственных событий. Старшие 32 бита поля — признак, младшие 32 —
/// поколение возврата. Ноль означает «событие не наше» и встречается у событий
/// пользователя по умолчанию.
public enum EventMarker {
    /// Признаки занимают старшую половину 64-битного поля. Оба ненулевые и
    /// различимые; старший бит не выставлен, поэтому значение остаётся
    /// положительным `Int64`.
    private static let typedKind: UInt64 = 0x5241_4B5F
    private static let releasedKind: UInt64 = 0x5241_4B5E

    private static let lowMask: UInt64 = 0xFFFF_FFFF

    /// Событие, напечатанное программой: поколение всегда нулевое.
    public static let typedByUs: Int64 = Int64(typedKind << 32)

    /// Метка возвращённого события. Поколение упаковывается по модулю 2³².
    public static func released(generation: UInt64) -> Int64 {
        Int64((releasedKind << 32) | (generation & lowMask))
    }

    public static func origin(of event: CGEvent) -> MarkedOrigin {
        let value = UInt64(bitPattern: event.getIntegerValueField(.eventSourceUserData))
        let kind = value >> 32
        let generation = value & lowMask
        switch kind {
        case typedKind:
            return generation == 0 ? .typedByUs : .user
        case releasedKind:
            return .released(generation: generation)
        default:
            return .user
        }
    }
}
