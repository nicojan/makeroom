import Foundation
import Testing
@testable import MakeRoomCore

@Suite struct ByteFormatTests {
    let en = Locale(identifier: "en_US")

    @Test func formatsDecimalOneDecimal() {
        #expect(ByteFormat.string(4_210_000_000, locale: en) == "4.2 GB")
        #expect(ByteFormat.string(289_700_000_000, locale: en) == "289.7 GB")
        #expect(ByteFormat.string(850_300_000, locale: en) == "850.3 MB")
        #expect(ByteFormat.string(2_000_000_000_000, locale: en) == "2.0 TB")
        #expect(ByteFormat.string(0, locale: en) == "0 KB")
    }

    @Test func belowOneMegabyteUsesWholeKilobytes() {
        #expect(ByteFormat.string(512_000, locale: en) == "512 KB")
        #expect(ByteFormat.string(999_999, locale: en) == "1000 KB")
    }
}
