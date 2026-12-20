import Foundation

/// Непрозрачная копия системного события, которую адаптер передаёт на хранение.
/// Координатор владеет очередью задержанных нажатий и возвращает их адаптеру.
public struct HeldEvent: @unchecked Sendable {
    public let payload: AnyObject

    public init(payload: AnyObject) {
        self.payload = payload
    }
}
