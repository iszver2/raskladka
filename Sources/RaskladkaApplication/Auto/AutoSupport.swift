import Foundation

/// Связка объектов для автоисправлений, передаваемая оболочке координатора.
public struct AutoSupport: Sendable {
    public let advisor: AutoAdvising
    public let applier: AutoApplying
    public let scheduler: LatestOnlyScheduling
    public let exceptions: SessionExceptions
    public let clock: Clock

    public init(
        advisor: AutoAdvising,
        applier: AutoApplying,
        scheduler: LatestOnlyScheduling,
        exceptions: SessionExceptions,
        clock: Clock
    ) {
        self.advisor = advisor
        self.applier = applier
        self.scheduler = scheduler
        self.exceptions = exceptions
        self.clock = clock
    }
}
