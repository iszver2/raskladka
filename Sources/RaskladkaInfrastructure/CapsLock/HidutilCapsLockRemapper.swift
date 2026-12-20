import Foundation
import RaskladkaApplication

/// Переназначение Caps Lock → F18 через `/usr/bin/hidutil`.
/// Владельцем записи считается файл владения: он пишется до установки
/// с этапом `installing` и подтверждается после, поэтому падение между
/// шагами не превращает нашу запись в чужую.
/// `@unchecked Sendable`: поля неизменяемы, вызовы идут из последовательной очереди перевода.
public final class HidutilCapsLockRemapper: CapsLockControlling, @unchecked Sendable {
    private let ownershipFile: RemapOwnershipFile
    private let hidutil: HidutilRunning

    /// Каталог файла владения передаётся явно — в тестах это временный каталог.
    public init(
        ownershipDirectory: URL? = nil,
        hidutil: HidutilRunning = ProcessHidutilRunner()
    ) {
        let directory = ownershipDirectory ?? RaskladkaPaths.applicationSupport()
        self.ownershipFile = RemapOwnershipFile(
            url: directory.appendingPathComponent("capslock-remap.json")
        )
        self.hidutil = hidutil
    }

    public func status() -> CapsLockStatus {
        guard let current = currentMappings() else {
            return .unknown
        }

        if let caps = current.first(where: { $0.src == UserKeyMapping.capsLock }) {
            if caps.dst == UserKeyMapping.f18 {
                // Файл владения только читаем: диагностика не должна менять
                // состояние и мешать работающей установке.
                return ownershipFile.state() == .absent
                    ? .installedByOther
                    : .installedByUs
            }
            return .conflict(existingDst: caps.dst)
        }
        return .notInstalled
    }

    public func install() -> CapsLockStatus {
        guard let reading = currentReading() else {
            return .unknown
        }
        let current = reading.entries
        let ownership = ownershipFile.state()
        // Испорченный или чужой файл — как отсутствующий: убираем его здесь,
        // а не в диагностическом `status()`.
        if ownershipFile.exists && ownership == .absent {
            ownershipFile.remove()
        }

        switch UserKeyMapping.decideInstall(current: current, ownership: ownership) {
        case .conflict(let existingDst):
            return .conflict(existingDst: existingDst)

        case .useExisting:
            if ownership == .absent {
                return .installedByOther
            }
            guard reading.capsLockRemapPartial else {
                return .installedByUs
            }
            _ = hidutil.set(UserKeyMapping.setArgument(for: reading.entries))
            guard let after = currentReading() else {
                return .unknown
            }
            guard after.entries.contains(where: {
                $0.src == UserKeyMapping.capsLock && $0.dst == UserKeyMapping.f18
            }) else {
                ownershipFile.remove()
                return .notInstalled
            }
            try? ownershipFile.save(makeOwnership(phase: .installed))
            return .installedByUs

        case .install(let newList):
            do {
                try ownershipFile.save(makeOwnership(phase: .installing))
            } catch {
                return .unknown
            }

            _ = hidutil.set(UserKeyMapping.setArgument(for: newList))

            guard let after = currentMappings() else {
                // Проверить не удалось: оставляем этап `installing`,
                // следующий `install()` восстановит владение.
                return .unknown
            }
            guard after.contains(where: {
                $0.src == UserKeyMapping.capsLock && $0.dst == UserKeyMapping.f18
            }) else {
                ownershipFile.remove()
                return .notInstalled
            }

            try? ownershipFile.save(makeOwnership(phase: .installed))
            return .installedByUs
        }
    }

    public func uninstall() -> Bool {
        let ownership = ownershipFile.state()
        guard ownership != .absent else {
            // Файла нет, он испорчен или в нём чужая запись: снимать нечего,
            // но устаревший файл убираем.
            if ownershipFile.exists {
                ownershipFile.remove()
            }
            return true
        }
        guard let current = currentMappings() else {
            return false
        }

        guard let remaining = UserKeyMapping.decideUninstall(
            current: current,
            ownership: ownership
        ) else {
            ownershipFile.remove()
            return true
        }

        let argument = UserKeyMapping.setArgument(for: remaining)
        guard hidutil.set(argument) else {
            return false
        }
        guard let after = currentMappings() else {
            return false
        }
        guard !after.contains(where: {
            $0.src == UserKeyMapping.capsLock && $0.dst == UserKeyMapping.f18
        }) else {
            return false
        }

        ownershipFile.remove()
        return true
    }

    /// Этап файла владения для команды `doctor`.
    public func ownershipState() -> RemapOwnershipState {
        ownershipFile.state()
    }

    /// Текущее чтение с учётом служб HID; `nil` — `hidutil` не ответил или ответ не разобран.
    public func currentReading() -> KeyMappingReading? {
        guard let output = hidutil.get() else {
            return nil
        }
        return UserKeyMapping.read(hidutilOutput: output)
    }

    /// Текущий список записей системы; `nil` — `hidutil` не ответил или ответ не разобран.
    public func currentMappings() -> [KeyMappingEntry]? {
        currentReading()?.entries
    }

    private func makeOwnership(phase: RemapPhase) -> RemapOwnership {
        RemapOwnership(
            installedAt: Date(),
            pid: ProcessInfo.processInfo.processIdentifier,
            entry: KeyMappingEntry(src: UserKeyMapping.capsLock, dst: UserKeyMapping.f18),
            phase: phase
        )
    }
}
