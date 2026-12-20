import CoreGraphics
import Foundation
import RaskladkaApplication

/// Печать и горячие клавиши собственными событиями. `@unchecked Sendable`:
/// изменяемого состояния нет, источник событий и очередь перевода сериализуют вызовы.
public final class CGEventKeySynthesizer: KeySynthesizer, @unchecked Sendable {
    private let source: CGEventSource?
    private let sleeper: Sleeper
    private let pauseMs: Int

    public init(sleeper: Sleeper = ThreadSleeper(), pauseMs: Int = 1) {
        self.source = CGEventSource(stateID: .privateState)
        self.sleeper = sleeper
        self.pauseMs = pauseMs
        // Метка на источнике — запасная: отдельным событиям она ставится явно ниже.
        self.source?.userData = EventMarker.typedByUs
    }

    public func waitForModifiersReleased(timeoutMs: Int) -> Bool {
        let deadline = DispatchTime.now() + .milliseconds(max(0, timeoutMs))
        while true {
            let flags = CGEventSource.flagsState(.combinedSessionState)
            if Self.modifierNames(for: flags).isEmpty {
                return true
            }
            if DispatchTime.now() >= deadline {
                return false
            }
            sleeper.sleep(milliseconds: 10)
        }
    }

    public func heldModifiers() -> [String] {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        return Self.modifierNames(for: flags)
    }

    public static func modifierNames(for flags: CGEventFlags) -> [String] {
        var names: [String] = []
        if flags.contains(.maskCommand) {
            names.append("command")
        }
        if flags.contains(.maskControl) {
            names.append("control")
        }
        if flags.contains(.maskAlternate) {
            names.append("option")
        }
        return names
    }

    public func pressBackspace(times: Int) -> Bool {
        send(SynthesisPlan.backspaces(times))
    }

    public func type(_ text: String) -> Bool {
        send(SynthesisPlan.text(text))
    }

    public func pressCopy() -> Bool {
        send(SynthesisPlan.copy())
    }

    public func pressPaste() -> Bool {
        send(SynthesisPlan.paste())
    }

    private func send(_ plan: SynthesisPlan) -> Bool {
        guard !plan.pairs.isEmpty else { return true }

        // Сначала создаём все события: если хоть одно не создалось, ничего не отправляем.
        var events: [(down: CGEvent, up: CGEvent)] = []
        events.reserveCapacity(plan.pairs.count)
        for pair in plan.pairs {
            guard let down = CGEvent(
                keyboardEventSource: source,
                virtualKey: pair.keyCode,
                keyDown: true
            ), let up = CGEvent(
                keyboardEventSource: source,
                virtualKey: pair.keyCode,
                keyDown: false
            ) else {
                return false
            }

            let flags = CGEventFlags(rawValue: pair.flags)
            down.flags = flags
            up.flags = flags
            down.setIntegerValueField(.eventSourceUserData, value: EventMarker.typedByUs)
            up.setIntegerValueField(.eventSourceUserData, value: EventMarker.typedByUs)
            if !pair.utf16.isEmpty {
                pair.utf16.withUnsafeBufferPointer { buffer in
                    down.keyboardSetUnicodeString(
                        stringLength: buffer.count,
                        unicodeString: buffer.baseAddress
                    )
                    up.keyboardSetUnicodeString(
                        stringLength: buffer.count,
                        unicodeString: buffer.baseAddress
                    )
                }
            }
            events.append((down, up))
        }

        for event in events {
            event.down.post(tap: .cgSessionEventTap)
            event.up.post(tap: .cgSessionEventTap)
            if pauseMs > 0 {
                sleeper.sleep(milliseconds: pauseMs)
            }
        }
        return true
    }
}
