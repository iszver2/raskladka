import AppKit
import Foundation
import RaskladkaApplication
import RaskladkaDomain
import SwiftUI

/// Имя `Settings` занято SwiftUI (сцена), поэтому в этом файле — своё краткое имя.
typealias AppSettings = RaskladkaApplication.Settings

/// Окно настроек FR-7.3 (SwiftUI в `NSHostingController`).
@MainActor
final class SettingsWindowController {
    private let model: SettingsModel
    private var window: NSWindow?

    init(
        loginItem: LoginItemControlling,
        onSave: @escaping (AppSettings) -> Void,
        onOpenJournal: @escaping () -> Void
    ) {
        self.model = SettingsModel(
            loginItem: loginItem,
            onSave: onSave,
            onOpenJournal: onOpenJournal
        )
    }

    func show(settings: AppSettings, issues: [SettingsIssue]) {
        model.load(settings: settings, issues: issues)

        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(model: model))
            let window = NSWindow(contentViewController: hosting)
            window.title = "Raskladka — настройки"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 580, height: 640))
            window.contentMinSize = NSSize(width: 560, height: 420)
            window.center()
            self.window = window
        }

        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func updateIssues(_ issues: [SettingsIssue]) {
        model.setIssues(issues)
    }
}

// MARK: - Модель окна

@MainActor
final class SettingsModel: ObservableObject {
    @Published var hotkeyOption: HotkeyOption
    @Published var customHotkeyText: String?
    @Published var switchLayoutAfterConversion: Bool
    @Published var verifyBeforeReplace: Bool
    @Published var keepSelection: Bool
    @Published var soundsEnabled: Bool
    @Published var allowUnverifiedSelection: Bool
    @Published var nothingChoice: NothingChoice
    @Published var autoYo: Bool
    @Published var autoFixTypos: Bool
    @Published var autoSwitchLayout: Bool
    @Published var autoAllowUnverified: Bool
    @Published var autoDisabledText: String
    @Published var excludedText: String
    @Published var selectionDisabledText: String
    @Published var launchAtLogin: Bool
    @Published private(set) var loginItemNote: String?
    @Published private(set) var loginItemUnavailable: Bool
    @Published private(set) var issuesText: String?

    private var base: AppSettings
    private let loginItem: LoginItemControlling
    private let onSave: (AppSettings) -> Void
    private let onOpenJournal: () -> Void

    init(
        loginItem: LoginItemControlling,
        onSave: @escaping (AppSettings) -> Void,
        onOpenJournal: @escaping () -> Void
    ) {
        let defaults = AppSettings()
        self.loginItem = loginItem
        self.onSave = onSave
        self.onOpenJournal = onOpenJournal
        self.base = defaults
        self.hotkeyOption = .capsLock
        self.customHotkeyText = nil
        self.switchLayoutAfterConversion = defaults.switchLayoutAfterConversion
        self.verifyBeforeReplace = defaults.verifyBeforeReplace
        self.keepSelection = defaults.keepSelection
        self.soundsEnabled = defaults.soundsEnabled
        self.allowUnverifiedSelection = defaults.allowUnverifiedSelection
        self.nothingChoice = NothingChoice(defaults.whenNothingToConvert)
        self.autoYo = defaults.autoYo
        self.autoFixTypos = defaults.autoFixTypos
        self.autoSwitchLayout = defaults.autoSwitchLayout
        self.autoAllowUnverified = defaults.autoAllowUnverified
        self.autoDisabledText = defaults.autoDisabledBundleIDs.joined(separator: "\n")
        self.excludedText = defaults.excludedBundleIDs.joined(separator: "\n")
        self.selectionDisabledText = defaults.selectionDisabledBundleIDs.joined(separator: "\n")
        self.launchAtLogin = false
        self.loginItemNote = nil
        self.loginItemUnavailable = false
        self.issuesText = nil
    }

    func load(settings: AppSettings, issues: [SettingsIssue]) {
        base = settings
        switchLayoutAfterConversion = settings.switchLayoutAfterConversion
        verifyBeforeReplace = settings.verifyBeforeReplace
        keepSelection = settings.keepSelection
        soundsEnabled = settings.soundsEnabled
        allowUnverifiedSelection = settings.allowUnverifiedSelection
        nothingChoice = NothingChoice(settings.whenNothingToConvert)
        autoYo = settings.autoYo
        autoFixTypos = settings.autoFixTypos
        autoSwitchLayout = settings.autoSwitchLayout
        autoAllowUnverified = settings.autoAllowUnverified
        autoDisabledText = settings.autoDisabledBundleIDs.joined(separator: "\n")
        excludedText = settings.excludedBundleIDs.joined(separator: "\n")
        selectionDisabledText = settings.selectionDisabledBundleIDs.joined(separator: "\n")

        let loginStatus = loginItem.status()
        loginItemUnavailable = loginStatus == .unavailable
        launchAtLogin = loginStatus == .enabled || loginStatus == .requiresApproval
        loginItemNote = loginStatus == .unavailable
            ? LoginItemDecision.note(requested: false, result: .unavailable)
            : nil

        let noModifiers = !settings.hotkey.command
            && !settings.hotkey.control
            && !settings.hotkey.option
            && !settings.hotkey.shift

        if noModifiers, let option = HotkeyOption(settings.hotkey.keyCode) {
            hotkeyOption = option == .f18 && settings.captureCapsLock ? .capsLock : option
            customHotkeyText = nil
        } else {
            hotkeyOption = .f18
            customHotkeyText = Self.describe(settings.hotkey)
        }

        setIssues(issues)
    }

