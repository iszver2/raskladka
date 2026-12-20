import Testing
@testable import RaskladkaApplication
import RaskladkaDomain
import RaskladkaTestSupport

/// Диагностические представления типов операции не раскрывают текст выделения.
@Suite("Безопасные описания операции")
struct OperationSafeDescriptionTests {
    private let secret = "секрет"
    private let latinSecret = "ctrhtn"

    @Test("П-5.1 CaretRead, SelectionRead, ConversionRequest, HotkeyOutcome")
    func operationValuesDoNotLeakText() throws {
        let russianWin = Fixture.layout("RussianWin")
        let keys = typed(secret, in: russianWin)
        let segment = WordSegment(range: 0..<keys.count, keys: keys)
        let replacement = try #require(
            TypedWordConversion().replacement(for: segment, pair: Fixture.abcWin)
        )

        var buffer = TypingBuffer()
        for key in keys {
            buffer.append(key)
        }

        let request = ConversionRequest(
            buffer: buffer,
            undo: replacement,
            settings: Settings(),
            pair: Fixture.abcWin,
            currentLayout: russianWin.id,
            frontmostBundleID: "com.example.app"
        )
        let correction = try #require(
            TextCorrection(
                expectedText: "секрет ",
                insertText: "секрит ",
                switchTo: nil,
                restoreLayout: nil,
                kinds: [.typo]
            )
        )
        let autoQuery = AutoQuery(
            segment: segment,
            epoch: 1,
            bufferRevision: 1,
            pair: Fixture.abcWin,
            currentLayout: russianWin.id,
            frontmostBundleID: "com.example.app",
            settings: Settings(),
            precededBySpaceInBuffer: true
        )
        let autoDecision = AutoDecision.text(correction, kind: .typo, originalCore: secret)
        let autoRequest = AutoApplyRequest(
            action: .apply(autoDecision),
            expectedBundleID: "com.example.app",
            precededBySpaceInBuffer: true,
            settings: Settings()
        )
        let autoUndoRequest = AutoApplyRequest(
            action: .undoText(correction.inverse, kind: .typo, originalCore: secret),
            expectedBundleID: "com.example.app",
            precededBySpaceInBuffer: true,
            settings: Settings()
        )

        let values: [Any] = [
            CaretRead.text(secret),
            CaretRead.selectionPresent,
            SelectionRead.selected(text: secret, editability: .editable),
            SelectionRead.selected(text: latinSecret, editability: .unknown),
            request,
            HotkeyOutcome.wordReplaced(replacement, isUndo: false),
            HotkeyOutcome.selectionRefused(.unverifiedField),
            HotkeyOutcome.selectionPartial,
            autoQuery,
            autoDecision,
            autoRequest,
            autoUndoRequest,
            HotkeyOutcome.autoSwitched(replacement, originalCore: secret),
            HotkeyOutcome.autoTextCorrected(correction, kind: .typo, originalCore: secret),
            HotkeyOutcome.autoTextUndone(kind: .typo, originalCore: secret),
        ]

        for value in values {
            assertSafe(value)
        }
    }

    @Test("П-5.2 Action и PipelineEffect не раскрывают текст")
    func autoActionAndEffectDoNotLeakText() throws {
        let correction = try #require(
            TextCorrection(
                expectedText: "секрет ",
                insertText: "секрит ",
                switchTo: nil,
                restoreLayout: nil,
                kinds: [.typo]
            )
        )
        let action = AutoApplyRequest.Action.undoText(
            correction.inverse,
            kind: .typo,
            originalCore: secret
        )
        for description in [String(describing: action), String(reflecting: action)] {
            #expect(!description.contains(secret))
        }

        let effect = PipelineEffect.rememberException(secret)
        for description in [String(describing: effect), String(reflecting: effect)] {
            #expect(!description.contains(secret))
            #expect(description == "rememberException(<скрыто>)")
        }
    }

    private func assertSafe(_ value: Any) {
        for description in [String(describing: value), String(reflecting: value)] {
            for forbidden in [secret, latinSecret, "с", "е", "к"] {
                #expect(
                    !description.contains(forbidden),
                    "описание «\(description)» раскрывает «\(forbidden)»"
                )
            }
        }
    }
}
