import ApplicationServices
import Foundation
import RaskladkaApplication

/// Контекст ввода через Accessibility API. Все запросы ограничены тайм-аутом,
/// чтобы занятое чужое приложение не держало очередь перевода.
public struct AXFocusedTextReader: FocusedTextReader {
    private static let messagingTimeout: Float = 0.15
    private static let staticTextRole = "AXStaticText"
    private static let webAreaRole = "AXWebArea"

    public init() {}

    // MARK: - Выделение

    public func readSelection() -> SelectionRead {
        guard let element = focusedElement() else {
            return .unsupported
        }

        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextAttribute as CFString,
            &value
        )
        if error != .success {
            return Self.classify(error) == .unsupported ? .unsupported : .failed
        }
        guard let text = value as? String else {
            return .failed
        }
        if text.isEmpty {
            return .empty
        }
        return .selected(text: text, editability: editability(of: element))
    }

    // MARK: - Текст перед курсором

    public func textBeforeCaret(length: Int) -> CaretRead {
        guard let element = focusedElement() else {
            return .unsupported
        }
        let rangeResult = selectedRange(of: element)
        switch rangeResult {
        case .failure(let failure):
            return failure
        case .success(let range):
            if range.length != 0 {
                return .selectionPresent
            }

            var fetchError: AXError?
            let text = CaretWindow.extract(caret: range.location, length: length) { window in
                let result = string(for: window, in: element)
                if let error = result.error {
                    fetchError = error
                }
                return result.text
            }
            if let text {
                return .text(text)
            }
            if let fetchError, Self.isUnsupportedAttribute(fetchError) {
                return .unsupported
            }
            return .failed
        }
    }

    // MARK: - Роль элемента

    public func focusedRole() -> String? {
        guard let element = focusedElement() else {
            return nil
        }
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(
            element,
            kAXRoleAttribute as CFString,
            &value
        )
        guard error == .success, let role = value as? String else {
            return nil
        }
        guard Self.isValidRole(role) else {
            return nil
        }
        return role
    }

    private static func isValidRole(_ role: String) -> Bool {
        guard !role.isEmpty, role.count <= 40 else {
            return false
        }
        return role.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 65 && scalar.value <= 90)
                || (scalar.value >= 97 && scalar.value <= 122)
        }
    }

    public func selectBeforeCaret(length: Int) -> Bool {
        guard let element = focusedElement() else {
            return false
        }
        guard case .success(let caretRange) = selectedRange(of: element),
              caretRange.length == 0
        else {
            return false
        }

        guard let text = CaretWindow.extract(
            caret: caretRange.location,
            length: length,
            stringForRange: { window in
                string(for: window, in: element).text
            }
        ) else {
            return false
        }

        let units = text.utf16.count
        guard units > 0 else { return false }

        var range = CFRange(
            location: max(0, caretRange.location - units),
            length: units
        )
        guard let value = AXValueCreate(.cfRange, &range) else {
            return false
        }
        return AXUIElementSetAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            value
        ) == .success
    }

    // MARK: - Редактируемость

    /// Невозможность записать `AXValue` сама по себе не означает «не редактируется».
    public static func editability(
        role: String?,
        valueSettable: Bool?,
        selectedTextSettable: Bool?
    ) -> Editability {
        if valueSettable == true || selectedTextSettable == true {
            return .editable
        }
        if role == staticTextRole || role == webAreaRole {
            return .readOnly
        }
        return .unknown
    }

    public static func classify(_ error: AXError) -> AXErrorClass {
        switch error {
        case .attributeUnsupported, .noValue, .notImplemented, .apiDisabled,
             .failure, .invalidUIElement:
            return .unsupported
        default:
            return .failed
        }
    }

    private func editability(of element: AXUIElement) -> Editability {
        var roleValue: CFTypeRef?
        let roleError = AXUIElementCopyAttributeValue(
            element,
            kAXRoleAttribute as CFString,
            &roleValue
        )
        let role = roleError == .success ? roleValue as? String : nil

        return Self.editability(
            role: role,
            valueSettable: isSettable(element, kAXValueAttribute as CFString),
            selectedTextSettable: isSettable(element, kAXSelectedTextAttribute as CFString)
        )
    }

    // MARK: - Вспомогательное

    private func focusedElement() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        _ = AXUIElementSetMessagingTimeout(system, Self.messagingTimeout)

        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(
            system,
            kAXFocusedUIElementAttribute as CFString,
            &value
        )
        guard error == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else {
            return nil
        }
        return (value as! AXUIElement)
    }

    private func selectedRange(of element: AXUIElement) -> AXRangeResult {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            &value
        )
        if error != .success {
            return .failure(Self.caretFailure(error))
        }
        guard let value else {
            return .failure(.failed)
        }
        guard CFGetTypeID(value) == AXValueGetTypeID() else {
            return .failure(.failed)
        }
        let axValue = value as! AXValue
        var range = CFRange()
        guard AXValueGetValue(axValue, .cfRange, &range) else {
            return .failure(.failed)
        }
        return .success(range)
    }

    private func isSettable(_ element: AXUIElement, _ attribute: CFString) -> Bool? {
        var settable = DarwinBoolean(false)
        let error = AXUIElementIsAttributeSettable(element, attribute, &settable)
        guard error == .success else {
            return nil
        }
        return settable.boolValue
    }

    private func string(
        for range: Range<Int>,
        in element: AXUIElement
    ) -> (text: String?, error: AXError?) {
        var cfRange = CFRange(
            location: range.lowerBound,
            length: range.upperBound - range.lowerBound
        )
        guard let parameter = AXValueCreate(.cfRange, &cfRange) else {
            return (nil, .failure)
        }
        var value: CFTypeRef?
        let error = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXStringForRangeParameterizedAttribute as CFString,
            parameter,
            &value
        )
        guard error == .success else {
            return (nil, error)
        }
        return (value as? String, nil)
    }

    private static func caretFailure(_ error: AXError) -> CaretRead {
        isUnsupportedAttribute(error) ? .unsupported : .failed
    }

    private static func isUnsupportedAttribute(_ error: AXError) -> Bool {
        error == .attributeUnsupported || error == .parameterizedAttributeUnsupported
    }
}

private enum AXRangeResult {
    case success(CFRange)
    case failure(CaretRead)
}
