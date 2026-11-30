import XCTest

/// Every class in this target drives the app on the Simulator's seeded fake library. On a physical iPhone the
/// seeding and `-uitest-*` flags are compiled out, so these tests would act on the person's real library, and
/// some of them go through the delete flow. Each class calls this first and is skipped on a device.
/// Read-only checks for a device live in MakeRoomDeviceUITests and run only with the MakeRoom-DeviceCheck scheme.
enum SimulatorOnly {
    static func require() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Simulator only: on a physical iPhone this test would act on the real photo library.")
        #endif
    }
}
