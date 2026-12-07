import Foundation
import Testing
@testable import MakeRoomCore

@Suite struct ByteFormatTests {
    let en = Locale(identifier: "en_US")

    @Test func formatsDecimalOneDecimal() {
        #expect(ByteFormat.string(4_210_000_000, locale: en) == "4.2\u{00A0}GB")
        #expect(ByteFormat.string(289_700_000_000, locale: en) == "289.7\u{00A0}GB")
        #expect(ByteFormat.string(850_300_000, locale: en) == "850.3\u{00A0}MB")
        #expect(ByteFormat.string(2_000_000_000_000, locale: en) == "2.0\u{00A0}TB")
        #expect(ByteFormat.string(0, locale: en) == "0\u{00A0}KB")
    }

    @Test func belowOneMegabyteUsesWholeKilobytes() {
        #expect(ByteFormat.string(512_000, locale: en) == "512\u{00A0}KB")
        #expect(ByteFormat.string(999_499, locale: en) == "999\u{00A0}KB")
        #expect(ByteFormat.string(999_500, locale: en) == "1.0\u{00A0}MB")
    }

    @Test func promotesUnitWhenRoundedValueReaches1000() {
        #expect(ByteFormat.string(999_949_999, locale: en) == "999.9\u{00A0}MB")
        #expect(ByteFormat.string(999_950_000, locale: en) == "1.0\u{00A0}GB")
        #expect(ByteFormat.string(999_999_999, locale: en) == "1.0\u{00A0}GB")
        #expect(ByteFormat.string(999_950_000_000, locale: en) == "1.0\u{00A0}TB")
    }

    /// A no-break space: at the largest text sizes "6.8 MB" must never break into "6.8" and "MB" on two lines.
    @Test func numberAndUnitNeverBreakApart() {
        for bytes: Int64 in [0, 512_000, 6_800_000, 4_210_000_000, 2_000_000_000_000] {
            let text = ByteFormat.string(bytes, locale: en)
            #expect(!text.contains(" "), "\(text)")
            #expect(text.contains("\u{00A0}"), "\(text)")
        }
    }

    @Test func usesLocaleDecimalSeparator() {
        #expect(ByteFormat.string(4_210_000_000, locale: Locale(identifier: "de_DE")) == "4,2\u{00A0}GB")
    }
}
