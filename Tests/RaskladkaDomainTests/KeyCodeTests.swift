import Testing
import RaskladkaDomain

@Suite("KeyCode")
struct KeyCodeTests {
    @Test("значения констант совпадают с kVK_*")
    func constants() {
        #expect(KeyCode.space.rawValue == 49)
        #expect(KeyCode.delete.rawValue == 51)
        #expect(KeyCode.f18.rawValue == 79)
        #expect(KeyCode.isoSection.rawValue == 10)
    }

    @Test("F1–F20 — функциональные, коды 54–63 — модификаторы")
    func classification() {
        let functionRawValues: [UInt16] = [
            122, 120, 99, 118, 96, 97, 98, 100, 101, 109,
            103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
        ]
        for rawValue in functionRawValues {
            #expect(KeyCode(rawValue: rawValue).isFunctionKey)
        }
        #expect(!KeyCode(rawValue: 0).isFunctionKey)

        for rawValue in UInt16(54)...UInt16(63) {
            #expect(KeyCode(rawValue: rawValue).isModifierKey)
        }
        #expect(!KeyCode(rawValue: 53).isModifierKey)
    }
}
