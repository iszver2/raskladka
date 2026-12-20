import Foundation
import Testing
import RaskladkaApplication

@Suite("Settings: автоисправления")
struct AutoSettingsTests {
    @Test("Умолчания новых полей")
    func defaults() {
        let settings = Settings()
        #expect(!settings.autoYo)
        #expect(!settings.autoFixTypos)
        #expect(!settings.autoSwitchLayout)
        #expect(!settings.autoAllowUnverified)
        #expect(!settings.anyAutoEnabled)
        #expect(settings.autoDisabledBundleIDs == Settings.defaultAutoDisabled)

        let ids = Settings.defaultAutoDisabled
        for id in Settings.defaultTerminals {
            #expect(ids.contains(id))
        }
        for id in [
            "com.microsoft.VSCode",
            "com.apple.dt.Xcode",
            "dev.zed.Zed",
            "com.sublimetext.4",
            "com.todesktop.230313mzl4w4u92",
            "com.jetbrains.intellij",
            "com.jetbrains.pycharm",
            "com.jetbrains.goland",
            "com.jetbrains.WebStorm",
        ] {
            #expect(ids.contains(id))
        }
        #expect(ids.count == Settings.defaultTerminals.count + 9)
    }

    @Test("Чтение новых полей из JSON")
    func decodesFields() throws {
        let json = #"""
        {
          "autoYo": true,
          "autoFixTypos": true,
          "autoSwitchLayout": false,
          "autoAllowUnverified": true,
          "autoDisabledBundleIDs": ["com.example.editor"]
        }
        """#
        let settings = try #require(Settings.decode(from: Data(json.utf8)))
        #expect(settings.autoYo)
        #expect(settings.autoFixTypos)
        #expect(!settings.autoSwitchLayout)
        #expect(settings.autoAllowUnverified)
        #expect(settings.anyAutoEnabled)
        #expect(settings.autoDisabledBundleIDs == ["com.example.editor"])

        let roundTrip = Settings.decode(from: try settings.encoded())
        #expect(roundTrip == settings)
    }

    @Test("Неверный тип новых полей даёт умолчания")
    func wrongTypesFallBack() throws {
        let json = #"""
        {
          "autoYo": "да",
          "autoFixTypos": 1,
          "autoSwitchLayout": null,
          "autoAllowUnverified": "да",
          "autoDisabledBundleIDs": "com.example"
        }
        """#
        let settings = try #require(Settings.decode(from: Data(json.utf8)))
        #expect(!settings.autoYo)
        #expect(!settings.autoFixTypos)
        #expect(!settings.autoSwitchLayout)
        #expect(!settings.autoAllowUnverified)
        #expect(!settings.anyAutoEnabled)
        #expect(settings.autoDisabledBundleIDs == Settings.defaultAutoDisabled)
    }

    @Test("anyAutoEnabled при одной включённой функции")
    func anyAutoEnabled() {
        var yo = Settings()
        yo.autoYo = true
        #expect(yo.anyAutoEnabled)

        var typos = Settings()
        typos.autoFixTypos = true
        #expect(typos.anyAutoEnabled)

        var layout = Settings()
        layout.autoSwitchLayout = true
        #expect(layout.anyAutoEnabled)
    }
}
