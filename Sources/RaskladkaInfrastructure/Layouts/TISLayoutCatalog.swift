import Carbon
import Foundation
import RaskladkaApplication
import RaskladkaDomain

/// Раскладки системы через Text Input Sources. Все вызовы TIS — на главном потоке.
/// `@unchecked Sendable`: у класса нет изменяемого состояния, а TIS сериализуется `MainThread`.
public final class TISLayoutCatalog: LayoutCatalog, @unchecked Sendable {
    public init() {}

    public func enabledLayouts() -> [KeyboardLayout] {
        enabledLayoutDetails().map(\.layout)
    }

    /// Включённые раскладки вместе со счётчиками для `layouts` и `doctor`.
    public func enabledLayoutDetails() -> [(layout: KeyboardLayout, deadKeys: Int, errors: Int)] {
        MainThread.run {
            let sources = Self.keyboardLayoutSources(includeAllInstalled: false)
            return sources.compactMap { source -> (layout: KeyboardLayout, deadKeys: Int, errors: Int)? in
                let selectCapable = Self.property(
                    source,
                    kTISPropertyInputSourceIsSelectCapable,
                    as: NSNumber.self
                )?.boolValue ?? false
                guard selectCapable else {
                    return nil
                }
                return LayoutTableBuilder.build(from: source)
            }
        }
    }

    public func currentLayoutID() -> LayoutID? {
        MainThread.run {
            guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
                  let id = Self.property(source, kTISPropertyInputSourceID, as: String.self)
            else {
                return nil
            }
            return LayoutID(rawValue: id)
        }
    }

    /// Источник ввода для переключателя. Ищется среди всех установленных.
    public func inputSource(for id: LayoutID) -> TISInputSource? {
        MainThread.run {
            TISInputSourceBox(source: Self.findSource(id: id, includeAllInstalled: true))
        }.source
    }

    /// Раскладка среди всех установленных, включая выключенные:
    /// нужна команде `convert --from --to` и тестам.
    public static func installedLayout(id: LayoutID) -> KeyboardLayout? {
        MainThread.run {
            guard let source = findSource(id: id, includeAllInstalled: true) else {
                return nil
            }
            return LayoutTableBuilder.build(from: source)?.layout
        }
    }

    private static func findSource(id: LayoutID, includeAllInstalled: Bool) -> TISInputSource? {
        keyboardLayoutSources(includeAllInstalled: includeAllInstalled).first { source in
            guard let rawID = property(source, kTISPropertyInputSourceID, as: String.self) else {
                return false
            }
            return LayoutID(rawValue: rawID) == id
        }
    }

    private static func keyboardLayoutSources(includeAllInstalled: Bool) -> [TISInputSource] {
        let filter = [
            kTISPropertyInputSourceType as String: kTISTypeKeyboardLayout as String,
        ] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, includeAllInstalled)?
            .takeRetainedValue() as? [TISInputSource]
        else {
            return []
        }
        return list
    }

    private static func property<T>(
        _ source: TISInputSource,
        _ key: CFString,
        as type: T.Type
    ) -> T? {
        LayoutTableBuilder.property(source, key, as: type)
    }
}
