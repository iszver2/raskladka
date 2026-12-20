import Carbon
import CoreFoundation
import CoreGraphics
import Foundation
import RaskladkaApplication
import RaskladkaDomain
import RaskladkaInfrastructure

/// Командная строка FR-8. Вывод — по-русски.
public enum CLI {
    public static func run(arguments: [String]) -> Int32 {
        let arguments = Array(arguments.dropFirst())
        guard let command = arguments.first else {
            error("интерфейс ещё не реализован")
            return 1
        }
        let rest = Array(arguments.dropFirst())

        switch command {
        case "convert":
            return convert(rest)
        case "layouts":
            return layouts()
        case "doctor":
            return doctor()
        case "probe":
            return probe(rest)
        case "spell":
            return spell(rest)
        case "yo":
            return yo(rest)
        case "auto":
            return auto(rest)
        case "restore-capslock":
            return restoreCapsLock()
        case "help", "--help":
            printHelp(to: .standardOutput)
            return 0
        default:
            printHelp(to: .standardError)
            return 2
        }
    }

    // MARK: - convert

    private static func convert(_ arguments: [String]) -> Int32 {
        var fromID: String?
        var toID: String?
        var textParts: [String] = []
        var index = 0

        while index < arguments.count {
            switch arguments[index] {
            case "--from":
                guard index + 1 < arguments.count else {
                    return usageError("после --from нужен идентификатор раскладки")
                }
                fromID = arguments[index + 1]
                index += 2
            case "--to":
                guard index + 1 < arguments.count else {
                    return usageError("после --to нужен идентификатор раскладки")
                }
                toID = arguments[index + 1]
                index += 2
            default:
                textParts.append(arguments[index])
                index += 1
            }
        }

        if (fromID == nil) != (toID == nil) {
            return usageError("--from и --to задаются вместе")
        }

        let text = textParts.isEmpty ? readStandardInput() : textParts.joined(separator: " ")

        let source: KeyboardLayout
        let target: KeyboardLayout

        if let fromID, let toID {
            guard let sourceLayout = TISLayoutCatalog.installedLayout(
                id: LayoutID(rawValue: fromID)
            ) else {
                error("раскладка не найдена: \(fromID)")
                return 1
            }
            guard let targetLayout = TISLayoutCatalog.installedLayout(
                id: LayoutID(rawValue: toID)
            ) else {
                error("раскладка не найдена: \(toID)")
                return 1
            }
            source = sourceLayout
            target = targetLayout
        } else {
            let catalog = TISLayoutCatalog()
            let enabled = catalog.enabledLayouts()
            guard let pair = LayoutPair.automatic(from: enabled) else {
                error("не удалось составить пару раскладок")
                return 1
            }
            let detected = SourceLayoutDetector().detect(
                text: text,
                pair: pair,
                current: catalog.currentLayoutID()
            )
            source = detected
            target = pair.other(than: detected.id)
        }

        output(TextConverter().convert(text, from: source, to: target))
        return 0
    }

    // MARK: - layouts

    private static func layouts() -> Int32 {
        let details = TISLayoutCatalog().enabledLayoutDetails()
        guard !details.isEmpty else {
            output("Включённых раскладок нет.")
            return 0
        }

        let pair = LayoutPair.automatic(from: details.map(\.layout))
        output("Включённые раскладки (\(details.count)):")
        for detail in details {
            let inPair = pair?.contains(detail.layout.id) ?? false
            let mark = inPair ? " *" : ""
            output(
                "  \(detail.layout.id.rawValue) — \(detail.layout.name)"
                    + " [\(scriptName(detail.layout.script))],"
                    + " записей: \(entryCount(detail.layout)),"
                    + " мёртвых: \(detail.deadKeys),"
                    + " ошибок: \(detail.errors)\(mark)"
            )
        }

        if let pair {
            output(
                "Пара: \(pair.first.id.rawValue) ↔ \(pair.second.id.rawValue)"
                    + " (\(pair.first.name) / \(pair.second.name))"
            )
        } else {
            output("Пара раскладок не составлена.")
        }
        return 0
    }

