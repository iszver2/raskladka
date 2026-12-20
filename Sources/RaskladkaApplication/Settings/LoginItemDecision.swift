import Foundation

/// Решение окна настроек по галочке автозапуска (FR-7.6).
public enum LoginItemDecision {
    /// Нужно ли менять состояние в системе при сохранении.
    public static func needsChange(requested: Bool, current: LoginItemStatus) -> Bool {
        switch current {
        case .enabled, .requiresApproval:
            return !requested
        case .disabled:
            return requested
        case .unavailable:
            return false
        }
    }

    /// Подпись под галочкой по итогу попытки.
    public static func note(requested: Bool, result: LoginItemStatus) -> String? {
        switch result {
        case .requiresApproval:
            return "Разрешите запуск: Системные настройки → Основные → Объекты входа."
        case .unavailable:
            return "Автозапуск недоступен: программа запущена не из Raskladka.app."
        case .disabled:
            return requested ? "Система не приняла автозапуск." : nil
        case .enabled:
            return nil
        }
    }
}
