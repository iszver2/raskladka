import Testing
import RaskladkaDomain

private let layout = LayoutID(rawValue: "com.apple.keylayout.ABC")
private let f18 = Hotkey(keyCode: .f18)
private let keyZ = KeyCode(rawValue: 6)
private let keyA = KeyCode(rawValue: 0)

private func keyPress(
    _ keyCode: KeyCode,
    shift: Bool = false,
    capsLock: Bool = false,
    option: Bool = false,
    command: Bool = false,
    control: Bool = false,
    isAutoRepeat: Bool = false
) -> KeyPress {
    KeyPress(
        keyCode: keyCode,
        shift: shift,
        capsLock: capsLock,
        option: option,
        command: command,
        control: control,
        isAutoRepeat: isAutoRepeat,
        producedText: "",
        layout: layout
    )
}

@Suite("HotkeyMatcher")
struct HotkeyMatcherTests {
    @Test("Д-7.1 F18 вниз запускает перевод")
    func f18PressTriggers() {
        var matcher = HotkeyMatcher()
        #expect(matcher.decide(.key(keyPress(.f18)), hotkey: f18) == .trigger)
    }

    @Test("Д-7.2 автоповтор F18 не запускает перевод")
    func f18AutoRepeatIsSwallowed() {
        var matcher = HotkeyMatcher()
        #expect(matcher.decide(.key(keyPress(.f18, isAutoRepeat: true)), hotkey: f18) == .swallow)
    }

    @Test("Д-7.2 новое физическое нажатие без отпускания: совпало — trigger, нет — pass")
    func repeatedPressWithoutRelease() {
        var matcher = HotkeyMatcher()
        #expect(matcher.decide(.key(keyPress(.f18)), hotkey: f18) == .trigger)
        #expect(matcher.decide(.key(keyPress(.f18)), hotkey: f18) == .trigger)

        let zHotkey = Hotkey(keyCode: keyZ, control: true)
        #expect(matcher.decide(.key(keyPress(keyZ, control: true)), hotkey: zHotkey) == .trigger)
        // Отпускание потеряно, но модификаторы другие — это обычный набор.
        #expect(matcher.decide(.key(keyPress(keyZ, shift: true)), hotkey: zHotkey) == .pass)
        #expect(matcher.swallowedKeyCode == nil)
    }

    @Test("потерянное отпускание не проглатывает новую обычную клавишу")
    func lostReleaseDoesNotSwallowOrdinaryPress() {
        var matcher = HotkeyMatcher()
        let zHotkey = Hotkey(keyCode: keyZ, control: true)

        #expect(matcher.decide(.key(keyPress(keyZ, control: true)), hotkey: zHotkey) == .trigger)
        // Отпускание Z и Ctrl потеряно; пользователь печатает обычную «z».
        #expect(matcher.decide(.key(keyPress(keyZ)), hotkey: zHotkey) == .pass)
        #expect(matcher.swallowedKeyCode == nil)
    }

    @Test("Д-7.3 отпускание F18 после нажатия проглатывается")
    func f18ReleaseIsSwallowed() {
        var matcher = HotkeyMatcher()
        _ = matcher.decide(.key(keyPress(.f18)), hotkey: f18)
        #expect(matcher.decide(.keyUp(.f18), hotkey: f18) == .swallow)
    }

    @Test("Д-7.4 вниз, вверх, вниз — trigger, swallow, trigger")
    func pressReleasePress() {
        var matcher = HotkeyMatcher()
        #expect(matcher.decide(.key(keyPress(.f18)), hotkey: f18) == .trigger)
        #expect(matcher.decide(.keyUp(.f18), hotkey: f18) == .swallow)
        #expect(matcher.decide(.key(keyPress(.f18)), hotkey: f18) == .trigger)
    }

    @Test("Д-7.5 другая клавиша проходит")
    func otherKeyPasses() {
        var matcher = HotkeyMatcher()
        #expect(matcher.decide(.key(keyPress(keyA)), hotkey: f18) == .pass)
    }

    @Test("Д-7.6 Ctrl+Option+Z: точные модификаторы запускают")
    func exactModifiersTrigger() {
        var matcher = HotkeyMatcher()
        let hotkey = Hotkey(keyCode: keyZ, control: true, option: true)
        #expect(matcher.decide(.key(keyPress(keyZ, option: true, control: true)), hotkey: hotkey) == .trigger)
    }

