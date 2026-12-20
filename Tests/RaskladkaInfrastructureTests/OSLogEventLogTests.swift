import Testing
import RaskladkaApplication
import RaskladkaDomain
@testable import RaskladkaInfrastructure

private let abc = LayoutID(rawValue: "com.apple.keylayout.ABC")
private let russianWin = LayoutID(rawValue: "com.apple.keylayout.RussianWin")

@Suite("Журнал OSLog")
struct OSLogEventLogTests {
    @Test("описание layoutCorrected: системная раскладка и её отсутствие")
    func layoutCorrectedDescription() {
        #expect(
            OSLogEventLog.describe(.layoutCorrected(from: abc, to: russianWin, system: abc))
                == "layoutCorrected from=com.apple.keylayout.ABC"
                + " to=com.apple.keylayout.RussianWin"
                + " system=com.apple.keylayout.ABC"
        )
        #expect(
            OSLogEventLog.describe(.layoutCorrected(from: abc, to: russianWin, system: nil))
                == "layoutCorrected from=com.apple.keylayout.ABC"
                + " to=com.apple.keylayout.RussianWin system=-"
        )
    }

    @Test("описание layoutDoubt: системная раскладка и её отсутствие")
    func layoutDoubtDescription() {
        #expect(
            OSLogEventLog.describe(
                .layoutDoubt(stored: abc, symbol: russianWin, system: abc)
            )
                == "layoutDoubt stored=com.apple.keylayout.ABC"
                + " symbol=com.apple.keylayout.RussianWin"
                + " system=com.apple.keylayout.ABC"
        )
        #expect(
            OSLogEventLog.describe(
                .layoutDoubt(stored: abc, symbol: russianWin, system: nil)
            )
                == "layoutDoubt stored=com.apple.keylayout.ABC"
                + " symbol=com.apple.keylayout.RussianWin system=-"
        )
    }
}
