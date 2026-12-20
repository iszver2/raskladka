import Foundation

/// Чистая логика работы с `hidutil property … UserKeyMapping`: разбор, сборка, решения.
public enum UserKeyMapping {
    /// Коды HID, а не виртуальные коды macOS: F18 здесь `0x70000006D`, а не 79.
    public static let capsLock: UInt64 = 0x700000039
    public static let f18: UInt64 = 0x70000006D

    /// Разбор вывода `hidutil property --get UserKeyMapping`.
    /// `nil` — вывод не распознан. Формат строгий: каждая запись — блок
    /// `{ … }` ровно с двумя полями `Src` и `Dst` в любом порядке; значение
    /// читается только из своей строки. Любое отклонение отменяет весь разбор,
    /// чтобы искажённый список никогда не был перезаписан.
    public static func parse(hidutilOutput: String) -> [KeyMappingEntry]? {
        read(hidutilOutput: hidutilOutput)?.entries
    }

    /// Чтение вывода с восстановлением табличного формата macOS 27 по службам.
    /// `nil` — вывод не распознан или чужие списки служб различаются.
    public static func read(hidutilOutput: String) -> KeyMappingReading? {
        let trimmed = hidutilOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = trimmed.split(separator: "\n", omittingEmptySubsequences: false)
        guard let firstLine = lines.first else {
            return nil
        }
        let header = firstLine.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard header == ["RegistryID", "Key", "Value"] else {
            guard let parsed = parseSingleValue(trimmed) else {
                return nil
            }
            switch parsed {
            case .null:
                return KeyMappingReading(entries: [], capsLockRemapPartial: false)
            case .list(let entries):
                return KeyMappingReading(entries: entries, capsLockRemapPartial: false)
            }
        }

        var starts: [Int] = []
        for index in 1..<lines.count {
            if tableEntryValue(in: lines[index]) != nil {
                starts.append(index)
            }
        }
        guard let firstStart = starts.first else {
            return nil
        }
        for index in 1..<firstStart {
            if lines[index].contains(where: { !$0.isWhitespace }) {
                return nil
            }
        }

        var values: [SingleValue] = []
        for (position, start) in starts.enumerated() {
            let end = position + 1 < starts.count ? starts[position + 1] : lines.count
            guard let rest = tableEntryValue(in: lines[start]) else {
                return nil
            }
            var value = String(rest)
            if start + 1 < end {
                for index in (start + 1)..<end {
                    value += "\n" + lines[index]
                }
            }
            guard let parsed = parseSingleValue(value) else {
                return nil
            }
            values.append(parsed)
        }

        return merge(values)
    }

    private enum SingleValue {
        case null
        case list([KeyMappingEntry])
    }

    private static func parseSingleValue(_ hidutilOutput: String) -> SingleValue? {
        let trimmed = hidutilOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "(null)" {
            return .null
        }
        guard trimmed.hasPrefix("("), trimmed.hasSuffix(")") else {
            return nil
        }

        let body = trimmed.dropFirst().dropLast()
        var entries: [KeyMappingEntry] = []
        var rest = body[...]

        while let open = rest.firstIndex(of: "{") {
            let prefix = rest[..<open]
            if prefix.contains(where: { !$0.isWhitespace && $0 != "," }) {
                return nil
            }
            guard let close = rest[open...].firstIndex(of: "}") else {
                return nil
            }
            let block = rest[rest.index(after: open)..<close]
            guard let entry = entry(from: block) else {
                return nil
            }
            entries.append(entry)
            rest = rest[rest.index(after: close)...]
        }

        if rest.contains(where: { !$0.isWhitespace && $0 != "," }) {
            return nil
        }
        return .list(entries)
    }

    /// Строка начала записи таблицы: шестнадцатеричный ID с первой позиции,
    /// слово `UserKeyMapping` и начало значения до конца строки.
    private static func tableEntryValue(in line: Substring) -> Substring? {
        var index = line.startIndex
        guard index < line.endIndex, line[index].isHexDigit else {
            return nil
        }
        while index < line.endIndex, line[index].isHexDigit {
            index = line.index(after: index)
        }
        guard index < line.endIndex, line[index].isWhitespace else {
            return nil
        }
        while index < line.endIndex, line[index].isWhitespace {
            index = line.index(after: index)
        }
        let wordStart = index
        while index < line.endIndex, !line[index].isWhitespace {
            index = line.index(after: index)
        }
        guard line[wordStart..<index] == "UserKeyMapping" else {
            return nil
        }
        guard index < line.endIndex, line[index].isWhitespace else {
            return nil
        }
        while index < line.endIndex, line[index].isWhitespace {
            index = line.index(after: index)
        }
        return line[index...]
    }