    @Test("Д-7.6 Ctrl+Option+Z: лишний Shift проходит")
    func extraShiftPasses() {
        var matcher = HotkeyMatcher()
        let hotkey = Hotkey(keyCode: keyZ, control: true, option: true)
        #expect(
            matcher.decide(.key(keyPress(keyZ, shift: true, option: true, control: true)), hotkey: hotkey)
                == .pass
        )
    }

    @Test("Д-7.6 Ctrl+Option+Z: без Ctrl проходит")
    func missingControlPasses() {
        var matcher = HotkeyMatcher()
        let hotkey = Hotkey(keyCode: keyZ, control: true, option: true)
        #expect(matcher.decide(.key(keyPress(keyZ, option: true)), hotkey: hotkey) == .pass)
    }

    @Test("Д-7.7 F18 с зажатым Shift проходит")
    func f18WithShiftPasses() {
        var matcher = HotkeyMatcher()
        #expect(matcher.decide(.key(keyPress(.f18, shift: true)), hotkey: f18) == .pass)
    }

    @Test("Д-7.8 отпускание без нажатия проходит")
    func releaseWithoutPressPasses() {
        var matcher = HotkeyMatcher()
        #expect(matcher.decide(.keyUp(.f18), hotkey: f18) == .pass)
    }

    @Test("Д-7.9 отпускание основной клавиши проглатывается и после отпускания модификаторов")
    func releaseSwallowedAfterModifiersReleased() {
        var matcher = HotkeyMatcher()
        let hotkey = Hotkey(keyCode: keyZ, control: true, option: true)
        #expect(matcher.decide(.key(keyPress(keyZ, option: true, control: true)), hotkey: hotkey) == .trigger)
        // В событии отпускания модификаторов уже нет — код клавиши всё равно узнан.
        #expect(matcher.decide(.keyUp(keyZ), hotkey: hotkey) == .swallow)
    }

    @Test("Д-7.10 focusChanged сохраняет состояние: отпускание проглатывается")
    func focusChangedKeepsState() {
        var matcher = HotkeyMatcher()
        #expect(matcher.decide(.key(keyPress(.f18)), hotkey: f18) == .trigger)
        #expect(matcher.decide(.focusChanged, hotkey: f18) == .pass)
        #expect(matcher.swallowedKeyCode == .f18)
        #expect(matcher.decide(.keyUp(.f18), hotkey: f18) == .swallow)
    }

    @Test("Д-7.10 secureInputChanged сбрасывает состояние")
    func secureInputChangedResets() {
        var matcher = HotkeyMatcher()
        #expect(matcher.decide(.key(keyPress(.f18)), hotkey: f18) == .trigger)
        #expect(matcher.decide(.secureInputChanged(true), hotkey: f18) == .pass)
        #expect(matcher.swallowedKeyCode == nil)
        #expect(matcher.decide(.keyUp(.f18), hotkey: f18) == .pass)
    }

    @Test("Д-7.10 observationInterrupted сбрасывает состояние")
    func observationInterruptedResets() {
        var matcher = HotkeyMatcher()
        #expect(matcher.decide(.key(keyPress(.f18)), hotkey: f18) == .trigger)
        #expect(matcher.decide(.observationInterrupted, hotkey: f18) == .pass)
        #expect(matcher.swallowedKeyCode == nil)
        #expect(matcher.decide(.keyUp(.f18), hotkey: f18) == .pass)
    }

    @Test("Д-7.10 reset() забывает проглоченную клавишу")
    func resetForgetsSwallowedKey() {
        var matcher = HotkeyMatcher()
        _ = matcher.decide(.key(keyPress(.f18)), hotkey: f18)
        matcher.reset()
        #expect(matcher.swallowedKeyCode == nil)
        #expect(matcher.decide(.keyUp(.f18), hotkey: f18) == .pass)
    }

    @Test("Прочие события и чужие отпускания проходят")
    func otherEventsPass() {
        var matcher = HotkeyMatcher()
        #expect(matcher.decide(.mouseDown, hotkey: f18) == .pass)
        #expect(matcher.decide(.secureInputChanged(true), hotkey: f18) == .pass)
        #expect(matcher.decide(.secureInputChanged(false), hotkey: f18) == .pass)
        _ = matcher.decide(.key(keyPress(.f18)), hotkey: f18)
        #expect(matcher.decide(.keyUp(keyA), hotkey: f18) == .pass)
        #expect(matcher.swallowedKeyCode == .f18)
    }
}
