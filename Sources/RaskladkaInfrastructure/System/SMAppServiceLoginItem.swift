import Foundation
import RaskladkaApplication
import ServiceManagement

/// Автозапуск через `SMAppService` (FR-7.6).
public struct SMAppServiceLoginItem: LoginItemControlling {
    public init() {}

    public static func map(_ status: SMAppService.Status) -> LoginItemStatus {
        switch status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered:
            return .disabled
        case .notFound:
            return .disabled
        @unknown default:
            return .unavailable
        }
    }

    public func status() -> LoginItemStatus {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            return .unavailable
        }
        return Self.map(SMAppService.mainApp.status)
    }

    public func setEnabled(_ enabled: Bool) -> LoginItemStatus {
        let current = status()
        if enabled {
            if current == .enabled {
                return current
            }
            do {
                try SMAppService.mainApp.register()
            } catch {
                // Ошибка не пробрасывается: фактическое состояние вернёт status().
            }
        } else {
            if current == .disabled {
                return current
            }
            do {
                try SMAppService.mainApp.unregister()
            } catch {
                // Ошибка не пробрасывается: фактическое состояние вернёт status().
            }
        }
        return status()
    }
}
