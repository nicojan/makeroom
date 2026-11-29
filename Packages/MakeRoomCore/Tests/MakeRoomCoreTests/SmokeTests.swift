import Testing
@testable import MakeRoomCore

@Suite struct SmokeTests {
    @Test func versionIsOne() {
        #expect(MakeRoomCore.version == "1")
    }
}
