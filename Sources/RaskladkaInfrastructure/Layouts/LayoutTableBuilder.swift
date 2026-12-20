import Carbon
import Foundation
import RaskladkaDomain

/// Строит таблицу раскладки из данных `'uchr'` источника ввода.
public enum LayoutTableBuilder {
    private static let keyCodes = 0...50
    private static let skippedKeyCodes: Set<UInt16> = [36, 48, 49, 51]

    private static let levels: [(level: ModifierLevel, carbonMask: UInt32)] = [
        (.plain, 0),
        (.shift, UInt32(shiftKey)),
        (.caps, UInt32(alphaLock)),
        (.shiftCaps, UInt32(shiftKey | alphaLock)),
        (.option, UInt32(optionKey)),
        (.optionShift, UInt32(optionKey | shiftKey)),
    ]

    /// `nil` — у источника нет данных раскладки.
    public static func build(
        from source: TISInputSource
    ) -> (layout: KeyboardLayout, deadKeys: Int, errors: Int)? {
        guard let id = property(source, kTISPropertyInputSourceID, as: String.self),
              let data = property(source, kTISPropertyUnicodeKeyLayoutData, as: NSData.self)
        else {
            return nil
        }

        let name = property(source, kTISPropertyLocalizedName, as: String.self) ?? ""
        let languages = property(source, kTISPropertyInputSourceLanguages, as: [String].self) ?? []
        let layoutPointer = data.bytes.assumingMemoryBound(to: UCKeyboardLayout.self)
        let keyboardType = UInt32(LMGetKbdType())

        var table: [KeyStroke: String] = [:]
        var deadStrokes: Set<KeyStroke> = []
        var deadKeys = 0
        var errors = 0

        for keyCode in keyCodes {
            let code = UInt16(keyCode)
            guard !skippedKeyCodes.contains(code) else { continue }

            for entry in levels {
                var deadState: UInt32 = 0
                var length = 0
                var characters = [UniChar](repeating: 0, count: 8)
                let status = UCKeyTranslate(
                    layoutPointer,
                    code,
                    UInt16(kUCKeyActionDown),
                    (entry.carbonMask >> 8) & 0xFF,
                    keyboardType,
                    0,
                    &deadState,
                    8,
                    &length,
                    &characters
                )

                guard status == noErr else {
                    errors += 1
                    continue
                }

                let stroke = KeyStroke(keyCode: KeyCode(rawValue: code), level: entry.level)
                if deadState != 0 {
                    deadKeys += 1
                    deadStrokes.insert(stroke)
                } else if length > 0 {
                    table[stroke] = String(utf16CodeUnits: characters, count: length)
                }
            }
        }

        let layout = KeyboardLayout(
            id: LayoutID(rawValue: id),
            name: name,
            languages: languages,
            table: table,
            deadStrokes: deadStrokes
        )
        return (layout, deadKeys, errors)
    }

    static func property<T>(_ source: TISInputSource, _ key: CFString, as type: T.Type) -> T? {
        guard let pointer = TISGetInputSourceProperty(source, key) else {
            return nil
        }
        return Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue() as? T
    }
}
