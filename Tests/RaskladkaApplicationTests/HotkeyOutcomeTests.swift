import Testing
import RaskladkaApplication
import RaskladkaDomain
import RaskladkaTestSupport

private let abc = Fixture.layout("ABC")

private func makeReplacement() throws -> WordReplacement {
    let keys = typed("ghbdtn", in: abc)
    let segment = WordSegment(range: 0..<keys.count, keys: keys)
    return try #require(TypedWordConversion().replacement(for: segment, pair: Fixture.abcWin))
}

@Suite("HotkeyOutcome")
struct HotkeyOutcomeTests {
    @Test("isFailure — все неудачные и успешные исходы")
    func isFailureTable() throws {
        let replacement = try makeReplacement()
        let correction = try #require(
            TextCorrection(
                expectedText: "еще ",
                insertText: "ещё ",
                switchTo: nil,
                restoreLayout: nil,
                kinds: [.yo]
            )
        )

        let failures: [HotkeyOutcome] = [
            .wordAborted,
            .wordPartial,
            .selectionPartial,
            .selectionUnchanged,
            .nothingSelected,
            .selectionRefused(.disabledForApp),
            .selectionRefused(.notEditable),
            .selectionRefused(.unverifiedField),
            .selectionRefused(.clipboardChanged),
            .selectionRefused(.clipboardUnavailable),
            .selectionRefused(.unsafeClipboardText),
            .selectionRefused(.tooLongForTyping),
            .skipped(.modifiersHeld),
            .skipped(.secureInput),
            .skipped(.noLayoutPair),
            .autoPartial,
        ]
        for outcome in failures {
            #expect(outcome.isFailure, "\(outcome) должен считаться неудачей")
        }

        let successes: [HotkeyOutcome] = [
            .wordReplaced(replacement, isUndo: false),
            .wordReplaced(replacement, isUndo: true),
            .selectionConverted(to: abc.id),
            .layoutSwitched,
            .skipped(.cancelled),
            .autoSwitched(replacement, originalCore: "ghbdtn"),
            .autoTextCorrected(correction, kind: .yo, originalCore: "еще"),
            .autoTextUndone(kind: .yo, originalCore: "еще"),
            .autoSkipped(.cancelled),
            .autoSkipped(.secureInput),
            .autoSkipped(.appChanged),
            .autoSkipped(.modifiersHeld),
            .autoSkipped(.selectionPresent),
            .autoSkipped(.textMismatch),
            .autoSkipped(.unverified),
        ]
        for outcome in successes {
            #expect(!outcome.isFailure, "\(outcome) не должен считаться неудачей")
        }
    }
}
