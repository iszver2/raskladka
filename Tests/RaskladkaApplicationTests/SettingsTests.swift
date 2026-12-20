import Foundation
import Testing
import RaskladkaApplication
import RaskladkaDomain

@Suite("Settings")
struct SettingsTests {
    @Test("П-0.1 Пустой объект даёт умолчания; неизвестное поле игнорируется")
    func defaultsAndUnknownField() {
        let defaults = Settings()
        #expect(Settings.decode(from: Data("{}".utf8)) == defaults)
        #expect(defaults.enabled)
        #expect(defaults.hotkey == .f18)
        #expect(defaults.captureCapsLock)
        #expect(defaults.switchLayoutAfterConversion)
        #expect(defaults.verifyBeforeReplace)
        #expect(!defaults.allowUnverifiedSelection)
        #expect(defaults.keepSelection)
        #expect(defaults.whenNothingToConvert == .doNothing)
        #expect(defaults.manualPair == nil)
        #expect(defaults.excludedBundleIDs.isEmpty)
        #expect(defaults.directTypingLimit == 200)

        let data = Data(#"{"unknown": 42, "enabled": false}"#.utf8)
        let settings = Settings.decode(from: data)
        #expect(settings?.enabled == false)
        #expect(settings?.directTypingLimit == 200)
    }

    @Test("П-0.2 Неверный тип поля — умолчание для него, остальные прочитаны")
    func wrongFieldTypeFallsBack() {
        let json = #"""
        {
          "enabled": false,
          "hotkey": { "keyCode": 8, "control": true },
          "directTypingLimit": "много",
          "manualPair": "не пара"
        }
        """#
        let settings = Settings.decode(from: Data(json.utf8))
        #expect(settings?.enabled == false)
        #expect(settings?.hotkey == Hotkey(keyCode: .c, control: true))
        #expect(settings?.directTypingLimit == 200)
        #expect(settings?.manualPair == nil)
        #expect(settings?.captureCapsLock == true)
    }

    @Test("П-0.2 Мусор вместо JSON — не объект, вызывающий берёт умолчания")
    func garbageIsNotSettings() {
        #expect(Settings.decode(from: Data("это не json".utf8)) == nil)
        #expect(Settings.decode(from: Data("[]".utf8)) == nil)
        #expect(Settings.decode(from: Data("null".utf8)) == nil)
        // Хранилище настроек на `nil` отдаёт умолчания, файл не перезаписывает.
        #expect((Settings.decode(from: Data("мусор".utf8)) ?? Settings()) == Settings())
    }

    @Test("П-0.3 Кодирование и обратное декодирование дают равный объект")
    func roundTrip() throws {
        var settings = Settings()
        settings.enabled = false
        settings.hotkey = Hotkey(keyCode: .c, control: true)
        settings.captureCapsLock = false
        settings.switchLayoutAfterConversion = false
        settings.verifyBeforeReplace = false
        settings.allowUnverifiedSelection = true
        settings.keepSelection = false
        settings.whenNothingToConvert = .switchLayout
        settings.manualPair = [
            LayoutID(rawValue: "com.apple.keylayout.ABC"),
            LayoutID(rawValue: "com.apple.keylayout.RussianWin"),
        ]
        settings.excludedBundleIDs = ["com.example.game"]
        settings.selectionDisabledBundleIDs = ["com.apple.Terminal"]
        settings.directTypingLimit = 50

        let data = try settings.encoded()
        #expect(Settings.decode(from: data) == settings)
    }

    @Test("П-0.11 Звуки включены по умолчанию, отключаются и переживают кодирование")
    func soundsEnabled() throws {
        let defaults = Settings()
        #expect(defaults.soundsEnabled)

        let withoutField = Settings.decode(from: Data(#"{"enabled": false}"#.utf8))
        #expect(withoutField?.soundsEnabled == true)

        let disabled = Settings.decode(from: Data(#"{"soundsEnabled": false}"#.utf8))
        #expect(disabled?.soundsEnabled == false)

        let wrongType = Settings.decode(from: Data(#"{"soundsEnabled": "да"}"#.utf8))
        #expect(wrongType?.soundsEnabled == true)

        var custom = Settings()
        custom.soundsEnabled = false
        let data = try custom.encoded()
        let decoded = Settings.decode(from: data)
        #expect(decoded?.soundsEnabled == false)
        #expect(decoded == custom)
    }

    @Test("П-0.8 По умолчанию выделение не переводится в терминалах")
    func terminalsDisabledByDefault() {
        let ids = Settings.defaultTerminals
        #expect(ids.contains("com.apple.Terminal"))
        #expect(ids.contains("com.googlecode.iterm2"))
        #expect(Settings().selectionDisabledBundleIDs == ids)
    }
}
