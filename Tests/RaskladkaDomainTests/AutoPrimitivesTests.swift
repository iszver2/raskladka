import Testing
import RaskladkaDomain

@Suite("WordScript")
struct WordScriptTests {
    @Test("Алфавит слова")
    func detectsScript() {
        #expect(WordScript.of("привет") == .cyrillic)
        #expect(WordScript.of("Ёлка") == .cyrillic)
        #expect(WordScript.of("hello") == .latin)
        #expect(WordScript.of("Well-known") == .latin)
        #expect(WordScript.of("кто-то") == .cyrillic)
        #expect(WordScript.of("") == nil)
        #expect(WordScript.of("приветhello") == nil)
        #expect(WordScript.of("abc123") == nil)
        #expect(WordScript.of("тест1") == nil)
        #expect(WordScript.of("-слово") == nil)
        #expect(WordScript.of("слово-") == nil)
        #expect(WordScript.of("сло--во") == nil)
        #expect(WordScript.of("-") == nil)
        #expect(WordScript.of("привет!") == nil)
    }
}

@Suite("TokenCore")
struct TokenCoreTests {
    @Test("Края и ядро")
    func splitsEdges() {
        let plain = TokenCore(token: "еще")
        #expect(plain.leading == "")
        #expect(plain.core == "еще")
        #expect(plain.trailing == "")
        #expect(plain.rebuilt(withCore: plain.core) == "еще")

        let surrounded = TokenCore(token: "«еще»,")
        #expect(surrounded.leading == "«")
        #expect(surrounded.core == "еще")
        #expect(surrounded.trailing == "»,")
        #expect(surrounded.rebuilt(withCore: "ещё") == "«ещё»,")

        let internalPunctuation = TokenCore(token: "k.,jdm")
        #expect(internalPunctuation.leading == "")
        #expect(internalPunctuation.core == "k.,jdm")
        #expect(internalPunctuation.trailing == "")
        #expect(internalPunctuation.rebuilt(withCore: internalPunctuation.core) == "k.,jdm")

        let noLetters = TokenCore(token: "?!")
        #expect(noLetters.leading == "?!")
        #expect(noLetters.core == "")
        #expect(noLetters.trailing == "")
        #expect(noLetters.rebuilt(withCore: "") == "?!")
    }

    @Test("Описание не раскрывает текст")
    func descriptionIsSafe() {
        let token = TokenCore(token: "«секрет»,")
        #expect(!String(describing: token).contains("секрет"))
    }
}

@Suite("YoCase")
struct YoCaseTests {
    @Test("Перенос регистра")
    func transfersCase() {
        #expect(YoCase.apply(caseOf: "еще", to: "ещё") == "ещё")
        #expect(YoCase.apply(caseOf: "Еще", to: "ещё") == "Ещё")
        #expect(YoCase.apply(caseOf: "ЕЩЕ", to: "ещё") == "ЕЩЁ")
        #expect(YoCase.apply(caseOf: "зЕлЕный", to: "зелёный") == "зЕлЁный")
        #expect(YoCase.apply(caseOf: "Ещ", to: "ещё") == "ещё")
    }
}

@Suite("TypoRule")
struct TypoRuleTests {
    @Test("Положительные операции")
    func recognizesOperations() {
        #expect(TypoRule.operation(from: "попросл", to: "попросил") == .omission)
        #expect(TypoRule.operation(from: "просл", to: "просил") == .omission)
        #expect(TypoRule.operation(from: "агенство", to: "агентство") == .omission)

        #expect(TypoRule.operation(from: "првиет", to: "привет") == .transposition)
        #expect(TypoRule.operation(from: "teh", to: "the") == .transposition)
        #expect(TypoRule.operation(from: "кокша", to: "кошка") == .transposition)

        #expect(TypoRule.operation(from: "молокоо", to: "молоко") == .doubledLetter)
        #expect(TypoRule.operation(from: "приввет", to: "привет") == .doubledLetter)
        #expect(TypoRule.operation(from: "сслово", to: "слово") == .doubledLetter)
    }

