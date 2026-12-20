import Foundation
import RaskladkaDomain

/// Настройки программы (FR-7.3, FR-7.4). Файл можно править руками:
/// отсутствующие и неверные поля берутся по умолчанию.
public struct Settings: Equatable, Sendable, Codable {
    public var enabled: Bool = true
    public var hotkey: Hotkey = .f18
    public var captureCapsLock: Bool = true
    public var switchLayoutAfterConversion: Bool = true
    public var verifyBeforeReplace: Bool = true
    /// Переводить выделение там, где программа не может подтвердить редактируемость поля.
    /// Управляет и запасным путём через Cmd+C, и случаем «AX отдал выделение, но поля не знает».
    public var allowUnverifiedSelection: Bool = false
    public var keepSelection: Bool = true
    public var soundsEnabled: Bool = true
    public var whenNothingToConvert: NothingAction = .doNothing
    public var manualPair: [LayoutID]? = nil
    public var excludedBundleIDs: [String] = []
    public var selectionDisabledBundleIDs: [String] = Settings.defaultTerminals
    public var directTypingLimit: Int = 200
    public var autoYo: Bool = false
    public var autoFixTypos: Bool = false
    public var autoSwitchLayout: Bool = false
    public var autoAllowUnverified: Bool = false
    public var autoDisabledBundleIDs: [String] = Settings.defaultAutoDisabled

    /// Терминалы: перевод выделения в них опасен (FR-4.10).
    public static let defaultTerminals: [String] = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "net.kovidgoyal.kitty",
        "com.mitchellh.ghostty",
        "org.alacritty",
        "com.github.wez.wezterm",
        "co.zeit.hyper",
    ]

    /// Терминалы и редакторы кода: автоисправления в них выключены.
    public static let defaultAutoDisabled: [String] = defaultTerminals + [
        "com.microsoft.VSCode",
        "com.apple.dt.Xcode",
        "dev.zed.Zed",
        "com.sublimetext.4",
        "com.todesktop.230313mzl4w4u92",
        "com.jetbrains.intellij",
        "com.jetbrains.pycharm",
        "com.jetbrains.goland",
        "com.jetbrains.WebStorm",
    ]

    public init() {}

    /// Включена хотя бы одна из трёх функций автоисправления.
    public var anyAutoEnabled: Bool {
        autoYo || autoFixTypos || autoSwitchLayout
    }

    private enum CodingKeys: String, CodingKey {
        case enabled
        case hotkey
        case captureCapsLock
        case switchLayoutAfterConversion
        case verifyBeforeReplace
        case allowUnverifiedSelection
        case keepSelection
        case soundsEnabled
        case whenNothingToConvert
        case manualPair
        case excludedBundleIDs
        case selectionDisabledBundleIDs
        case directTypingLimit
        case autoYo
        case autoFixTypos
        case autoSwitchLayout
        case autoAllowUnverified
        case autoDisabledBundleIDs
    }

    /// Каждое поле читается отдельно: отсутствующее или неверного типа — умолчание.
    /// Неизвестные поля игнорируются.
    public init(from decoder: Decoder) throws {
        let defaults = Settings()
        self = defaults

        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
            return
        }
        enabled = (try? container.decode(Bool.self, forKey: .enabled)) ?? defaults.enabled
        hotkey = (try? container.decode(Hotkey.self, forKey: .hotkey)) ?? defaults.hotkey
        captureCapsLock = (try? container.decode(Bool.self, forKey: .captureCapsLock))
            ?? defaults.captureCapsLock
        switchLayoutAfterConversion = (try? container.decode(Bool.self, forKey: .switchLayoutAfterConversion))
            ?? defaults.switchLayoutAfterConversion
        verifyBeforeReplace = (try? container.decode(Bool.self, forKey: .verifyBeforeReplace))
            ?? defaults.verifyBeforeReplace
        allowUnverifiedSelection = (try? container.decode(Bool.self, forKey: .allowUnverifiedSelection))
            ?? defaults.allowUnverifiedSelection
        keepSelection = (try? container.decode(Bool.self, forKey: .keepSelection))
            ?? defaults.keepSelection
        soundsEnabled = (try? container.decode(Bool.self, forKey: .soundsEnabled))
            ?? defaults.soundsEnabled
        whenNothingToConvert = (try? container.decode(NothingAction.self, forKey: .whenNothingToConvert))
            ?? defaults.whenNothingToConvert
        manualPair = try? container.decode([LayoutID].self, forKey: .manualPair)
        excludedBundleIDs = (try? container.decode([String].self, forKey: .excludedBundleIDs))
            ?? defaults.excludedBundleIDs
        selectionDisabledBundleIDs = (try? container.decode([String].self, forKey: .selectionDisabledBundleIDs))
            ?? defaults.selectionDisabledBundleIDs
        directTypingLimit = (try? container.decode(Int.self, forKey: .directTypingLimit))
            ?? defaults.directTypingLimit
        autoYo = (try? container.decode(Bool.self, forKey: .autoYo)) ?? defaults.autoYo
        autoFixTypos = (try? container.decode(Bool.self, forKey: .autoFixTypos)) ?? defaults.autoFixTypos
        autoSwitchLayout = (try? container.decode(Bool.self, forKey: .autoSwitchLayout))
            ?? defaults.autoSwitchLayout
        autoAllowUnverified = (try? container.decode(Bool.self, forKey: .autoAllowUnverified))
            ?? defaults.autoAllowUnverified
        autoDisabledBundleIDs = (try? container.decode([String].self, forKey: .autoDisabledBundleIDs))
            ?? defaults.autoDisabledBundleIDs
    }

    /// `nil` — данные вообще не JSON-объект. Иначе настройки, где плохие поля заменены умолчаниями.
    public static func decode(from data: Data) -> Settings? {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              object is [String: Any]
        else {
            return nil
        }
        return (try? JSONDecoder().decode(Settings.self, from: data)) ?? Settings()
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}
