import Foundation
import OSLog
import RaskladkaApplication

/// Журнал событий: только названия событий и числа, без текста пользователя.
public struct OSLogEventLog: EventLog, Sendable {
    private let logger: Logger

    public init(
        subsystem: String = AppIdentity.bundleID,
        category: String = "events"
    ) {
        self.logger = Logger(subsystem: subsystem, category: category)
    }

    public func record(_ event: LogEvent) {
        logger.info("\(Self.describe(event), privacy: .public)")
    }

    static func describe(_ event: LogEvent) -> String {
        switch event {
        case .wordReplaced(let keys, let to, let isUndo):
            return "wordReplaced keys=\(keys) to=\(to.rawValue) undo=\(isUndo)"
        case .wordAborted:
            return "wordAborted"
        case .wordPartial:
            return "wordPartial"
        case .selectionConverted(let characters, let to, let viaClipboard, let pasted):
            return "selectionConverted characters=\(characters) to=\(to.rawValue)"
                + " viaClipboard=\(viaClipboard) pasted=\(pasted)"
        case .selectionUnchanged:
            return "selectionUnchanged"
        case .selectionPartial:
            return "selectionPartial"
        case .selectionRefused(let reason):
            return "selectionRefused reason=\(String(describing: reason))"
        case .nothingSelected:
            return "nothingSelected"
        case .skipped(let reason):
            return "skipped reason=\(String(describing: reason))"
        case .layoutSwitched(let to):
            return "layoutSwitched to=\(to.rawValue)"
        case .layoutSwitchFailed(let id):
            return "layoutSwitchFailed id=\(id.rawValue)"
        case .layoutCorrected(let from, let to, let system):
            return "layoutCorrected from=\(from.rawValue) to=\(to.rawValue)"
                + " system=\(system?.rawValue ?? "-")"
        case .layoutDoubt(let stored, let symbol, let system):
            return "layoutDoubt stored=\(stored.rawValue) symbol=\(symbol.rawValue)"
                + " system=\(system?.rawValue ?? "-")"
        case .clipboardRestoreSkipped:
            return "clipboardRestoreSkipped"
        case .operationTimedOut:
            return "operationTimedOut"
        case .releaseTimedOut:
            return "releaseTimedOut"
        case .bufferRevisionChanged:
            return "bufferRevisionChanged"
        case .heldInputDiscarded(let count):
            return "heldInputDiscarded count=\(count)"
        case .mouseTapUnavailable:
            return "mouseTapUnavailable"
        case .tapStopTimedOut:
            return "tapStopTimedOut"
        case .finalReleaseTimedOut:
            return "finalReleaseTimedOut"
        case .failureContext(let app, let role):
            return "failureContext app=\(app ?? "-") role=\(role ?? "-")"
        case .modifiersHeld(let names):
            return "modifiersHeld names=\(names.joined(separator: ","))"
        case .autoCorrected(let kind, let keys):
            return "autoCorrected kind=\(kind.rawValue) keys=\(keys)"
        case .autoUndone(let kind):
            return "autoUndone kind=\(kind.rawValue)"
        case .autoSkipped(let reason):
            return "autoSkipped reason=\(String(describing: reason))"
        case .autoPartial:
            return "autoPartial"
        case .bufferLoss(let loss):
            return "bufferLoss reason=\(loss.reason?.rawValue ?? "none")"
                + " repeats=\(loss.repeats)"
                + " layout=\(loss.currentLayout?.rawValue ?? "-")"
        }
    }
}
