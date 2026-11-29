// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MakeRoomCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "MakeRoomCore", targets: ["MakeRoomCore"]),
    ],
    targets: [
        .target(name: "MakeRoomCore"),
        .testTarget(name: "MakeRoomCoreTests", dependencies: ["MakeRoomCore"]),
    ],
    swiftLanguageModes: [.v6]
)
