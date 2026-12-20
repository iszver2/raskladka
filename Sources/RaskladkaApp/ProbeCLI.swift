import Carbon
import CoreFoundation
import CoreGraphics
import Foundation
import RaskladkaApplication
import RaskladkaDomain
import RaskladkaInfrastructure

extension CLI {
    /// Явная диагностика для экспериментов Э-2, Э-3. Работает только с выданным
    /// разрешением «Универсальный доступ». `--out <файл>` пишет вывод в файл:
    /// запуск из Терминала наследует его разрешения, а не разрешения приложения.
    static func probe(_ arguments: [String]) -> Int32 {
        var filtered: [String] = []
        var outputURL: URL?
        var index = 0
        while index < arguments.count {
            if arguments[index] == "--out" {
                guard index + 1 < arguments.count else {
                    return usageError("после --out нужен путь к файлу")
                }
                outputURL = URL(fileURLWithPath: arguments[index + 1])
                index += 2
            } else {
                filtered.append(arguments[index])
                index += 1
            }
        }

        guard let command = filtered.first else {
#if RASKLADKA_DEVTOOLS
            return usageError("нужна подкоманда probe: keys, context, events, type, copy")
#else
            return usageError("нужна подкоманда probe: keys, context")
#endif
        }
        let rest = Array(filtered.dropFirst())

        guard isKnownProbeCommand(command) else {
            return usageError("неизвестная подкоманда probe: \(command)")
        }

        guard AccessibilityPermission.status().axTrusted else {
            error("Нужно разрешение «Универсальный доступ». Выдайте его в настройках системы.")
            return 1
        }

        let output: ProbeOutput
        if let outputURL {
            do {
                try Data().write(to: outputURL)
                output = ProbeOutput(handle: try FileHandle(forWritingTo: outputURL))
            } catch {
                CLI.error("Не удалось открыть файл вывода: \(outputURL.path)")
                return 1
            }
        } else {
            output = ProbeOutput(handle: .standardOutput)
        }
        defer { output.close() }

        switch command {
        case "keys":
            return probeKeys(rest, output: output)
        case "context":
            return probeContext(rest, output: output)
#if RASKLADKA_DEVTOOLS
        case "events":
            return probeEvents(rest, output: output)
        case "type":
            return probeType(rest, output: output)
        case "copy":
            return probeCopy(rest, output: output)
#endif
        default:
            return usageError("неизвестная подкоманда probe: \(command)")
        }
    }

    private static func isKnownProbeCommand(_ command: String) -> Bool {
        switch command {
        case "keys", "context":
            return true
#if RASKLADKA_DEVTOOLS
        case "events", "type", "copy":
            return true
#endif
        default:
            return false
        }
    }

    private static func probeKeys(_ arguments: [String], output: ProbeOutput) -> Int32 {
        let seconds = min(parseSeconds(arguments.first, default: 20), 120)

        output.print(
            "Считаю нажатия \(formatSeconds(seconds)) с."
                + " Сами клавиши и символы не выводятся и не сохраняются."
        )

        let state = ProbeKeysState(catalog: TISLayoutCatalog(), output: output)
        let mask = CGEventMask(1) << CGEventMask(CGEventType.keyDown.rawValue)
        let pointer = Unmanaged.passUnretained(state).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: probeKeysCallback,
            userInfo: pointer
        ) else {
            error("Не удалось установить пассивный перехват клавиш.")
            return 1
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            error("Не удалось создать источник цикла выполнения для перехвата.")
            return 1
        }

        let runLoop = CFRunLoopGetCurrent()
        CFRunLoopAddSource(runLoop, source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        _ = CFRunLoopRunInMode(.defaultMode, seconds, false)

        CGEvent.tapEnable(tap: tap, enable: false)
        CFRunLoopRemoveSource(runLoop, source, .commonModes)
        CFMachPortInvalidate(tap)

        state.printSummary()
        return 0
    }

