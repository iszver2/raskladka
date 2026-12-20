import Foundation

/// Раскладка клавиатуры: таблица «нажатие → текст» и её обратный индекс.
public struct KeyboardLayout: Equatable, Sendable {
    public let id: LayoutID
    public let name: String
    public let languages: [String]
    public let script: Script

    /// Символы уровней без Option — собственный алфавит раскладки (FR-4.3).
    public let ownCharacters: Set<Character>

    /// Нажатия, которые начинают составной ввод на своей раскладке (FR-2.4).
    public let deadStrokes: Set<KeyStroke>

    private let table: [KeyStroke: String]
    private let reverseIndex: [Character: KeyStroke]

    public init(
        id: LayoutID,
        name: String,
        languages: [String],
        table: [KeyStroke: String],
        deadStrokes: Set<KeyStroke> = []
    ) {
        self.id = id
        self.name = name
        self.languages = languages
        self.deadStrokes = deadStrokes

        let filled = table.filter { !$0.value.isEmpty }
        self.table = filled

        var index: [Character: KeyStroke] = [:]
        var bestOrder: [Character: (level: Int, iso: Int, key: UInt16)] = [:]
        for (stroke, text) in filled {
            // Составной `Character` (буква + комбинируемый знак) не даёт однозначного
            // соответствия нажатию, поэтому в обратный индекс не попадает.
            guard text.count == 1,
                  let character = text.first,
                  character.unicodeScalars.count == 1,
                  let levelIndex = ModifierLevel.reverseLookupOrder.firstIndex(of: stroke.level)
            else { continue }
            let order = (
                levelIndex,
                stroke.keyCode == .isoSection ? 1 : 0,
                stroke.keyCode.rawValue
            )
            if let current = bestOrder[character], order >= current {
                continue
            }
            bestOrder[character] = order
            index[character] = stroke
        }
        self.reverseIndex = index
        self.ownCharacters = Set(index.keys)
        self.script = Self.script(ofPlainLevelIn: filled)
    }

    public func text(for stroke: KeyStroke) -> String? {
        table[stroke]
    }

    public func stroke(for character: Character) -> KeyStroke? {
        reverseIndex[character]
    }

    public func isDead(_ stroke: KeyStroke) -> Bool {
        deadStrokes.contains(stroke)
    }

    public static func == (lhs: KeyboardLayout, rhs: KeyboardLayout) -> Bool {
        lhs.id == rhs.id && lhs.table == rhs.table && lhs.deadStrokes == rhs.deadStrokes
    }

    private static func script(ofPlainLevelIn table: [KeyStroke: String]) -> Script {
        var letters = 0
        var cyrillic = 0
        var latin = 0
        for (stroke, text) in table where stroke.level == .plain && text.count == 1 {
            guard let character = text.first, character.isLetter else { continue }
            letters += 1
            if character.unicodeScalars.allSatisfy({ (0x0400...0x04FF).contains($0.value) }) {
                cyrillic += 1
            }
            if character.unicodeScalars.allSatisfy({ (0x0061...0x007A).contains($0.value) }) {
                latin += 1
            }
        }
        if letters > 0, cyrillic * 2 > letters {
            return .cyrillic
        }
        if letters > 0, latin * 2 > letters {
            return .latin
        }
        return .other
    }
}