    @Test("Отрицательные случаи")
    func rejectsNonMechanicalChanges() {
        #expect(TypoRule.operation(from: "превет", to: "привет") == nil)
        #expect(TypoRule.operation(from: "првит", to: "привет") == nil)
        #expect(TypoRule.operation(from: "слово", to: "слово") == nil)
        #expect(TypoRule.operation(from: "приветх", to: "привет") == nil)
        #expect(TypoRule.operation(from: "прижвет", to: "привет") == nil)
        #expect(TypoRule.operation(from: "олсво", to: "слово") == nil)
    }
}

@Suite("TypoRule.choose")
struct TypoChooseTests {
    @Test("Выбор единственного годного первого кандидата")
    func picksUniqueCandidate() {
        #expect(
            TypoRule.choose(
                word: "попросл",
                candidates: ["попросил", "попорол", "попроси"]
            ) == "попросил"
        )
        #expect(
            TypoRule.choose(
                word: "агенство",
                candidates: ["агентство", "агентов"]
            ) == "агентство"
        )
        #expect(
            TypoRule.choose(
                word: "просл",
                candidates: ["просил", "просил"]
            ) == nil
        )
        #expect(TypoRule.choose(word: "просл", candidates: ["просил"]) == nil)
    }

    @Test("Отказы выбора кандидата")
    func refusesInvalidChoices() {
        #expect(
            TypoRule.choose(
                word: "молокоо",
                candidates: ["молоко", "молока", "молоком"]
            ) == nil
        )
        #expect(
            TypoRule.choose(
                word: "попросл",
                candidates: ["попорол", "попросил"]
            ) == "попросил"
        )
        // Растянутое окончание не исправляется, даже если до словарного слова один пропуск.
        #expect(
            TypoRule.choose(
                word: "крутоо",
                candidates: ["крутого", "круто"]
            ) == nil
        )
        #expect(
            TypoRule.choose(
                word: "превет",
                candidates: ["пресет", "ревет", "преет"]
            ) == nil
        )
        #expect(TypoRule.choose(word: "деплой", candidates: ["теплой"]) == nil)
        #expect(TypoRule.choose(word: "спс", candidates: ["спас"]) == nil)
        #expect(TypoRule.choose(word: "Знайкаа", candidates: ["Знайка"]) == nil)
        #expect(TypoRule.choose(word: "рпвиет", candidates: ["привет"]) == nil)
        #expect(
            TypoRule.choose(
                word: "попросл",
                candidates: Array(repeating: "нечто", count: 10) + ["попросил"]
            ) == nil
        )
        #expect(
            TypoRule.choose(word: "просл", candidates: ["просил", "просил"]) == nil
        )
    }

    @Test("Кандидат с лишней буквой в конце не считается пропуском")
    func refusesAppendedLetter() {
        #expect(
            TypoRule.choose(word: "телеграм", candidates: ["телеграмм"]) == nil
        )
        #expect(
            TypoRule.choose(word: "попросл", candidates: ["попросил"]) == "попросил"
        )
        #expect(
            TypoRule.choose(word: "агенство", candidates: ["агентство"]) == "агентство"
        )
    }
}

@Suite("TokenGate")
struct TokenGateTests {
    @Test("Годные куски")
    func acceptsTokens() {
        let plain = TokenGate.core(of: "еще")
        #expect(plain?.core == "еще")
        #expect(plain?.leading == "")
        #expect(plain?.trailing == "")

        let quoted = TokenGate.core(of: "«еще»,")
        #expect(quoted?.leading == "«")
        #expect(quoted?.core == "еще")
        #expect(quoted?.trailing == "»,")

        let hyphenated = TokenGate.core(of: "кто-то")
        #expect(hyphenated?.core == "кто-то")
    }