    func setIssues(_ issues: [SettingsIssue]) {
        if issues.isEmpty {
            issuesText = nil
        } else {
            let names = issues.map(Self.issueText).joined(separator: "; ")
            issuesText = "Замечания: \(names)"
        }
    }

    func save() {
        let requested = launchAtLogin
        let current = loginItem.status()
        var result = current
        if LoginItemDecision.needsChange(requested: requested, current: current) {
            result = loginItem.setEnabled(requested)
        }
        launchAtLogin = result == .enabled || result == .requiresApproval
        loginItemUnavailable = result == .unavailable
        loginItemNote = LoginItemDecision.note(requested: requested, result: result)
        onSave(makeSettings())
    }

    func openJournal() {
        onOpenJournal()
    }

    private func makeSettings() -> AppSettings {
        var settings = base
        settings.switchLayoutAfterConversion = switchLayoutAfterConversion
        settings.verifyBeforeReplace = verifyBeforeReplace
        settings.keepSelection = keepSelection
        settings.soundsEnabled = soundsEnabled
        settings.allowUnverifiedSelection = allowUnverifiedSelection
        settings.whenNothingToConvert = nothingChoice.action

        if customHotkeyText == nil {
            switch hotkeyOption {
            case .capsLock:
                settings.hotkey = Hotkey.f18
                settings.captureCapsLock = true
            case .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20:
                settings.hotkey = Hotkey(keyCode: hotkeyOption.keyCode)
                settings.captureCapsLock = false
            }
        }

        settings.autoYo = autoYo
        settings.autoFixTypos = autoFixTypos
        settings.autoSwitchLayout = autoSwitchLayout
        settings.autoAllowUnverified = autoAllowUnverified
        settings.autoDisabledBundleIDs = Self.parseList(autoDisabledText)
        settings.excludedBundleIDs = Self.parseList(excludedText)
        settings.selectionDisabledBundleIDs = Self.parseList(selectionDisabledText)
        return settings
    }

    private static func parseList(_ text: String) -> [String] {
        var result: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = String(line).trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty, !result.contains(trimmed) {
                result.append(trimmed)
            }
        }
        return result
    }

    private static func describe(_ hotkey: Hotkey) -> String {
        var modifiers = ""
        if hotkey.control { modifiers += "⌃" }
        if hotkey.option { modifiers += "⌥" }
        if hotkey.shift { modifiers += "⇧" }
        if hotkey.command { modifiers += "⌘" }
        return modifiers + keyName(hotkey.keyCode)
    }

    private static func keyName(_ keyCode: KeyCode) -> String {
        if let option = HotkeyOption(keyCode) {
            return option.title
        }
        return "клавиша \(keyCode.rawValue)"
    }

    private static func issueText(_ issue: SettingsIssue) -> String {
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
}

// MARK: - Варианты выбора

enum HotkeyOption: String, CaseIterable, Identifiable {
    case capsLock
    case f13, f14, f15, f16, f17, f18, f19, f20

    var id: String { rawValue }

    var title: String {
        switch self {
        case .capsLock:
            return "Caps Lock"
        case .f13:
            return "F13"
        case .f14:
            return "F14"
        case .f15:
            return "F15"
        case .f16:
            return "F16"
        case .f17:
            return "F17"
        case .f18:
            return "F18"
        case .f19:
            return "F19"
        case .f20:
            return "F20"
        }
    }

    var keyCode: KeyCode {
        switch self {
        case .capsLock:
            return .f18
        case .f13:
            return .f13
        case .f14:
            return .f14
        case .f15:
            return .f15
        case .f16:
            return .f16
        case .f17:
            return .f17
        case .f18:
            return .f18
        case .f19:
            return .f19
        case .f20:
            return .f20
        }
    }

    init?(_ keyCode: KeyCode) {
        switch keyCode {
        case .f13:
            self = .f13
        case .f14:
            self = .f14
        case .f15:
            self = .f15
        case .f16:
            self = .f16
        case .f17:
            self = .f17
        case .f18:
            self = .f18
        case .f19:
            self = .f19
        case .f20:
            self = .f20
        default:
            return nil
        }
    }
}

