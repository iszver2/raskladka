import CoreGraphics
import Foundation
import RaskladkaInfrastructure
import Testing

@Test("План печати: две буквы — две пары с единицами UTF-16")
func synthesisPlanText() {
    let plan = SynthesisPlan.text("аб")
    #expect(plan.pairs.count == 2)
    #expect(plan.pairs[0].keyCode == 0)
    #expect(plan.pairs[0].utf16 == Array("а".utf16))
    #expect(plan.pairs[1].utf16 == Array("б".utf16))
}

@Test("План печати: эмодзи вне BMP — одна пара из двух единиц")
func synthesisPlanEmoji() {
    let plan = SynthesisPlan.text("😀")
    #expect(plan.pairs.count == 1)
    #expect(plan.pairs[0].utf16.count == 2)
    #expect(plan.pairs[0].utf16 == Array("😀".utf16))
}

@Test("План печати: Backspace × 3 — три пары с кодом 51")
func synthesisPlanBackspace() {
    let plan = SynthesisPlan.backspaces(3)
    #expect(plan.pairs.count == 3)
    #expect(plan.pairs.allSatisfy { $0.keyCode == 51 && $0.utf16.isEmpty })
    #expect(SynthesisPlan.backspaces(0).pairs.isEmpty)
}

@Test("План печати: Cmd+C и Cmd+V задают Command явно")
func synthesisPlanCopyPaste() {
    let copy = SynthesisPlan.copy()
    let paste = SynthesisPlan.paste()
    #expect(copy.pairs == [
        SynthesisPlan.Pair(keyCode: 8, flags: CGEventFlags.maskCommand.rawValue),
    ])
    #expect(paste.pairs == [
        SynthesisPlan.Pair(keyCode: 9, flags: CGEventFlags.maskCommand.rawValue),
    ])
}

@Test("Имена зажатых модификаторов: пусто, Command, Command+Option")
func modifierNamesTable() {
    #expect(CGEventKeySynthesizer.modifierNames(for: []) == [])
    #expect(CGEventKeySynthesizer.modifierNames(for: [.maskCommand]) == ["command"])
    #expect(
        CGEventKeySynthesizer.modifierNames(for: [.maskCommand, .maskAlternate])
            == ["command", "option"]
    )
}

@Test("Имена зажатых модификаторов: все три в заданном порядке")
func modifierNamesOrder() {
    #expect(
        CGEventKeySynthesizer.modifierNames(
            for: [.maskCommand, .maskControl, .maskAlternate]
        ) == ["command", "control", "option"]
    )
}

@Test("Имена зажатых модификаторов: Shift и Caps Lock не попадают")
func modifierNamesIgnoreShiftAndCapsLock() {
    #expect(
        CGEventKeySynthesizer.modifierNames(for: [.maskShift, .maskAlphaShift]) == []
    )
}

private func extract(
    _ text: String,
    caret: Int,
    length: Int
) -> (text: String?, calls: [Range<Int>]) {
    let units = Array(text.utf16)
    var calls: [Range<Int>] = []
    let result = CaretWindow.extract(caret: caret, length: length) { range in
        calls.append(range)
        let lower = min(max(0, range.lowerBound), units.count)
        let upper = min(max(lower, range.upperBound), units.count)
        return String(decoding: units[lower..<upper], as: UTF16.self)
    }
    return (result, calls)
}

@Test("Окно перед курсором: обычный текст")
func caretWindowPlainText() {
    let result = extract("abcdef", caret: 6, length: 3)
    #expect(result.text == "def")
    #expect(result.calls.count == 1)
}

@Test("Окно перед курсором: курсор в начале")
func caretWindowAtStart() {
    let result = extract("abcdef", caret: 0, length: 3)
    #expect(result.text == "")
}

@Test("Окно перед курсором: текст короче запрошенного")
func caretWindowShorterThanLength() {
    let result = extract("abc", caret: 3, length: 10)
    #expect(result.text == "abc")
}

@Test("Окно перед курсором: составные эмодзи заставляют окно расширяться")
func caretWindowExpandsForCompositeEmoji() {
    // Один Character из 20 единиц UTF-16: три таких не помещаются в стартовое окно.
    let composite = "e" + String(repeating: "\u{0301}", count: 19)
    #expect(composite.count == 1)
    #expect(composite.utf16.count == 20)

    let text = String(repeating: composite, count: 3)
    let result = extract(text, caret: text.utf16.count, length: 3)
    #expect(result.text != nil)
    #expect(result.calls.count > 1)
}

@Test("Окно перед курсором: предел 512 — отказ")
func caretWindowMaximum() {
    let composite = "e" + String(repeating: "\u{0301}", count: 6)
    let text = String(repeating: composite, count: 100)
    let result = extract(text, caret: text.utf16.count, length: 100)
    #expect(result.text == nil)
    #expect(result.calls.contains { $0.count == CaretWindow.maximumWindow })
}
