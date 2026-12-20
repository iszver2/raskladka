import Foundation
import RaskladkaDomain

/// Доступ к выгрузке реальных раскладок macOS (`Fixtures/layouts.json`).
public enum Fixture {
    public static let layouts: [KeyboardLayout] = rawLayouts.map(\.layout)

    /// Раскладка по последней части идентификатора: `"ABC"`, `"RussianWin"`, `"US"`, `"Russian"`.
    public static func layout(_ short: String) -> KeyboardLayout {
        guard let layout = layouts.first(where: { shortName(of: $0.id) == short }) else {
            fatalError("В fixtures/layouts.json нет раскладки с коротким именем \(short)")
        }
        return layout
    }

    /// Тексты нужных уровней прямо из выгрузки, без обратного индекса `KeyboardLayout`.
    /// Нужны тестам, которые проверяют покрытие символов независимо от модели.
    public static func characters(
        of short: String,
        levels: Set<ModifierLevel>
    ) -> [Character] {
        guard let raw = rawLayouts.first(where: { shortName(of: LayoutID(rawValue: $0.id)) == short })
        else {
            fatalError("В fixtures/layouts.json нет раскладки с коротким именем \(short)")
        }
        var characters: [Character] = []
        for levelTexts in raw.keys.values {
            for (levelName, text) in levelTexts {
                guard let level = ModifierLevel(rawValue: levelName), levels.contains(level) else {
                    continue
                }
                characters.append(contentsOf: text)
            }
        }
        return characters
    }

    public static var abcWin: LayoutPair {
        pair(layout("ABC"), layout("RussianWin"))
    }

    public static var abcRu: LayoutPair {
        pair(layout("ABC"), layout("Russian"))
    }

    private static func pair(_ first: KeyboardLayout, _ second: KeyboardLayout) -> LayoutPair {
        guard let pair = LayoutPair(first: first, second: second) else {
            preconditionFailure("Тестовые раскладки пары совпали по идентификатору")
        }
        return pair
    }

    private static let rawLayouts: [RawLayout] = loadRawLayouts()

    private static func shortName(of id: LayoutID) -> String? {
        guard let last = id.rawValue.split(separator: ".").last else { return nil }
        return String(last)
    }

    private static func loadRawLayouts() -> [RawLayout] {
        guard let url = Bundle.module.url(
            forResource: "layouts",
            withExtension: "json",
            subdirectory: "Fixtures"
        ) else {
            fatalError("layouts.json не найден в ресурсах тестов")
        }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode([RawLayout].self, from: data)
        } catch {
            fatalError("layouts.json не удалось прочитать: \(error)")
        }
    }
}

private struct RawLayout: Decodable {
    let id: String
    let name: String
    let languages: [String]
    let keys: [String: [String: String]]
    let deadKeys: [String: [String]]

    var layout: KeyboardLayout {
        var table: [KeyStroke: String] = [:]
        for (key, levels) in keys {
            guard let keyCode = UInt16(key) else { continue }
            for (levelName, text) in levels {
                guard let level = ModifierLevel(rawValue: levelName) else { continue }
                table[KeyStroke(keyCode: KeyCode(rawValue: keyCode), level: level)] = text
            }
        }
        return KeyboardLayout(
            id: LayoutID(rawValue: id),
            name: name,
            languages: languages,
            table: table,
            deadStrokes: deadStrokes
        )
    }

    private var deadStrokes: Set<KeyStroke> {
        var strokes: Set<KeyStroke> = []
        for (key, levels) in deadKeys {
            guard let keyCode = UInt16(key) else { continue }
            for levelName in levels {
                guard let level = ModifierLevel(rawValue: levelName) else { continue }
                strokes.insert(KeyStroke(keyCode: KeyCode(rawValue: keyCode), level: level))
            }
        }
        return strokes
    }
}
