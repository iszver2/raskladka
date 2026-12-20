import Foundation
import Testing
import RaskladkaApplication
import RaskladkaDomain
import RaskladkaTestSupport

private let abc = Fixture.layout("ABC")
private let russianWin = Fixture.layout("RussianWin")

private func makeReplacement(
    _ text: String = "ghbdtn",
    from layout: KeyboardLayout = abc,
    pair: LayoutPair = Fixture.abcWin
) -> WordReplacement {
    let keys = typed(text, in: layout)
    let segment = WordSegment(range: 0..<keys.count, keys: keys)
    guard let replacement = TypedWordConversion().replacement(for: segment, pair: pair) else {
        preconditionFailure("Тестовое слово не переводится")
    }
    return replacement
}

@Suite("SoundCue")
struct SoundCueTests {
    @Test("таблица соответствия исходов и звуков")
    func cueTable() throws {
        let toSecond = makeReplacement()
        let toFirst = makeReplacement("руддщ", from: russianWin)
        let pair = Fixture.abcWin
        let correction = try #require(
            TextCorrection(
                expectedText: "еще ",
                insertText: "ещё ",
                switchTo: nil,
                restoreLayout: nil,
                kinds: [.yo]
            )
        )

        #expect(toSecond.targetLayout == pair.second.id)
        #expect(toFirst.targetLayout == pair.first.id)

        #expect(SoundCue.cue(for: .wordReplaced(toFirst, isUndo: false), pair: pair) == .convertedToFirst)
        #expect(SoundCue.cue(for: .wordReplaced(toSecond, isUndo: false), pair: pair) == .convertedToSecond)
        #expect(SoundCue.cue(for: .wordReplaced(toFirst, isUndo: true), pair: pair) == .undone)
        #expect(SoundCue.cue(for: .wordReplaced(toSecond, isUndo: true), pair: pair) == .undone)

        #expect(SoundCue.cue(for: .selectionConverted(to: pair.first.id), pair: pair) == .convertedToFirst)
        #expect(SoundCue.cue(for: .selectionConverted(to: pair.second.id), pair: pair) == .convertedToSecond)

        #expect(SoundCue.cue(for: .wordReplaced(toSecond, isUndo: false), pair: nil) == .convertedToFirst)
        #expect(SoundCue.cue(for: .wordReplaced(toFirst, isUndo: false), pair: nil) == .convertedToFirst)
        #expect(SoundCue.cue(for: .selectionConverted(to: pair.second.id), pair: nil) == .convertedToFirst)
        #expect(SoundCue.cue(for: .selectionConverted(to: pair.first.id), pair: nil) == .convertedToFirst)
        #expect(SoundCue.cue(for: .wordReplaced(toSecond, isUndo: true), pair: nil) == .undone)

        #expect(SoundCue.cue(for: .wordAborted, pair: pair) == .refused)
        #expect(SoundCue.cue(for: .wordPartial, pair: pair) == .refused)
        #expect(SoundCue.cue(for: .selectionPartial, pair: pair) == .refused)
        #expect(SoundCue.cue(for: .selectionUnchanged, pair: pair) == .refused)

        #expect(SoundCue.cue(for: .selectionRefused(.unverifiedField), pair: pair) == .refused)
        #expect(SoundCue.cue(for: .selectionRefused(.disabledForApp), pair: pair) == .refused)
        #expect(SoundCue.cue(for: .selectionRefused(.notEditable), pair: pair) == .refused)

        #expect(SoundCue.cue(for: .skipped(.secureInput), pair: pair) == .refused)
        #expect(SoundCue.cue(for: .skipped(.noLayoutPair), pair: pair) == .refused)
        #expect(SoundCue.cue(for: .skipped(.modifiersHeld), pair: pair) == .refused)
        #expect(SoundCue.cue(for: .skipped(.cancelled), pair: pair) == nil)

        #expect(SoundCue.cue(for: .nothingSelected, pair: pair) == .nothing)
        #expect(SoundCue.cue(for: .layoutSwitched, pair: pair) == nil)

        #expect(
            SoundCue.cue(
                for: .autoSwitched(toSecond, originalCore: "ghbdtn"),
                pair: pair
            ) == .convertedToSecond
        )
        #expect(
            SoundCue.cue(
                for: .autoSwitched(toFirst, originalCore: "руддщ"),
                pair: pair
            ) == .convertedToFirst
        )
        #expect(
            SoundCue.cue(
                for: .autoTextCorrected(correction, kind: .yo, originalCore: "еще"),
                pair: pair
            ) == .autoCorrected
        )
        #expect(
            SoundCue.cue(
                for: .autoTextUndone(kind: .yo, originalCore: "еще"),
                pair: pair
            ) == .undone
        )
        #expect(SoundCue.cue(for: .autoPartial, pair: pair) == .refused)
        #expect(SoundCue.cue(for: .autoSkipped(.unverified), pair: pair) == nil)
        #expect(SoundCue.cue(for: .autoSkipped(.cancelled), pair: pair) == nil)
    }
}