    // MARK: - doctor

    private static func doctor() -> Int32 {
        let permissions = AccessibilityPermission.status()
        output("Разрешения:")
        output("  Универсальный доступ: \(yesNo(permissions.axTrusted))")
        output("  Мониторинг ввода: \(yesNo(permissions.listenAccess))")
        output("  Отправка событий: \(yesNo(permissions.postAccess))")

        output("Защищённый ввод: \(yesNo(CarbonSecureInputProbe().isSecureInputActive()))")
        output("Автозапуск: \(loginItemDescription(SMAppServiceLoginItem().status()))")

        let remapper = HidutilCapsLockRemapper()
        output("Caps Lock: \(capsLockDescription(remapper.status()))")
        output("Файл владения Caps Lock: \(ownershipStateDescription(remapper.ownershipState()))")

        if let reading = remapper.currentReading() {
            if reading.entries.isEmpty {
                output("UserKeyMapping: пусто")
            } else {
                output("UserKeyMapping:")
                for entry in reading.entries {
                    output("  \(entry.src) (\(hex(entry.src))) → \(entry.dst) (\(hex(entry.dst)))")
                }
            }
            if reading.capsLockRemapPartial {
                output("  Caps Lock → F18 есть не у всех служб HID")
            }
        } else {
            output("UserKeyMapping: не удалось прочитать")
        }

        let details = TISLayoutCatalog().enabledLayoutDetails()
        if let pair = LayoutPair.automatic(from: details.map(\.layout)) {
            output(
                "Пара раскладок: \(pair.first.id.rawValue) ↔ \(pair.second.id.rawValue)"
                    + " (\(pair.first.name) / \(pair.second.name))"
            )
        } else {
            output("Пара раскладок: не составлена")
        }

        let store = JSONSettingsStore()
        let loaded = store.load()
        output("Настройки: \(store.url.path) [\(fileStatusName(loaded.fileStatus))]")
        if loaded.issues.isEmpty {
            output("Замечания проверки: нет")
        } else {
            let issues = loaded.issues.map(issueName).joined(separator: ", ")
            output("Замечания проверки: \(issues)")
        }
        let doctorSettings = loaded.settings
        output(
            "Автоисправления: ёфикация \(yesNo(doctorSettings.autoYo)),"
                + " опечатки \(yesNo(doctorSettings.autoFixTypos)),"
                + " раскладка \(yesNo(doctorSettings.autoSwitchLayout)),"
                + " без сверки \(yesNo(doctorSettings.autoAllowUnverified))"
        )

        output("Тип клавиатуры: \(LMGetKbdType())")
        return 0
    }

    // MARK: - spell

    private static func spell(_ arguments: [String]) -> Int32 {
        var word: String?
        var language: SpellLanguage?
        var index = 0
        while index < arguments.count {
            switch arguments[index] {
            case "--lang":
                guard index + 1 < arguments.count else {
                    return usageError("после --lang нужен язык ru или en")
                }
                let value = arguments[index + 1]
                switch value {
                case "ru":
                    language = .russian
                case "en":
                    language = .english
                default:
                    return usageError("язык задаётся как ru или en: \(value)")
                }
                index += 2
            default:
                guard word == nil else {
                    return usageError("нужно одно слово: raskladka spell <слово> [--lang ru|en]")
                }
                word = arguments[index]
                index += 1
            }
        }

        guard let word else {
            return usageError("нужно слово: raskladka spell <слово> [--lang ru|en]")
        }

        let defaultLanguage = WordScript.of(word).map(SpellLanguage.of) ?? .english
        let chosenLanguage = language ?? defaultLanguage
        let checker = SystemSpellChecker()
        output("Слово: \(yesNo(checker.isWord(word, language: chosenLanguage)))")
        let variants = checker.guesses(word, language: chosenLanguage)
        if variants.isEmpty {
            output("Варианты: нет")
        } else {
            output("Варианты: \(variants.joined(separator: ", "))")
        }
        return 0
    }

