import Foundation
import RaskladkaDomain
import RaskladkaInfrastructure
import RaskladkaTestSupport
import Testing

@Test("И-1: включённые раскладки не пусты и дают q/й на клавише 12")
func enabledLayoutsAreUsable() {
    let catalog = TISLayoutCatalog()
    let layouts = catalog.enabledLayouts()
    #expect(!layouts.isEmpty)

    for layout in layouts {
        #expect(entryCount(layout) > 0, "пустая таблица у \(layout.id.rawValue)")
    }

    let byID = Dictionary(uniqueKeysWithValues: layouts.map { ($0.id.rawValue, $0) })
    let q = KeyStroke(keyCode: KeyCode(rawValue: 12), level: .plain)
    if let abc = byID["com.apple.keylayout.ABC"] {
        #expect(abc.text(for: q) == "q")
    }
    if let russian = byID["com.apple.keylayout.RussianWin"] {
        #expect(russian.text(for: q) == "й")
    }
}

@Test("И-2: таблица ABC с живой системы совпадает с выгрузкой")
func liveABCTableMatchesFixture() throws {
    let live = try #require(
        TISLayoutCatalog.installedLayout(id: LayoutID(rawValue: "com.apple.keylayout.ABC"))
    )
    let fixture = Fixture.layout("ABC")

    for code in 0...50 {
        let keyCode = KeyCode(rawValue: UInt16(code))
        for level in [ModifierLevel.plain, .shift] {
            let stroke = KeyStroke(keyCode: keyCode, level: level)
            #expect(
                live.text(for: stroke) == fixture.text(for: stroke),
                "код \(code), уровень \(level.rawValue)"
            )
        }
    }
}

@Test("И-3: текущая раскладка входит во включённые")
func currentLayoutIsEnabled() throws {
    let catalog = TISLayoutCatalog()
    let current = try #require(catalog.currentLayoutID())
    let enabled = catalog.enabledLayouts().map(\.id)
    #expect(enabled.contains(current))
}

private func entryCount(_ layout: KeyboardLayout) -> Int {
    var count = 0
    for code in 0...50 {
        let keyCode = KeyCode(rawValue: UInt16(code))
        for level in ModifierLevel.allCases {
            if layout.text(for: KeyStroke(keyCode: keyCode, level: level)) != nil {
                count += 1
            }
        }
    }
    return count
}
