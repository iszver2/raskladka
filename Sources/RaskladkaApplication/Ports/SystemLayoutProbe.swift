import Foundation
import RaskladkaDomain

/// Раскладка, которую прямо сейчас называет система. Вызывается с потока перехвата
/// и обязан вернуться не позже отведённого времени. `nil` — не успел или не знает.
public protocol SystemLayoutProbe: Sendable {
    func currentLayout(waitingUpToMs limit: Int) -> LayoutID?
}