    // MARK: - yo

    private static func yo(_ arguments: [String]) -> Int32 {
        guard arguments.count == 1, let word = arguments.first, !word.isEmpty else {
            return usageError("нужно слово: raskladka yo <слово>")
        }
        guard let url = YoResources.locate("safe.txt"),
              let dictionary = EyoDictionary(contentsOf: url)
        else {
            error("Словарь ёфикации не найден")
            return 1
        }

        if let restored = dictionary.restore(word) {
            output(restored)
        } else {
            output("без изменений")
        }
        return 0
    }

    // MARK: - auto

    private static func auto(_ arguments: [String]) -> Int32 {
        var word: String?
        var layoutFlag: String?
        var only: String?
        var allowUnverified = false
        var index = 0

        while index < arguments.count {
            switch arguments[index] {
            case "--layout":
                guard index + 1 < arguments.count else {
                    return usageError("после --layout нужен ru или en")
                }
                let value = arguments[index + 1]
                guard value == "ru" || value == "en" else {
                    return usageError("раскладка задаётся как ru или en: \(value)")
                }
                layoutFlag = value
                index += 2
            case "--only":
                guard index + 1 < arguments.count else {
                    return usageError("после --only нужен yo, typo или switch")
                }
                let value = arguments[index + 1]
                guard value == "yo" || value == "typo" || value == "switch" else {
                    return usageError("--only: yo, typo или switch: \(value)")
                }
                only = value
                index += 2
            case "--unverified":
                allowUnverified = true
                index += 1
            default:
                guard word == nil else {
                    return usageError(
                        "нужно одно слово: raskladka auto [<слово>]"
                            + " [--layout ru|en] [--only yo|typo|switch] [--unverified]"
                    )
                }
                word = arguments[index]
                index += 1
            }
        }

        let text = word ?? readFirstLineStandardInput()

        let catalog = TISLayoutCatalog()
        guard let pair = LayoutPair.automatic(from: catalog.enabledLayouts()) else {
            error("не удалось составить пару раскладок")
            return 1
        }

        let layout: KeyboardLayout
        if let layoutFlag {
            layout = layoutFlag == "ru" ? pair.second : pair.first
        } else {
            let script = WordScript.of(TokenCore(token: text).core)
            layout = script == .cyrillic ? pair.second : pair.first
        }

        var keys: [TypedKey] = []
        for character in text {
            if character == " " {
                keys.append(
                    TypedKey(
                        stroke: KeyStroke(keyCode: .space, level: .plain),
                        text: " ",
                        layout: layout.id
                    )
                )
                continue
            }
            guard let stroke = strokeForCharacter(character, in: layout) else {
                error("Слово нельзя набрать в этой раскладке")
                return 1
            }
            keys.append(
                TypedKey(stroke: stroke, text: String(character), layout: layout.id)
            )
        }
        keys.append(
            TypedKey(
                stroke: KeyStroke(keyCode: .space, level: .plain),
                text: " ",
                layout: layout.id
            )
        )

        var settings = Settings()
        settings.autoYo = true
        settings.autoFixTypos = true
        settings.autoSwitchLayout = true
        switch only {
        case "yo":
            settings.autoFixTypos = false
            settings.autoSwitchLayout = false
        case "typo":
            settings.autoYo = false
            settings.autoSwitchLayout = false
        case "switch":
            settings.autoYo = false
            settings.autoFixTypos = false
        default:
            break
        }
        settings.autoAllowUnverified = allowUnverified

        let skipBeforeDot: Set<String>
        if let url = YoResources.locate("skip-before-dot.txt") {
            skipBeforeDot = YoResources.loadSkipBeforeDot(url: url)
        } else {
            skipBeforeDot = []
        }
        let shortWords: Set<String>
        if let url = YoResources.locate("short-words.txt") {
            shortWords = YoResources.loadWordList(url: url)
        } else {
            shortWords = []
        }

        let advisor = AutoCorrectionAdvisor(
            spell: SystemSpellChecker(),
            yo: {
                guard let url = YoResources.locate("safe.txt") else { return nil }
                return EyoDictionary(contentsOf: url)
            },
            skipBeforeDot: skipBeforeDot,
            shortWords: shortWords,
            exceptions: SessionExceptions()
        )
        let segment = WordSegment(range: 0..<keys.count, keys: keys)
        let query = AutoQuery(
            segment: segment,
            epoch: 0,
            bufferRevision: 0,
            pair: pair,
            currentLayout: catalog.currentLayoutID(),
            frontmostBundleID: nil,
            settings: settings,
            precededBySpaceInBuffer: true
        )

        guard let decision = advisor.advise(query) else {
            output("Нет исправления")
            return 0
        }

        switch decision {
        case .switchLayout(let replacement, _):
            output(
                "Автопереключение: \(withoutTail(replacement.expectedText))"
                    + " → \(withoutTail(replacement.insertText))"
            )
        case .text(let correction, let kind, _):
            let name: String
            switch kind {
            case .yo:
                name = "Ёфикация"
            case .typo:
                name = "Опечатка"
            case .layoutSwitch:
                name = "Раскладка"
            }
            output(
                "\(name): \(withoutTail(correction.expectedText))"
                    + " → \(withoutTail(correction.insertText))"
            )
        }
        return 0
    }

