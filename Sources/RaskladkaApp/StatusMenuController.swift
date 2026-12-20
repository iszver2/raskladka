import AppKit
import Foundation
import RaskladkaApplication
import RaskladkaDomain

/// Строка меню (FR-7.1). Только показывает снимок службы и передаёт действия
/// пользователя обратно в приложение.
@MainActor
final class StatusMenuController {
    struct Actions {
        let togglePause: () -> Void
        let retry: () -> Void
        let openAccessibilitySettings: () -> Void
        let openSettings: () -> Void
        let openJournal: () -> Void
        let revealSettingsFile: () -> Void
        let reloadSettings: () -> Void
        let quit: () -> Void
    }

    private let statusItem: NSStatusItem
    private let actions: Actions
    /// Номер последнего показанного снимка: уведомления могут прийти не по порядку.
    private var lastShownRevision: UInt64 = 0

    init(actions: Actions) {
        self.actions = actions
        self.statusItem = NSStatusBar.system.statusItem(
            withLength: NSStatusItem.variableLength
        )
        self.statusItem.button?.title = "Рс ⚠︎"
        let menu = NSMenu()
        menu.autoenablesItems = false
        self.statusItem.menu = menu
    }

    func update(_ snapshot: ServiceSnapshot) {
        // Более старый снимок не должен перекрыть уже показанный.
        guard snapshot.revision >= lastShownRevision else { return }
        lastShownRevision = snapshot.revision
        statusItem.button?.title = title(for: snapshot.state)

        let menu = NSMenu()
        menu.autoenablesItems = false

        menu.addItem(disabled(stateText(snapshot.state)))

        switch snapshot.capsLock {
        case .conflict:
            menu.addItem(disabled(
                "Caps Lock уже переназначен другой программой — выберите другую клавишу"
            ))
        default:
            break
        }

        if snapshot.capsLockRemoveFailed {
            menu.addItem(disabled("Не удалось вернуть Caps Lock — выполните restore-capslock"))
        }

        if !snapshot.settingsIssues.isEmpty {
            let names = snapshot.settingsIssues.map(Self.issueText).joined(separator: "; ")
            menu.addItem(disabled("В настройках исправлены ошибки: \(names)"))
        }

        if let pair = snapshot.pair {
            menu.addItem(disabled("\(pair.first.name) ⇄ \(pair.second.name)"))
        } else {
            menu.addItem(disabled("Пара раскладок не составлена"))
        }

        menu.addItem(.separator())

        let pauseTitle = snapshot.state == .paused ? "Возобновить" : "Приостановить"
        menu.addItem(actionItem(pauseTitle, action: actions.togglePause))

        if snapshot.state == .waitingForPermission {
            menu.addItem(actionItem(
                "Открыть настройки доступа…",
                action: actions.openAccessibilitySettings
            ))
        }

        if snapshot.state == .degraded {
            menu.addItem(actionItem("Попробовать снова", action: actions.retry))
        }

        menu.addItem(actionItem("Настройки…", action: actions.openSettings))
        menu.addItem(actionItem("Журнал…", action: actions.openJournal))
        menu.addItem(actionItem("Открыть файл настроек", action: actions.revealSettingsFile))
        menu.addItem(actionItem("Перечитать настройки", action: actions.reloadSettings))

        menu.addItem(.separator())
        menu.addItem(actionItem("Выход", action: actions.quit))

        statusItem.menu = menu
    }

    // MARK: - Подписи

    private func title(for state: ServiceState) -> String {
        switch state {
        case .running:
            return "Рс"
        case .paused:
            return "Рс ⏸"
        case .waitingForPermission, .noLayoutPair, .degraded:
            return "Рс ⚠︎"
        }
    }

    private func stateText(_ state: ServiceState) -> String {
        switch state {
        case .running:
            return "Работает"
        case .waitingForPermission:
            return "Нет разрешения „Универсальный доступ“"
        case .noLayoutPair:
            return "Нет пары раскладок"
        case .paused:
            return "Приостановлено"
        case .degraded:
            return "Сбой перехвата клавиш"
        }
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

    // MARK: - Пункты меню

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func actionItem(_ title: String, action: @escaping () -> Void) -> NSMenuItem {
        ActionMenuItem(title: title, handler: action)
    }
}

/// Пункт меню с замыканием вместо селектора.
@MainActor
private final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: nil, keyEquivalent: "")
        target = self
        action = #selector(performAction)
        isEnabled = true
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("ActionMenuItem создаётся только из кода")
    }

    @objc private func performAction() {
        handler()
    }
}
