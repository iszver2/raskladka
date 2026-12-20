import CoreGraphics
import Foundation
import RaskladkaDomain
import RaskladkaInfrastructure
import Testing

@Test("И-8: CGEvent → InputEvent и метки своих событий")
func translatesCGEvent() {
    // У сеанса SSH может не быть прав на создание событий: тогда проверка невозможна.
    guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 12, keyDown: true) else {
        return
    }
    event.flags = [.maskShift, .maskAlphaShift]
    var units = Array("Q".utf16)
    units.withUnsafeBufferPointer { buffer in
        event.keyboardSetUnicodeString(
            stringLength: buffer.count,
            unicodeString: buffer.baseAddress
        )
    }

    let layout = LayoutID(rawValue: "com.apple.keylayout.ABC")
    #expect(
        CGEventTranslator.translate(type: .keyDown, event: event, currentLayout: layout)
            == .key(
                KeyPress(
                    keyCode: KeyCode(rawValue: 12),
                    shift: true,
                    capsLock: true,
                    producedText: "Q",
                    layout: layout
                )
            )
    )

    #expect(
        CGEventTranslator.translate(type: .keyUp, event: event, currentLayout: layout)
            == .keyUp(KeyCode(rawValue: 12))
    )

    if let mouse = CGEvent(
        mouseEventSource: nil,
        mouseType: .leftMouseDown,
        mouseCursorPosition: .zero,
        mouseButton: .left
    ) {
        #expect(
            CGEventTranslator.translate(
                type: .leftMouseDown,
                event: mouse,
                currentLayout: layout
            ) == .mouseDown
        )
    }

    #expect(EventMarker.origin(of: event) == .user)
    event.setIntegerValueField(.eventSourceUserData, value: EventMarker.typedByUs)
    #expect(EventMarker.origin(of: event) == .typedByUs)

    // Поколение упаковывается в младшие 32 бита; поле нельзя перезаписать
    // у того же события, поэтому проверяем «возвращённое» на новом.
    for generation: UInt64 in [0, 1, 42, 0xFFFF_FFFF] {
        guard let released = CGEvent(
            keyboardEventSource: nil,
            virtualKey: 12,
            keyDown: true
        ) else {
            return
        }
        released.setIntegerValueField(
            .eventSourceUserData,
            value: EventMarker.released(generation: generation)
        )
        #expect(EventMarker.origin(of: released) == .released(generation: generation))
    }
}

@Test("И-8: поколение возврата больше 2³² упаковывается по модулю")
func packsReleasedGenerationModulo32Bits() {
    guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 12, keyDown: true) else {
        return
    }
    event.setIntegerValueField(
        .eventSourceUserData,
        value: EventMarker.released(generation: 0x1_0000_0007)
    )
    #expect(EventMarker.origin(of: event) == .released(generation: 7))
}

@Test("И-8: строка события длиннее буфера — пустой producedText")
func translatesOversizedStringAsEmpty() {
    guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 12, keyDown: true) else {
        return
    }
    var units = Array(String(repeating: "a", count: 20).utf16)
    units.withUnsafeBufferPointer { buffer in
        event.keyboardSetUnicodeString(
            stringLength: buffer.count,
            unicodeString: buffer.baseAddress
        )
    }

    let layout = LayoutID(rawValue: "com.apple.keylayout.ABC")
    let translated = CGEventTranslator.translate(
        type: .keyDown,
        event: event,
        currentLayout: layout
    )
    guard case .key(let press)? = translated else {
        Issue.record("ожидалось нажатие клавиши")
        return
    }
    #expect(press.producedText.isEmpty)
}

@Test("Счётчик отключений перехвата за минуту")
func countsInterruptions() {
    var counter = InterruptionCounter()
    #expect(counter.record(atMs: 0) == 1)
    #expect(counter.record(atMs: 10_000) == 2)
    #expect(counter.record(atMs: 20_000) == 3)
    #expect(counter.record(atMs: 30_000) == 4)
    #expect(counter.record(atMs: 40_000) == 5)
    #expect(counter.record(atMs: 100_000) == 1)
}

@Test("Флаг наблюдения за мышью по умолчанию выключен и переключается")
func pointerObservationFlagToggles() {
    let flag = PointerObservationFlag()
    #expect(!flag.isPointerObserved())
    flag.set(true)
    #expect(flag.isPointerObserved())
    flag.set(false)
    #expect(!flag.isPointerObserved())
}

@Test("Кэш текущей раскладки хранит последнее значение")
func layoutCacheKeepsValue() {
    let cache = CurrentLayoutCache(current: LayoutID(rawValue: "a"))
    #expect(cache.current == LayoutID(rawValue: "a"))
    cache.set(LayoutID(rawValue: "b"))
    #expect(cache.current == LayoutID(rawValue: "b"))
    cache.current = LayoutID(rawValue: "c")
    #expect(cache.current == LayoutID(rawValue: "c"))
}