    private static func strokeForCharacter(
        _ character: Character,
        in layout: KeyboardLayout
    ) -> KeyStroke? {
        if let stroke = layout.stroke(for: character) {
            return stroke
        }
        // Обратный индекс раскладки ограничен уровнями без Option, а типографские
        // кавычки в русской раскладке есть только на уровне Option.
        let text = String(character)
        for level in ModifierLevel.allCases {
            for code in 0...50 {
                let stroke = KeyStroke(
                    keyCode: KeyCode(rawValue: UInt16(code)),
                    level: level
                )
                if layout.text(for: stroke) == text {
                    return stroke
                }
            }
        }
        return nil
    }

    private static func withoutTail(_ text: String) -> String {
        if text.hasSuffix(" ") {
            return String(text.dropLast())
        }
        return text
    }

    // MARK: - restore-capslock

    private static func restoreCapsLock() -> Int32 {
        let instanceLock = SingleInstanceLock()
        guard instanceLock.acquire() else {
            error("Raskladka запущена — выйдите из неё через меню, она сама вернёт Caps Lock")
            return 1
        }
        defer { instanceLock.release() }

        let remapper = HidutilCapsLockRemapper()
        let statusBefore = remapper.status()

        guard remapper.uninstall() else {
            error("Не удалось снять переназначение Caps Lock: hidutil вернул ошибку, запись могла остаться.")
            return 1
        }

        switch statusBefore {
        case .installedByUs:
            output("Переназначение Caps Lock → F18 снято.")
        case .installedByOther:
            output("Запись Caps Lock → F18 установлена не программой; ничего не изменено.")
        case .notInstalled:
            output("Переназначение Caps Lock не установлено; ничего не изменено.")
        case .conflict(let existingDst):
            output("Caps Lock переназначен другой программой (\(hex(existingDst))); ничего не изменено.")
        case .unknown:
            output("Состояние Caps Lock неизвестно; файл владения удалён, если был.")
        }
        return 0
    }

    // MARK: - Вывод