    private static func probeContext(_ arguments: [String], output: ProbeOutput) -> Int32 {
        let seconds = parseSeconds(arguments.first, default: 3)
        output.print("Переключитесь в нужную программу: \(formatSeconds(seconds)) с.")
        wait(seconds: seconds)

        let frontmost = WorkspaceFrontmostAppProbe().frontmostBundleID()
        output.print("Активная программа: \(frontmost ?? "неизвестна")")

        switch AXFocusedTextReader().readSelection() {
        case .selected(let text, let editability):
            output.print(
                "Выделение: есть, символов \(text.count), редактируемость: "
                    + editabilityName(editability)
            )
        case .empty:
            output.print("Выделение: пусто")
        case .unsupported:
            output.print("Выделение: AX не поддерживает")
        case .failed:
            output.print("Выделение: ошибка AX")
        }

        switch AXFocusedTextReader().textBeforeCaret(length: 10) {
        case .text(let text):
            output.print("Текст перед курсором: есть, символов \(text.count)")
        case .selectionPresent:
            output.print("Текст перед курсором: есть выделение")
        case .unsupported:
            output.print("Текст перед курсором: AX не поддерживает")
        case .failed:
            output.print("Текст перед курсором: ошибка AX")
        }

        output.print(
            "Защищённый ввод: \(yesNo(CarbonSecureInputProbe().isSecureInputActive()))"
        )
        return 0
    }

#if RASKLADKA_DEVTOOLS
    private static func probeEvents(_ arguments: [String], output: ProbeOutput) -> Int32 {
        let seconds = parseSeconds(arguments.first, default: 30)

        output.print("Не вводите пароли: нажатия выводятся на экран.")
        output.print("Запись перехвата \(formatSeconds(seconds)) с. Остановить раньше — Ctrl+C.")

        let state = ProbeEventsState(catalog: TISLayoutCatalog(), output: output)
        let mask = CGEventMask(1) << CGEventMask(CGEventType.keyDown.rawValue)
        let pointer = Unmanaged.passUnretained(state).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: probeEventsCallback,
            userInfo: pointer
        ) else {
            error("Не удалось установить пассивный перехват клавиш.")
            return 1
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            error("Не удалось создать источник цикла выполнения для перехвата.")
            return 1
        }

        let runLoop = CFRunLoopGetCurrent()
        CFRunLoopAddSource(runLoop, source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        _ = CFRunLoopRunInMode(.defaultMode, seconds, false)

        CGEvent.tapEnable(tap: tap, enable: false)
        CFRunLoopRemoveSource(runLoop, source, .commonModes)
        CFMachPortInvalidate(tap)

        state.printSummary()
        return 0
    }

    private static func probeType(_ arguments: [String], output: ProbeOutput) -> Int32 {
        guard let text = arguments.first else {
            return usageError("нужен текст: raskladka probe type <текст> [задержка]")
        }
        let seconds = parseSeconds(arguments.dropFirst().first, default: 3)
        output.print("Переключитесь в поле ввода: печать через \(formatSeconds(seconds)) с.")
        wait(seconds: seconds)

        let created = CGEventKeySynthesizer().type(text)
        output.print("События печати созданы: \(yesNo(created))")
        return 0
    }

    private static func probeCopy(_ arguments: [String], output: ProbeOutput) -> Int32 {
        let seconds = parseSeconds(arguments.first, default: 3)
        output.print("Переключитесь в нужную программу: Cmd+C через \(formatSeconds(seconds)) с.")
        wait(seconds: seconds)

        let gateway = PasteboardClipboardGateway()
        let before = gateway.changeCount
        let snapshot = gateway.snapshot()

        guard CGEventKeySynthesizer().pressCopy() else {
            error("Не удалось создать события Cmd+C.")
            return 1
        }

        let clock = SystemClock()
        let deadline = clock.nowMs() + 300
        var changed = false
        while clock.nowMs() < deadline {
            if gateway.changeCount != before {
                changed = true
                break
            }
            ThreadSleeper().sleep(milliseconds: 10)
        }

        if !changed {
            output.print("Счётчик буфера обмена не изменился.")
            return 0
        }

        let text = gateway.readString()
        output.print("Счётчик буфера обмена изменился.")
        if let text {
            output.print(
                "Текст в буфере: символов \(text.count), перевод строки: "
                    + yesNo(text.contains(where: { $0.isNewline }))
            )
        } else {
            output.print("Текст в буфере: прочитать не удалось")
        }

        if let snapshot {
            let restored = gateway.restore(
                snapshot,
                ifChangeCountIs: gateway.changeCount
            )
            output.print("Снимок буфера обмена возвращён: \(yesNo(restored))")
        } else {
            output.print("Снимок буфера обмена недоступен, возврат невозможен.")
        }
        return 0
    }
#endif

    private static func parseSeconds(_ value: String?, default defaultValue: Double) -> Double {
        guard let value, let seconds = Double(value) else {
            return defaultValue
        }
        return max(0, seconds)
    }

    private static func formatSeconds(_ seconds: Double) -> String {
        if seconds == seconds.rounded() {
            return String(Int(seconds))
        }
        return String(format: "%.1f", seconds)
    }

    private static func wait(seconds: Double) {
        guard seconds > 0 else { return }
        Thread.sleep(forTimeInterval: seconds)
    }

    private static func editabilityName(_ editability: Editability) -> String {
        switch editability {
        case .editable:
            return "редактируемое"
        case .readOnly:
            return "только чтение"
        case .unknown:
            return "неизвестно"
        }
    }
}

// MARK: - Диагностика probe keys

/// Счётчик нажатий без зависимости от `CGEvent`: только числа по раскладкам.
struct ProbeKeyCounter {
    private struct Counts {
        var matched = 0
        var mismatched = 0
    }

    private var total = 0
    private var matched = 0
    private var mismatched = 0
    private var byLayout: [LayoutID: Counts] = [:]

