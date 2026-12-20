import Foundation
import RaskladkaDomain

/// Что было с буфером до пустого нажатия. Без текста пользователя.
public struct BufferLoss: Sendable, Equatable {
    /// Причина последнего сброса; nil — с запуска службы сбросов не было.
    public let reason: BufferResetReason?
    /// Сколько подряд нажатий сбросили буфер по этой же причине.
    public let repeats: Int
    /// Раскладка, которую программа считала текущей.
    public let currentLayout: LayoutID?

    public init(
        reason: BufferResetReason?,
        repeats: Int,
        currentLayout: LayoutID?
    ) {
        self.reason = reason
        self.repeats = repeats
        self.currentLayout = currentLayout
    }
}
