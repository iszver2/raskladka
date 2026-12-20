import Foundation

/// Какой предел сторожит таймер: длительность операции, подтверждение возврата
/// или передачу остатка единственному исполнителю возврата.
public enum WatchdogPhase: Sendable, Equatable {
    case operation
    case drain
    case flush
}