    @Test("Отказы куска")
    func rejectsTokens() {
        #expect(TokenGate.core(of: "@слово") == nil)
        #expect(TokenGate.core(of: "#слово") == nil)
        #expect(TokenGate.core(of: "слово123") == nil)
        #expect(TokenGate.core(of: "сло_во") == nil)
        #expect(TokenGate.core(of: String(repeating: "а", count: 31)) == nil)
        #expect(TokenGate.core(of: "?!") == nil)
        #expect(TokenGate.core(of: "") == nil)
    }
}

@Suite("AutoSwitchRule")
struct AutoSwitchRuleTests {
    @Test("Таблица решений автопереключения")
    func switchDecisions() {
        #expect(
            AutoSwitchRule.shouldSwitch(
                typedCore: "ghbdtn",
                convertedCore: "привет",
                typedIsWord: false,
                convertedIsWord: true,
                convertedIsCommonShort: false
            )
        )
        #expect(
            !AutoSwitchRule.shouldSwitch(
                typedCore: "kubectl",
                convertedCore: "лгиусед",
                typedIsWord: false,
                convertedIsWord: false,
                convertedIsCommonShort: false
            )
        )
        #expect(
            !AutoSwitchRule.shouldSwitch(
                typedCore: "git",
                convertedCore: "пше",
                typedIsWord: true,
                convertedIsWord: false,
                convertedIsCommonShort: false
            )
        )
        #expect(
            !AutoSwitchRule.shouldSwitch(
                typedCore: "ok",
                convertedCore: "щл",
                typedIsWord: true,
                convertedIsWord: true,
                convertedIsCommonShort: false
            )
        )
        #expect(
            !AutoSwitchRule.shouldSwitch(
                typedCore: "d",
                convertedCore: "в",
                typedIsWord: true,
                convertedIsWord: false,
                convertedIsCommonShort: false
            )
        )
        #expect(
            AutoSwitchRule.shouldSwitch(
                typedCore: "руддщ",
                convertedCore: "hello",
                typedIsWord: false,
                convertedIsWord: true,
                convertedIsCommonShort: false
            )
        )
        #expect(
            !AutoSwitchRule.shouldSwitch(
                typedCore: "деплой",
                convertedCore: "ltgkjq",
                typedIsWord: false,
                convertedIsWord: false,
                convertedIsCommonShort: false
            )
        )
    }

    @Test("Длины, регистр, дефис и алфавит")
    func caseAndLength() {
        #expect(
            AutoSwitchRule.shouldSwitch(
                typedCore: "ghbdtn",
                convertedCore: "Привет",
                typedIsWord: false,
                convertedIsWord: true,
                convertedIsCommonShort: false
            )
        )
        #expect(
            !AutoSwitchRule.shouldSwitch(
                typedCore: "ghbdtn",
                convertedCore: "пРивет",
                typedIsWord: false,
                convertedIsWord: true,
                convertedIsCommonShort: false
            )
        )
        #expect(
            !AutoSwitchRule.shouldSwitch(
                typedCore: "ghbdtn",
                convertedCore: "ПРИВЕТ",
                typedIsWord: false,
                convertedIsWord: true,
                convertedIsCommonShort: false
            )
        )
        #expect(
            !AutoSwitchRule.shouldSwitch(
                typedCore: "ghbdtn",
                convertedCore: "при-вет",
                typedIsWord: false,
                convertedIsWord: true,
                convertedIsCommonShort: false
            )
        )
        #expect(
            !AutoSwitchRule.shouldSwitch(
                typedCore: "gh",
                convertedCore: "привет",
                typedIsWord: false,
                convertedIsWord: true,
                convertedIsCommonShort: false
            )
        )
        #expect(
            !AutoSwitchRule.shouldSwitch(
                typedCore: "ghbdtn",
                convertedCore: "пр",
                typedIsWord: false,
                convertedIsWord: true,
                convertedIsCommonShort: false
            )
        )
        #expect(
            !AutoSwitchRule.shouldSwitch(
                typedCore: "ghbdtn",
                convertedCore: "abc123",
                typedIsWord: false,
                convertedIsWord: true,
                convertedIsCommonShort: false
            )
        )
    }

    @Test("Трёхбуквенное ядро переключается только из списка частых слов")
    func threeLetterCoreRequiresCommonShort() {
        #expect(
            !AutoSwitchRule.shouldSwitch(
                typedCore: "xnj",
                convertedCore: "что",
                typedIsWord: false,
                convertedIsWord: true,
                convertedIsCommonShort: false
            )
        )
        #expect(
            AutoSwitchRule.shouldSwitch(
                typedCore: "xnj",
                convertedCore: "что",
                typedIsWord: false,
                convertedIsWord: true,
                convertedIsCommonShort: true
            )
        )
        #expect(
            AutoSwitchRule.shouldSwitch(
                typedCore: "ghbd",
                convertedCore: "прив",
                typedIsWord: false,
                convertedIsWord: true,
                convertedIsCommonShort: false
            )
        )
    }
}

