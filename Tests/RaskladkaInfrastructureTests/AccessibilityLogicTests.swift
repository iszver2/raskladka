import ApplicationServices
import RaskladkaApplication
import RaskladkaInfrastructure
import Testing

@Test("Редактируемость поля по роли и записываемости атрибутов")
func editabilityTable() {
    #expect(
        AXFocusedTextReader.editability(
            role: "AXTextField",
            valueSettable: true,
            selectedTextSettable: false
        ) == .editable
    )
    #expect(
        AXFocusedTextReader.editability(
            role: "AXTextField",
            valueSettable: false,
            selectedTextSettable: true
        ) == .editable
    )
    #expect(
        AXFocusedTextReader.editability(
            role: "AXStaticText",
            valueSettable: nil,
            selectedTextSettable: nil
        ) == .readOnly
    )
    #expect(
        AXFocusedTextReader.editability(
            role: "AXWebArea",
            valueSettable: false,
            selectedTextSettable: false
        ) == .readOnly
    )
    #expect(
        AXFocusedTextReader.editability(
            role: "AXButton",
            valueSettable: nil,
            selectedTextSettable: false
        ) == .unknown
    )
}

@Test("Классификация ошибок AX")
func classifyAXErrors() {
    #expect(AXFocusedTextReader.classify(.attributeUnsupported) == .unsupported)
    #expect(AXFocusedTextReader.classify(.noValue) == .unsupported)
    #expect(AXFocusedTextReader.classify(.notImplemented) == .unsupported)
    #expect(AXFocusedTextReader.classify(.apiDisabled) == .unsupported)
    #expect(AXFocusedTextReader.classify(.failure) == .unsupported)
    #expect(AXFocusedTextReader.classify(.invalidUIElement) == .unsupported)

    #expect(AXFocusedTextReader.classify(.cannotComplete) == .failed)
    #expect(AXFocusedTextReader.classify(.illegalArgument) == .failed)
    #expect(AXFocusedTextReader.classify(.parameterizedAttributeUnsupported) == .failed)
}
