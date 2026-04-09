// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "InstrumentKit",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(name: "instrumentkit", targets: ["InstrumentKit"]),
        .library(name: "InstrumentKitCore", targets: ["InstrumentKitCore"]),
    ],
    targets: [
        .target(
            name: "InstrumentKitCore"
        ),
        .executableTarget(
            name: "InstrumentKit",
            dependencies: ["InstrumentKitCore"]
        ),
        .testTarget(
            name: "InstrumentKitCoreTests",
            dependencies: ["InstrumentKitCore"],
            resources: [
                .process("Fixtures"),
            ]
        ),
    ]
)