    mutating func record(layout: LayoutID, matched isMatch: Bool) {
        total += 1
        if isMatch {
            matched += 1
        } else {
            mismatched += 1
        }
        var counts = byLayout[layout] ?? Counts()
        if isMatch {
            counts.matched += 1
        } else {
            counts.mismatched += 1
        }
        byLayout[layout] = counts
    }

    func summaryLines() -> [String] {
        var lines = ["Итого: \(total), совпало: \(matched), не совпало: \(mismatched)"]
        for id in byLayout.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let counts = byLayout[id] else { continue }
            let count = counts.matched + counts.mismatched
            lines.append(
                "\(id.rawValue): \(count), совпало: \(counts.matched),"
                    + " не совпало: \(counts.mismatched)"
            )
        }
        return lines
    }
}

private final class ProbeKeysState {
    private let catalog: TISLayoutCatalog
    private let layouts: [LayoutID: KeyboardLayout]
    private let output: ProbeOutput
    private var counter = ProbeKeyCounter()

    init(catalog: TISLayoutCatalog, output: ProbeOutput) {
        self.catalog = catalog
        self.output = output
        var table: [LayoutID: KeyboardLayout] = [:]
        for detail in catalog.enabledLayoutDetails() {
            table[detail.layout.id] = detail.layout
        }
        self.layouts = table
    }

    func record(_ event: CGEvent) {
        guard let input = CGEventTranslator.translate(
            type: .keyDown,
            event: event,
            currentLayout: catalog.currentLayoutID() ?? LayoutID(rawValue: "")
        ), case .key(let press) = input else {
            return
        }

        let tableText = layouts[press.layout]?.text(for: press.stroke)
        counter.record(layout: press.layout, matched: tableText == press.producedText)
    }

    func printSummary() {
        for line in counter.summaryLines() {
            output.print(line)
        }
    }
}

private func probeKeysCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if type == .keyDown, let userInfo {
        let state = Unmanaged<ProbeKeysState>
            .fromOpaque(userInfo)
            .takeUnretainedValue()
        state.record(event)
    }
    return Unmanaged.passUnretained(event)
}

// MARK: - Вывод probe

/// Вывод `probe`: stdout или файл из `--out`.
private final class ProbeOutput {
    private let handle: FileHandle
    private let ownsHandle: Bool

    init(handle: FileHandle) {
        self.handle = handle
        self.ownsHandle = handle !== FileHandle.standardOutput
    }

    func print(_ text: String) {
        try? handle.write(contentsOf: Data((text + "\n").utf8))
    }

    func close() {
        if ownsHandle {
            try? handle.close()
        }
    }
}

#if RASKLADKA_DEVTOOLS
private func probeEventsCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if type == .keyDown, let userInfo {
        let state = Unmanaged<ProbeEventsState>
            .fromOpaque(userInfo)
            .takeUnretainedValue()
        state.record(event)
    }
    return Unmanaged.passUnretained(event)
}

private final class ProbeEventsState {
    private let catalog: TISLayoutCatalog
    private let layouts: [LayoutID: KeyboardLayout]
    private let output: ProbeOutput
    private var total = 0
    private var matched = 0
    private var mismatched = 0

    init(catalog: TISLayoutCatalog, output: ProbeOutput) {
        self.catalog = catalog
        self.output = output
        var table: [LayoutID: KeyboardLayout] = [:]
        for detail in catalog.enabledLayoutDetails() {
            table[detail.layout.id] = detail.layout
        }
        self.layouts = table
    }

    func record(_ event: CGEvent) {
        guard let input = CGEventTranslator.translate(
            type: .keyDown,
            event: event,
            currentLayout: catalog.currentLayoutID() ?? LayoutID(rawValue: "")
        ), case .key(let press) = input else {
            return
        }

        total += 1
        let tableText = layouts[press.layout]?.text(for: press.stroke)
        let matches = tableText == press.producedText
        if matches {
            matched += 1
        } else {
            mismatched += 1
        }

        let tableDescription = tableText.map(escapedProbeText) ?? "—"
        output.print(
            "\(total). keyCode=\(press.keyCode.rawValue)"
                + " flags=\(String(format: "0x%llX", event.flags.rawValue))"
                + " event=\"\(escapedProbeText(press.producedText))\""
                + " layout=\(press.layout.rawValue)"
                + " table=\"\(tableDescription)\""
                + " \(matches ? "OK" : "MISMATCH")"
        )
    }

    func printSummary() {
        output.print(
            "Итого: \(total), совпало: \(matched), не совпало: \(mismatched)"
        )
    }
}

private func escapedProbeText(_ text: String) -> String {
    if text.isEmpty {
        return "∅"
    }
    var result = ""
    for character in text {
        switch character {
        case "\\":
            result += "\\\\"
        case "\n":
            result += "\\n"
        case "\r":
            result += "\\r"
        case "\t":
            result += "\\t"
        default:
            result.append(character)
        }
    }
    return result
}
#endif