    private static func printHelp(to handle: FileHandle) {
        var lines = [
            "Использование: raskladka <команда> [аргументы]",
            "",
            "Команды:",
            "  convert [--from ID --to ID] [текст]  Перевести текст между раскладками",
            "  layouts                              Показать включённые раскладки и пару",
            "  doctor                               Показать разрешения и состояние",
            "  probe keys [секунды]                 Посчитать, сколько нажатий совпало с раскладкой (без самих клавиш)",
            "  probe context [задержка]             Показать активную программу и то, что отдаёт AX",
        ]
#if RASKLADKA_DEVTOOLS
        lines.append(contentsOf: [
            "  probe events [секунды]               Пассивно показать нажатия и расхождения с раскладкой",
            "  probe type <текст> [задержка]        Напечатать текст через события клавиатуры",
            "  probe copy [задержка]                Проверить Cmd+C и вернуть буфер обмена",
        ])
#endif
        lines.append(contentsOf: [
            "  spell <слово> [--lang ru|en]         Проверить слово и показать варианты",
            "  yo <слово>                           Восстановить «ё» по словарю",
            "  auto [<слово>] [--layout ru|en] [--only yo|typo|switch] [--unverified]",
            "                                       Проверить автоисправление без клавиатуры",
            "                                       слово из аргумента остаётся в истории оболочки; для своего текста подавайте его через стандартный ввод",
            "  restore-capslock                     Снять переназначение Caps Lock",
            "  help, --help                         Показать эту справку",
        ])
        let text = lines.joined(separator: "\n")
        writeSafe(Data((text + "\n").utf8), to: handle)
    }

    private static func output(_ text: String) {
        writeSafe(Data((text + "\n").utf8), to: .standardOutput)
    }

    static func error(_ text: String) {
        writeSafe(Data((text + "\n").utf8), to: .standardError)
    }

    /// Закрытый канал (например, вывод в `head`) не должен ронять программу.
    static func writeSafe(_ data: Data, to handle: FileHandle) {
        try? handle.write(contentsOf: data)
    }

    static func usageError(_ text: String) -> Int32 {
        error(text)
        printHelp(to: .standardError)
        return 2
    }

    private static func readStandardInput() -> String {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        var text = String(decoding: data, as: UTF8.self)
        if text.hasSuffix("\n") {
            text.removeLast()
        }
        if text.hasSuffix("\r") {
            text.removeLast()
        }
        return text
    }

    private static func readFirstLineStandardInput() -> String {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        let text = String(decoding: data, as: UTF8.self)
        if let newline = text.firstIndex(where: \.isNewline) {
            return String(text[..<newline])
        }
        return text
    }

    // MARK: - Подписи

    private static func scriptName(_ script: Script) -> String {
        switch script {
        case .latin:
            return "латиница"
        case .cyrillic:
            return "кириллица"
        case .other:
            return "прочая"
        }
    }

    private static func loginItemDescription(_ status: LoginItemStatus) -> String {
        switch status {
        case .enabled:
            return "включён"
        case .disabled:
            return "выключен"
        case .requiresApproval:
            return "ждёт подтверждения в настройках системы"
        case .unavailable:
            return "недоступен"
        }
    }

    private static func capsLockDescription(_ status: CapsLockStatus) -> String {
        switch status {
        case .notInstalled:
            return "не установлено"
        case .installedByUs:
            return "установлено программой"
        case .installedByOther:
            return "установлено другой программой"
        case .conflict(let existingDst):
            return "конфликт: Caps Lock → \(hex(existingDst))"
        case .unknown:
            return "неизвестно"
        }
    }

    private static func ownershipStateDescription(_ state: RemapOwnershipState) -> String {
        switch state {
        case .absent:
            return "нет"
        case .installing:
            return "installing"
        case .installed:
            return "installed"
        }
    }

    private static func fileStatusName(_ status: FileStatus) -> String {
        switch status {
        case .missing:
            return "файла нет"
        case .ok:
            return "в порядке"
        case .corrupted:
            return "испорчен"
        }
    }

    private static func issueName(_ issue: SettingsIssue) -> String {
        switch issue {
        case .invalidHotkey:
            return "недопустимая клавиша исправления"
        case .capsLockNeedsF18:
            return "Caps Lock переназначается только при F18"
        case .directTypingLimitClamped:
            return "предел прямой печати прижат к диапазону"
        case .invalidManualPair:
            return "неверная ручная пара раскладок"
        }
    }

    static func yesNo(_ value: Bool) -> String {
        value ? "да" : "нет"
    }

    private static func hex(_ value: UInt64) -> String {
        String(format: "0x%08llX", value)
    }

    private static func entryCount(_ layout: KeyboardLayout) -> Int {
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
}

