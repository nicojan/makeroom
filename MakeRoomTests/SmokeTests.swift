import Testing
import Foundation

@Suite struct SmokeTests {
    @Test func bundleIdentifier() {
        #expect(Bundle.main.bundleIdentifier == "com.nicojan.makeroom")
    }
}