    private static func merge(_ values: [SingleValue]) -> KeyMappingReading? {
        var participating: [[KeyMappingEntry]] = []
        for value in values {
            switch value {
            case .null:
                continue
            case .list(let entries):
                participating.append(entries)
            }
        }
        guard let firstList = participating.first else {
            return KeyMappingReading(entries: [], capsLockRemapPartial: false)
        }

        let isOurs: (KeyMappingEntry) -> Bool = { $0.src == capsLock && $0.dst == f18 }
        let foreignLists = participating.map { $0.filter { !isOurs($0) } }
        let foreign = foreignLists[0]
        guard foreignLists.allSatisfy({ $0 == foreign }) else {
            return nil
        }

        let total = participating.count
        let oursCount = participating.filter { list in list.contains(where: isOurs) }.count
        if oursCount == 0 {
            return KeyMappingReading(entries: foreign, capsLockRemapPartial: false)
        }
        if oursCount == total {
            return KeyMappingReading(entries: firstList, capsLockRemapPartial: false)
        }
        return KeyMappingReading(
            entries: foreign + [KeyMappingEntry(src: capsLock, dst: f18)],
            capsLockRemapPartial: true
        )
    }

    /// Аргумент для `hidutil property --set`: JSON с десятичными числами.
    public static func setArgument(for entries: [KeyMappingEntry]) -> String {
        let objects = entries.map { entry in
            "{\"HIDKeyboardModifierMappingSrc\":\(entry.src),"
                + "\"HIDKeyboardModifierMappingDst\":\(entry.dst)}"
        }
        return "{\"UserKeyMapping\":[\(objects.joined(separator: ","))]}"
    }

    /// Список решается по самой записи; «наша она или чужая» классифицирует
    /// `HidutilCapsLockRemapper` по файлу владения.
    public static func decideInstall(
        current: [KeyMappingEntry],
        ownership: RemapOwnershipState
    ) -> InstallDecision {
        if let existing = current.first(where: { $0.src == capsLock }) {
            if existing.dst != f18 {
                return .conflict(existingDst: existing.dst)
            }
            return .useExisting
        }
        // Потерянную запись восстанавливаем независимо от этапа файла владения:
        // «наша она или чужая» решает вызывающий по самому файлу.
        return .install(newList: current + [KeyMappingEntry(src: capsLock, dst: f18)])
    }

    /// `nil` — ничего не менять: снимать нечего или владение не наше.
    public static func decideUninstall(
        current: [KeyMappingEntry],
        ownership: RemapOwnershipState
    ) -> [KeyMappingEntry]? {
        guard ownership != .absent,
              let index = current.firstIndex(where: { $0.src == capsLock && $0.dst == f18 })
        else {
            return nil
        }
        var remaining = current
        remaining.remove(at: index)
        return remaining
    }

    /// Внутри блока ровно два поля, каждое — отдельное утверждение до `;`.
    private static func entry(from block: Substring) -> KeyMappingEntry? {
        let statements = block
            .split(separator: ";", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard statements.count == 2 else {
            return nil
        }

        var src: UInt64?
        var dst: UInt64?
        for statement in statements {
            guard let field = field(from: statement) else {
                return nil
            }
            switch field.key {
            case "HIDKeyboardModifierMappingSrc":
                guard src == nil else { return nil }
                src = field.value
            case "HIDKeyboardModifierMappingDst":
                guard dst == nil else { return nil }
                dst = field.value
            default:
                return nil
            }
        }
        guard let src, let dst else {
            return nil
        }
        return KeyMappingEntry(src: src, dst: dst)
    }

    private static func field(from statement: String) -> (key: String, value: UInt64)? {
        let parts = statement.split(separator: "=", omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            return nil
        }
        let key = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let value = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty,
              // Только десятичные цифры: `0x` и знаки — отклонение.
              value.unicodeScalars.allSatisfy({ $0.value >= 48 && $0.value <= 57 }),
              let number = UInt64(value)
        else {
            return nil
        }
        return (key, number)
    }
}
