import AppKit
import Darwin
import Foundation
import RaskladkaApplication
import RaskladkaInfrastructure

/// Делегат приложения: захват единственного экземпляра, сборка объектов,
/// подписки на события системы и связь меню с супервизором.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var instanceLock: SingleInstanceLock?
    private var composition: CompositionRoot?
    private var bridge: SystemEventsBridge?
    private var menu: StatusMenuController?
    private var settingsWindow: SettingsWindowController?
    private var journalWindow: JournalWindowController?
    private var currentSettings = Settings()
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        installSignalHandlers()

        let lock = SingleInstanceLock()
        guard lock.acquire() else {
            presentAlreadyRunningAlert()
            NSApp.terminate(nil)
            return
        }
        instanceLock = lock

        // Остаток прошлого аварийного завершения. Без файла владения ничего не делает.
        _ = HidutilCapsLockRemapper().uninstall()

        let menu = StatusMenuController(actions: StatusMenuController.Actions(
            togglePause: { [weak self] in self?.togglePause() },
            retry: { [weak self] in self?.composition?.supervisor.retryAfterDegraded() },
            openAccessibilitySettings: { [weak self] in self?.openAccessibilitySettings() },
            openSettings: { [weak self] in self?.openSettings() },
            openJournal: { [weak self] in self?.openJournal() },
            revealSettingsFile: { [weak self] in self?.revealSettingsFile() },
            reloadSettings: { [weak self] in self?.reloadSettings() },
            quit: { NSApp.terminate(nil) }
        ))
        self.menu = menu

        let composition = CompositionRoot(
            instanceLock: lock,
            onSnapshot: { [weak menu, weak self] snapshot in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        menu?.update(snapshot)
                        self?.settingsWindow?.updateIssues(snapshot.settingsIssues)
                    }
                }
            }
        )
        self.composition = composition

        let settingsWindow = SettingsWindowController(
            loginItem: composition.loginItem,
            onSave: { [weak self] settings in
                self?.saveSettings(settings)
            },
            onOpenJournal: { [weak self] in
                self?.openJournal()
            }
        )
        self.settingsWindow = settingsWindow

        let journalWindow = JournalWindowController(journal: composition.journal)
        self.journalWindow = journalWindow

        let loaded = composition.settingsStore.load()
        currentSettings = loaded.settings
        composition.autoResources.prepare(for: loaded.settings)

        let bridge = SystemEventsBridge(
            supervisor: composition.supervisor,
            catalog: composition.catalog,
            layoutCache: composition.layoutCache,
            frontmostProbe: WorkspaceFrontmostAppProbe(),
            secureInputProbe: composition.secureInputProbe,
            permissionWatcher: composition.permissionWatcher
        )
        self.bridge = bridge
        bridge.start(settings: loaded.settings)

        if !AccessibilityPermission.status().axTrusted {
            AccessibilityPermission.requestPrompt()
        }
        bridge.startPermissionWatcher()

        menu.update(composition.supervisor.snapshot)
    }

    func applicationWillTerminate(_ notification: Notification) {
        bridge?.stop()
        composition?.supervisor.shutdown()
        instanceLock?.release()
        instanceLock = nil
    }

    // MARK: - Действия меню и окна настроек

    private func togglePause() {
        guard let composition else { return }
        var settings = currentSettings
        settings.enabled.toggle()
        try? composition.settingsStore.save(settings)
        currentSettings = settings
        composition.supervisor.settingsChanged(settings)
    }

    private func reloadSettings() {
        guard let composition else { return }
        let loaded = composition.settingsStore.load()
        currentSettings = loaded.settings
        composition.autoResources.prepare(for: loaded.settings)
        composition.supervisor.settingsChanged(loaded.settings)
    }

    private func openSettings() {
        guard let composition else { return }
        settingsWindow?.show(
            settings: currentSettings,
            issues: composition.supervisor.snapshot.settingsIssues
        )
    }

    private func openJournal() {
        journalWindow?.show()
    }

    private func saveSettings(_ settings: Settings) {
        guard let composition else { return }
        // В окне настройки паузы нет: она меняется из меню и должна сохраниться.
        var settings = settings
        settings.enabled = currentSettings.enabled
        do {
            try composition.settingsStore.save(settings)
        } catch {
            presentSaveError()
        }
        currentSettings = settings
        composition.autoResources.prepare(for: settings)
        composition.supervisor.settingsChanged(settings)
    }

    private func openAccessibilitySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func revealSettingsFile() {
        guard let composition else { return }
        let url = composition.settingsStore.url
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        NSWorkspace.shared.selectFile(
            url.path,
            inFileViewerRootedAtPath: url.deletingLastPathComponent().path
        )
    }

    // MARK: - Сигналы

    private func installSignalHandlers() {
        for signalNumber in [SIGTERM, SIGINT] {
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(
                signal: signalNumber,
                queue: .main
            )
            source.setEventHandler {
                MainActor.assumeIsolated {
                    NSApp.terminate(nil)
                }
            }
            source.resume()
            signalSources.append(source)
        }
    }

    // MARK: - Сообщения

    private func presentAlreadyRunningAlert() {
        let alert = NSAlert()
        alert.messageText = "Raskladka уже запущена"
        alert.informativeText = "Одновременно может работать только один экземпляр программы."
        alert.addButton(withTitle: "Закрыть")
        alert.runModal()
    }

    private func presentSaveError() {
        let alert = NSAlert()
        alert.messageText = "Не удалось сохранить настройки"
        alert.informativeText = "Проверьте права на файл настроек."
        alert.addButton(withTitle: "Закрыть")
        alert.runModal()
    }
}
