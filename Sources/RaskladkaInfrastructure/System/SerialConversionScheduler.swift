import Foundation
import RaskladkaApplication

/// Последовательная очередь переводов: сценарии не идут параллельно.
/// `@unchecked Sendable`: `DispatchQueue` сам потокобезопасен, изменяемого состояния нет.
public final class SerialConversionScheduler: ConversionScheduler, @unchecked Sendable {
    private let queue = DispatchQueue(label: "\(AppIdentity.bundleID).conversion")

    public init() {}

    public func schedule(_ work: @escaping @Sendable () -> Void) {
        queue.async(execute: work)
    }
}
