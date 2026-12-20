import Foundation
import RaskladkaDomain

/// Проверка настроек: возвращает исправленные значения и список замечаний (FR-1.1, FR-4.8, FR-5.3).
public struct SettingsValidator {
    public init() {}

    public func validate(_ settings: Settings) -> (settings: Settings, issues: [SettingsIssue]) {
        var fixed = settings
        var issues: [SettingsIssue] = []

        if !fixed.hotkey.isValid {
            fixed.hotkey = .f18
            issues.append(.invalidHotkey)
        }
        if fixed.captureCapsLock && fixed.hotkey != .f18 {
            fixed.captureCapsLock = false
            issues.append(.capsLockNeedsF18)
        }

        let limit = fixed.directTypingLimit
        let clamped = min(max(limit, 0), 300)
        if clamped != limit {
            fixed.directTypingLimit = clamped
            issues.append(.directTypingLimitClamped)
        }

        if let pair = fixed.manualPair, pair.count != 2 || pair[0] == pair[1] {
            fixed.manualPair = nil
            issues.append(.invalidManualPair)
        }

        return (fixed, issues)
    }
}
