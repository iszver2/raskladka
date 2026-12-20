import Foundation
import Testing
import RaskladkaDomain

private let functionRawValues: [UInt16] = [
    122, 120, 99, 118, 96, 97, 98, 100, 101, 109,
    103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
]

private let layout = LayoutID(rawValue: "com.apple.keylayout.ABC")

private func keyPress(
    _ keyCode: KeyCode,
    shift: Bool = false,
    capsLock: Bool = false,
    option: Bool = false,
    command: Bool = false,
    control: Bool = false
) -> KeyPress {
    KeyPress(
        keyCode: keyCode,
        shift: shift,
        capsLock: capsLock,
        option: option,
        command: command,
        control: control,
        producedText: "",
        layout: layout
    )
}

@Suite("Hotkey")
struct HotkeyTests {
    @Test("Д-7.11 F1–F20 без модификаторов допустимы")
    func functionKeysAreValid() {
        for rawValue in functionRawValues {
            let hotkey = Hotkey(keyCode: KeyCode(rawValue: rawValue))
            #expect(hotkey.isValid, "F-клавиша \(rawValue) должна быть допустима")
        }
    }

    @Test("Д-7.11 набор functionKeys совпадает с F1–F20")
    func functionKeysSet() {
        #expect(KeyCode.functionKeys.count == 20)
        #expect(KeyCode.functionKeys.contains(.f18))
        for rawValue in functionRawValues {
            #expect(KeyCode.functionKeys.contains(KeyCode(rawValue: rawValue)))
        }
    }

    @Test("Д-7.11 A без модификаторов и с одним Shift недопустима")
    func letterWithoutModifiersIsInvalid() {
        let keyA = KeyCode(rawValue: 0)
        #expect(!Hotkey(keyCode: keyA).isValid)
        #expect(!Hotkey(keyCode: keyA, shift: true).isValid)
    }

    @Test("Д-7.11 A с Ctrl и пробел с Option допустимы")
    func letterAndSpaceWithModifiersAreValid() {
        #expect(Hotkey(keyCode: KeyCode(rawValue: 0), control: true).isValid)
        #expect(Hotkey(keyCode: .space, option: true).isValid)
        #expect(Hotkey(keyCode: .space, command: true, shift: true).isValid)
    }

    @Test("Д-7.11 клавиши-модификаторы недопустимы всегда")
    func modifierKeysAreInvalid() {
        for rawValue in UInt16(54)...UInt16(63) {
            let keyCode = KeyCode(rawValue: rawValue)
            #expect(!Hotkey(keyCode: keyCode).isValid)
            #expect(!Hotkey(keyCode: keyCode, command: true).isValid)
        }
    }

    @Test("Д-7.11 F18 допустима с любыми модификаторами")
    func functionKeyWithModifiersIsValid() {
        #expect(Hotkey(keyCode: .f18, shift: true).isValid)
        #expect(Hotkey(keyCode: .f18, command: true, control: true, option: true, shift: true).isValid)
    }

    @Test("Hotkey совпадает только с точным набором модификаторов")
    func matchesRequiresExactModifiers() {
        let hotkey = Hotkey(keyCode: KeyCode(rawValue: 6), control: true, option: true)
        #expect(hotkey.matches(keyPress(KeyCode(rawValue: 6), option: true, control: true)))
        #expect(!hotkey.matches(keyPress(KeyCode(rawValue: 6), shift: true, option: true, control: true)))
        #expect(!hotkey.matches(keyPress(KeyCode(rawValue: 6), option: true)))
    }

    @Test("Caps Lock в нажатии не мешает совпадению")
    func capsLockIsIgnored() {
        let hotkey = Hotkey(keyCode: .f18)
        #expect(hotkey.matches(keyPress(.f18, capsLock: true)))
    }

    @Test("Hotkey кодируется и декодируется обратно")
    func codingRoundTrip() throws {
        let hotkey = Hotkey(keyCode: .f18, command: true, control: true, option: true, shift: true)
        let data = try JSONEncoder().encode(hotkey)
        let decoded = try JSONDecoder().decode(Hotkey.self, from: data)
        #expect(decoded == hotkey)
    }

    @Test("Hotkey декодируется без полей флагов")
    func decodesWithoutFlagFields() throws {
        let data = Data(#"{"keyCode": 79}"#.utf8)
        let decoded = try JSONDecoder().decode(Hotkey.self, from: data)
        #expect(decoded == Hotkey(keyCode: .f18))
        #expect(!decoded.command)
        #expect(!decoded.control)
        #expect(!decoded.option)
        #expect(!decoded.shift)
    }

    @Test("Hotkey без keyCode не декодируется")
    func decodingWithoutKeyCodeFails() {
        let data = Data(#"{"command": true}"#.utf8)
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(Hotkey.self, from: data)
        }
    }
}
