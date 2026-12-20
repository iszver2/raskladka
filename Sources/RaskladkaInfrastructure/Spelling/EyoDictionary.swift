import Foundation
import RaskladkaApplication
import RaskladkaDomain

/// Словарь однозначной ёфикации (`Resources/Yo/safe.txt`).
/// `@unchecked Sendable`: после разбора в `init` состояние не меняется.
public final class EyoDictionary: YoLookup, @unchecked Sendable {
    private struct Entry {
        let word: String
        let lowercaseOnly: Bool
    }

    private var regular: [String: Entry] = [:]
    private var names: [String: String] = [:]
    private var formCount = 0

    public init(text: String) {
        for rawLine in text.split(whereSeparator: { $0.isNewline }) {
            var line = String(rawLine)
            if let comment = line.firstIndex(of: "#") {
                line = String(line[..<comment])
            }
            line = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            var lowercaseOnly = false
            if line.hasPrefix("_") {
                lowercaseOnly = true
                line.removeFirst()
            }
            guard !line.isEmpty else { continue }

            for form in Self.expand(line) {
                guard form.contains("ё") || form.contains("Ё") else { continue }
                formCount += 1
                let isName = form.first?.isUppercase ?? false
                let folded = Self.foldYo(form)
                if isName {
                    names[Self.capitalizedKey(folded)] = form
                } else {
                    regular[folded.lowercased()] = Entry(word: form, lowercaseOnly: lowercaseOnly)
                }
            }
        }
    }

    public convenience init?(contentsOf url: URL) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        self.init(text: text)
    }

    public var count: Int {
        formCount
    }

    public func restore(_ word: String) -> String? {
        guard !word.isEmpty,
              !word.contains("ё"), !word.contains("Ё"),
              word.contains("е") || word.contains("Е")
        else {
            return nil
        }

        let capitalizedInput = word.first?.isUppercase ?? false
        if capitalizedInput {
            let key = Self.capitalizedKey(word)
            if let found = names[key] {
                return YoCase.apply(caseOf: word, to: found)
            }
        }

        let lower = word.lowercased()
        guard let entry = regular[lower] else { return nil }
        if entry.lowercaseOnly && capitalizedInput { return nil }
        return YoCase.apply(caseOf: word, to: entry.word)
    }

    private static func expand(_ pattern: String) -> [String] {
        guard let open = pattern.firstIndex(of: "("), pattern.hasSuffix(")") else {
            return [pattern]
        }
        let base = String(pattern[..<open])
        let insideStart = pattern.index(after: open)
        let insideEnd = pattern.index(before: pattern.endIndex)
        guard insideStart <= insideEnd else { return [pattern] }
        let inside = pattern[insideStart..<insideEnd]
        return inside.split(separator: "|", omittingEmptySubsequences: false)
            .map { base + String($0) }
    }

    private static func foldYo(_ text: String) -> String {
        text.replacingOccurrences(of: "ё", with: "е")
            .replacingOccurrences(of: "Ё", with: "Е")
    }

    private static func capitalizedKey(_ text: String) -> String {
        let lower = text.lowercased()
        guard let first = lower.first else { return lower }
        return String(first).uppercased() + String(lower.dropFirst())
    }
}
