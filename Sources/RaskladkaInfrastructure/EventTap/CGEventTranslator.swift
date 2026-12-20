import CoreGraphics
import Foundation
import RaskladkaDomain

/// Перевод системного события в то, что понимает домен. Чистая функция:
/// ни одного вызова, кроме чтения полей уже полученного события.
public enum CGEventTranslator {
    /// Строка события больше этого буфера считается неподтверждённой: обрезать
    /// её нельзя. Пустой `producedText` заставит координатор сбросить буфер.
    private static let maximumStringLength = 16

    public static func translate(
        type: CGEventType,
        event: CGEvent,
        currentLayout: LayoutID
    ) -> InputEvent? {
        switch type {
        case .keyDown:
            let flags = event.flags
            // Сначала узнаём фактическую длину: при maxStringLength 0 функция
            // только сообщает число единиц UTF-16, не копируя строку.
            var actualLength = 0
            event.keyboardGetUnicodeString(
                maxStringLength: 0,
                actualStringLength: &actualLength,
                unicodeString: nil
            )
            var characters = [UniChar](
                repeating: 0,
                count: maximumStringLength
            )
            var length = 0
            if actualLength <= characters.count {
                characters.withUnsafeMutableBufferPointer { buffer in
                    event.keyboardGetUnicodeString(
                        maxStringLength: buffer.count,
                        actualStringLength: &length,
                        unicodeString: buffer.baseAddress
                    )
                }
            }
            let text: String
            if actualLength > characters.count {
                text = ""
            } else {
                text = String(
                    utf16CodeUnits: characters,
                    count: min(Int(length), actualLength)
                )
            }
            return .key(
                KeyPress(
                    keyCode: KeyCode(
                        rawValue: UInt16(
                            truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)
                        )
                    ),
                    shift: flags.contains(.maskShift),
                    capsLock: flags.contains(.maskAlphaShift),
                    option: flags.contains(.maskAlternate),
                    command: flags.contains(.maskCommand),
                    control: flags.contains(.maskControl),
                    isAutoRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                    producedText: text,
                    layout: currentLayout
                )
            )

        case .keyUp:
            return .keyUp(
                KeyCode(
                    rawValue: UInt16(
                        truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)
                    )
                )
            )

        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            return .mouseDown

        default:
            return nil
        }
    }
}
