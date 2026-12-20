import Foundation

/// Проигрывает короткий звук. Вызов не блокирует и не бросает ошибок.
public protocol SoundPlayer: Sendable {
    func play(_ cue: SoundCue)
}