enum NothingChoice: String, CaseIterable, Identifiable {
    case doNothing
    case switchLayout

    var id: String { rawValue }

    var title: String {
        switch self {
        case .doNothing:
            return "Ничего"
        case .switchLayout:
            return "Переключить раскладку"
        }
    }

    init(_ action: NothingAction) {
        switch action {
        case .doNothing:
            self = .doNothing
        case .switchLayout:
            self = .switchLayout
        }
    }

    var action: NothingAction {
        switch self {
        case .doNothing:
            return .doNothing
        case .switchLayout:
            return .switchLayout
        }
    }
}

// MARK: - Вид

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    hotkeySection
                    Divider()
                    behaviourSection
                    Divider()
                    autoSection
                    Divider()
                    listsSection
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            saveSection
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        .frame(minWidth: 560, minHeight: 420)
    }

    private var hotkeySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let custom = model.customHotkeyText {
                HStack {
                    Text("Клавиша исправления")
                    Spacer()
                    Text(custom)
                        .foregroundStyle(.secondary)
                }
                Text("Сочетание задано в файле настроек. Изменить его здесь нельзя.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Picker("Клавиша исправления", selection: $model.hotkeyOption) {
                    ForEach(HotkeyOption.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                if model.hotkeyOption == .capsLock {
                    Text("Caps Lock будет переназначен на F18 на время работы.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var behaviourSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Запускать при входе в систему", isOn: $model.launchAtLogin)
                .toggleStyle(.checkbox)
                .disabled(model.loginItemUnavailable)
            if let note = model.loginItemNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Toggle("Переключать раскладку после перевода", isOn: $model.switchLayoutAfterConversion)
                .toggleStyle(.checkbox)
            Toggle("Сверять текст перед заменой", isOn: $model.verifyBeforeReplace)
                .toggleStyle(.checkbox)
            Toggle("Оставлять текст выделенным", isOn: $model.keepSelection)
                .toggleStyle(.checkbox)
            Toggle("Звуки: перевёл, вернул обратно, не получилось, нечего переводить", isOn: $model.soundsEnabled)
                .toggleStyle(.checkbox)
            Toggle(
                "Переводить выделение там, где нельзя проверить, что поле редактируемое (через Cmd+C)",
                isOn: $model.allowUnverifiedSelection
            )
            .toggleStyle(.checkbox)
            Text(
                "Выключено: выделение переводится только в полях, которые программа опознала "
                    + "как редактируемые. Включено: работает в большем числе программ, но если "
                    + "выделить текст на веб-странице, напечатанные буквы сработают как горячие "
                    + "клавиши сайта."
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            Picker("Если исправлять нечего", selection: $model.nothingChoice) {
                ForEach(NothingChoice.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
        }
    }

    private var autoSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Автоисправления")
                .font(.headline)
            Text(
                "Программа сама правит слово после пробела. Сразу после исправления "
                    + "Caps Lock возвращает как было, и это слово больше не трогается "
                    + "до перезапуска."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            Toggle("Ёфикация: еще → ещё", isOn: $model.autoYo)
                .toggleStyle(.checkbox)
            Toggle("Опечатки: попросл → попросил (опытная функция)", isOn: $model.autoFixTypos)
                .toggleStyle(.checkbox)
            Toggle("Автопереключение раскладки: ghbdtn → привет", isOn: $model.autoSwitchLayout)
                .toggleStyle(.checkbox)
            Toggle(
                "Исправлять и там, где текст перед курсором нельзя сверить "
                    + "(Chrome, VS Code, Obsidian)",
                isOn: $model.autoAllowUnverified
            )
            .toggleStyle(.checkbox)
            Text(
                "Выключено: исправления работают только в программах, которые дают "
                    + "прочитать текст перед курсором. Включено: в остальных программах "
                    + "слово стирается по памяти о нажатиях — если программа сама изменила "
                    + "текст после пробела, сотрётся лишнее."
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            Text("Не исправлять автоматически в программах")
                .font(.headline)
            TextEditor(text: $model.autoDisabledText)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 80)
                .border(.quaternary)
            Text("По одному идентификатору программы в строке.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var listsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Не работать в программах")
                .font(.headline)
            TextEditor(text: $model.excludedText)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 80)
                .border(.quaternary)

            Text("Не переводить выделение в программах")
                .font(.headline)
            TextEditor(text: $model.selectionDisabledText)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 80)
                .border(.quaternary)

            Text("По одному идентификатору программы в строке.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var saveSection: some View {
        HStack(spacing: 12) {
            Button("Журнал…") {
                model.openJournal()
            }
            if let issues = model.issuesText {
                Text(issues)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }
            Spacer()
            Button("Сохранить") {
                model.save()
            }
            .keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: .infinity)
    }
}