@Suite("TextCorrection")
struct TextCorrectionTests {
    @Test("Создание, удаление и обратная замена")
    func createsAndInverts() throws {
        let layoutA = LayoutID(rawValue: "layout.a")
        let layoutB = LayoutID(rawValue: "layout.b")
        let correction = try #require(
            TextCorrection(
                expectedText: "еще ",
                insertText: "ещё ",
                switchTo: layoutB,
                restoreLayout: layoutA,
                kinds: [.yo]
            )
        )
        #expect(correction.expectedText == "еще ")
        #expect(correction.insertText == "ещё ")
        #expect(correction.deleteCount == 4)
        #expect(correction.switchTo == layoutB)
        #expect(correction.restoreLayout == layoutA)
        #expect(correction.kinds == [.yo])
        #expect(TextCorrection.maxLength == 41)

        let inverse = correction.inverse
        #expect(inverse.expectedText == "ещё ")
        #expect(inverse.insertText == "еще ")
        #expect(inverse.deleteCount == 4)
        #expect(inverse.switchTo == layoutA)
        #expect(inverse.restoreLayout == layoutB)
        #expect(inverse.kinds == [.yo])
        #expect(inverse.inverse == correction)
    }

    @Test("Отказы при недопустимых данных")
    func refusesInvalidInput() {
        let kinds: Set<AutoKind> = [.yo]
        #expect(
            TextCorrection(
                expectedText: "",
                insertText: "a",
                switchTo: nil,
                restoreLayout: nil,
                kinds: kinds
            ) == nil
        )
        #expect(
            TextCorrection(
                expectedText: "a",
                insertText: "",
                switchTo: nil,
                restoreLayout: nil,
                kinds: kinds
            ) == nil
        )
        #expect(
            TextCorrection(
                expectedText: "a",
                insertText: "a",
                switchTo: nil,
                restoreLayout: nil,
                kinds: kinds
            ) == nil
        )
        #expect(
            TextCorrection(
                expectedText: String(repeating: "a", count: 42),
                insertText: "b",
                switchTo: nil,
                restoreLayout: nil,
                kinds: kinds
            ) == nil
        )
        #expect(
            TextCorrection(
                expectedText: "a",
                insertText: String(repeating: "b", count: 42),
                switchTo: nil,
                restoreLayout: nil,
                kinds: kinds
            ) == nil
        )
        #expect(
            TextCorrection(
                expectedText: "a",
                insertText: "b",
                switchTo: nil,
                restoreLayout: nil,
                kinds: []
            ) == nil
        )
        #expect(
            TextCorrection(
                expectedText: String(repeating: "a", count: 41),
                insertText: "b",
                switchTo: nil,
                restoreLayout: nil,
                kinds: kinds
            ) != nil
        )
    }

    @Test("Описание не раскрывает текст")
    func descriptionIsSafe() throws {
        let correction = try #require(
            TextCorrection(
                expectedText: "секрет",
                insertText: "секрит",
                switchTo: nil,
                restoreLayout: nil,
                kinds: [.typo]
            )
        )
        #expect(!String(describing: correction).contains("секрет"))
        #expect(!String(describing: correction).contains("секрит"))
    }
}
