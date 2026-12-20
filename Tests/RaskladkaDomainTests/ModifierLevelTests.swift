import Testing
import RaskladkaDomain

@Suite("ModifierLevel")
struct ModifierLevelTests {
    @Test("все восемь сочетаний флагов")
    func fromFlags() {
        #expect(ModifierLevel.from(shift: false, capsLock: false, option: false) == .plain)
        #expect(ModifierLevel.from(shift: true, capsLock: false, option: false) == .shift)
        #expect(ModifierLevel.from(shift: false, capsLock: true, option: false) == .caps)
        #expect(ModifierLevel.from(shift: true, capsLock: true, option: false) == .shiftCaps)
        #expect(ModifierLevel.from(shift: false, capsLock: false, option: true) == .option)
        #expect(ModifierLevel.from(shift: true, capsLock: false, option: true) == .optionShift)
        // На уровне Option Caps Lock не учитывается.
        #expect(ModifierLevel.from(shift: false, capsLock: true, option: true) == .option)
        #expect(ModifierLevel.from(shift: true, capsLock: true, option: true) == .optionShift)
    }

    @Test("порядок обратного поиска и признак Option")
    func orderAndOption() {
        #expect(ModifierLevel.reverseLookupOrder == [.plain, .shift, .caps, .shiftCaps])
        #expect(!ModifierLevel.plain.usesOption)
        #expect(!ModifierLevel.shift.usesOption)
        #expect(!ModifierLevel.caps.usesOption)
        #expect(!ModifierLevel.shiftCaps.usesOption)
        #expect(ModifierLevel.option.usesOption)
        #expect(ModifierLevel.optionShift.usesOption)
    }
}
