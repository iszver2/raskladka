import Foundation

/// Одна механическая операция опечатки.
public enum TypoOperation: Sendable, Equatable {
    case omission
    case transposition
    case doubledLetter
}

/// Правила выбора исправления механической опечатки.
public enum TypoRule {
    /// Одна механическая операция, превращающая правильное слово `candidate` в набранное `word`; иначе nil.
    public static func operation(from word: String, to candidate: String) -> TypoOperation? {
        let typed = Array(word)
        let correct = Array(candidate)
        guard typed != correct else { return nil }

        if correct.count == typed.count + 1 {
            for index in correct.indices {
                var reduced = correct
                reduced.remove(at: index)
                if reduced == typed {
                    return .omission
                }
            }
            return nil
        }

        if typed.count == correct.count + 1 {
            for index in typed.indices {
                let equalsNeighbour = (index > 0 && typed[index] == typed[index - 1])
                    || (index + 1 < typed.count && typed[index] == typed[index + 1])
                guard equalsNeighbour else { continue }
                var reduced = typed
                reduced.remove(at: index)
                if reduced == correct {
                    return .doubledLetter
                }
            }
            return nil
        }

        if typed.count == correct.count {
            var differing: [Int] = []
            for index in typed.indices where typed[index] != correct[index] {
                differing.append(index)
                if differing.count > 2 { return nil }
            }
            guard differing.count == 2,
                  differing[1] == differing[0] + 1
            else { return nil }
            let first = differing[0]
            let second = differing[1]
            guard typed[first] == correct[second],
                  typed[second] == correct[first]
            else { return nil }
            return .transposition
        }

        return nil
    }

    /// Выбор исправления (п. 4 проекта); nil — не исправлять.
    public static func choose(word: String, candidates: [String]) -> String? {
        guard let script = WordScript.of(word),
              !word.contains("-"),
              word.count >= 6,
              word == word.lowercased()
        else {
            return nil
        }

        // Повтор буквы в конце («крутоо», «дааа») — обычно намеренное растягивание,
        // а не опечатка: такие слова не исправляются.
        let letters = Array(word)
        if letters.count >= 2, letters[letters.count - 1] == letters[letters.count - 2] {
            return nil
        }
        let firstLetter = word.first
        var seen = Set<String>()
        var eligible: String?
        var eligibleCount = 0

        for candidate in candidates.prefix(10) {
            guard seen.insert(candidate).inserted else { continue }
            let isAppendedLetter = candidate.count == letters.count + 1
                && Array(candidate.dropLast()) == letters
            guard WordScript.of(candidate) == script,
                  !candidate.contains("-"),
                  candidate == candidate.lowercased(),
                  candidate.first == firstLetter,
                  !isAppendedLetter,
                  let operation = operation(from: word, to: candidate),
                  operation == .omission || operation == .transposition
            else {
                continue
            }
            eligible = candidate
            eligibleCount += 1
        }

        // Порядок вариантов у проверки орфографии непостоянен от запуска к запуску,
        // поэтому место кандидата в списке не учитывается: важна единственность.
        guard eligibleCount == 1 else { return nil }
        return eligible
    }
}
