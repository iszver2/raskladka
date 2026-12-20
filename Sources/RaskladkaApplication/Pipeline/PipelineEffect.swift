import Foundation
import RaskladkaDomain

/// Действие, которое оболочка выполняет уже после выхода из замка.
enum PipelineEffect {
    case startOperation(ConversionRequest, OperationToken, generation: UInt64)
    case evaluateAuto(AutoQuery)
    case startAutoOperation(AutoApplyRequest, OperationToken, generation: UInt64)
    case rememberException(String)
    case requestRelease
    case scheduleWatchdog(generation: UInt64, phase: WatchdogPhase, afterMs: Int)
    case log(LogEvent)
    /// Память о раскладке исправлена по ответу системы на спорном нажатии.
    case layoutCorrected(from: LayoutID, to: LayoutID)
    /// Остаток задержанных нажатий не удалось передать адаптеру за отведённое время.
    case stalled
    case playSound(SoundCue)
}

// Диагностика не должна раскрывать текст и ядро слова.
extension PipelineEffect: CustomStringConvertible, CustomDebugStringConvertible {
    var description: String {
        switch self {
        case .startOperation:
            return "startOperation"
        case .evaluateAuto:
            return "evaluateAuto"
        case .startAutoOperation:
            return "startAutoOperation"
        case .rememberException:
            return "rememberException(<скрыто>)"
        case .requestRelease:
            return "requestRelease"
        case .scheduleWatchdog:
            return "scheduleWatchdog"
        case .log:
            return "log"
        case .layoutCorrected:
            return "layoutCorrected"
        case .stalled:
            return "stalled"
        case .playSound:
            return "playSound"
        }
    }

    var debugDescription: String {
        description
    }
}
