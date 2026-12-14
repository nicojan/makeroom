import Testing
@testable import MakeRoomCore

@Test func test_milestones() {
    #expect(DeleteMilestone.crossed(from: 0, to: 50_000_000) == nil)
    #expect(DeleteMilestone.crossed(from: 90_000_000, to: 120_000_000) == 100_000_000)
    #expect(DeleteMilestone.crossed(from: 950_000_000, to: 1_200_000_000) == 1_000_000_000)
    #expect(DeleteMilestone.crossed(from: 1_900_000_000, to: 2_100_000_000) == 2_000_000_000)
    #expect(DeleteMilestone.crossed(from: 0, to: 3_500_000_000) == 3_000_000_000)
    #expect(DeleteMilestone.crossed(from: 2_100_000_000, to: 1_500_000_000) == nil)
    #expect(DeleteMilestone.crossed(from: 1_000_000_000, to: 1_500_000_000) == nil)
    #expect(DeleteMilestone.crossed(from: 0, to: 950_000_000) == 900_000_000)
}
