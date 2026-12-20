import Testing
import RaskladkaApplication
import RaskladkaDomain

@Suite("SettingsValidator")
struct SettingsValidatorTests {
    private let validator = SettingsValidator()

    @Test("П-0.4 Клавиша A без модификаторов заменяется клавишей по умолчанию")
    func invalidHotkeyReplaced() {
        var settings = Settings()
        settings.hotkey = Hotkey(keyCode: KeyCode(rawValue: 0))

        let result = validator.validate(settings)
        #expect(result.settings.hotkey == .f18)
        #expect(result.issues == [.invalidHotkey])
    }

    @Test("П-0.5 Caps Lock при клавише не F18 выключается")
    func capsLockNeedsF18() {
        var settings = Settings()
        settings.hotkey = Hotkey(keyCode: .c, control: true)
        settings.captureCapsLock = true

        let result = validator.validate(settings)
        #expect(result.settings.captureCapsLock == false)
        #expect(result.settings.hotkey == Hotkey(keyCode: .c, control: true))
        #expect(result.issues == [.capsLockNeedsF18])
    }

    @Test("П-0.6 Предел прямой печати прижимается к 0…300")
    func directTypingLimitClamped() {
        var low = Settings()
        low.directTypingLimit = -5
        let lowResult = validator.validate(low)
        #expect(lowResult.settings.directTypingLimit == 0)
        #expect(lowResult.issues == [.directTypingLimitClamped])

        var high = Settings()
        high.directTypingLimit = 999999
        let highResult = validator.validate(high)
        #expect(highResult.settings.directTypingLimit == 300)
        #expect(highResult.issues == [.directTypingLimitClamped])

        var fine = Settings()
        fine.directTypingLimit = 200
        #expect(validator.validate(fine).issues.isEmpty)
    }

    @Test("П-0.7 Ручная пара не из двух разных раскладок сбрасывается")
    func invalidManualPairCleared() {
        let abc = LayoutID(rawValue: "com.apple.keylayout.ABC")
        let russianWin = LayoutID(rawValue: "com.apple.keylayout.RussianWin")

        var single = Settings()
        single.manualPair = [abc]
        let singleResult = validator.validate(single)
        #expect(singleResult.settings.manualPair == nil)
        #expect(singleResult.issues == [.invalidManualPair])

        var equal = Settings()
        equal.manualPair = [abc, abc]
        let equalResult = validator.validate(equal)
        #expect(equalResult.settings.manualPair == nil)
        #expect(equalResult.issues == [.invalidManualPair])

        var valid = Settings()
        valid.manualPair = [abc, russianWin]
        let validResult = validator.validate(valid)
        #expect(validResult.settings.manualPair == [abc, russianWin])
        #expect(validResult.issues.isEmpty)
    }
}
