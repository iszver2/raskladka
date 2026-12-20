import Foundation

/// Исполнитель автоисправления и его отмены.
public protocol AutoApplying: Sendable {
    func run(_ request: AutoApplyRequest, token: OperationToken) -> HotkeyOutcome
}
