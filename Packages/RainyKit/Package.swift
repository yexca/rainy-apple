// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "RainyKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "RainyKit", targets: [
            "RainyKit", "RainyModel", "RainyAPI", "RainyPlayer", "RainyAudio", "RainyStore", "RainyScreens",
        ]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.12.1"),
    ],
    targets: [
        .target(name: "RainyModel"),
        .target(name: "RainyAPI", dependencies: ["RainyModel"]),
        .target(name: "RainyPlayer", dependencies: ["RainyModel"]),
        .target(name: "RainyAudio", dependencies: ["RainyModel", "RainyPlayer"]),
        .target(name: "RainyStore", dependencies: ["RainyModel", .product(name: "GRDB", package: "GRDB.swift")]),
        .target(name: "RainyKit", dependencies: ["RainyModel", "RainyAPI", "RainyPlayer", "RainyAudio", "RainyStore"]),
        .target(name: "RainyScreens", dependencies: ["RainyKit", "RainyModel", "RainyAPI", "RainyPlayer"]),

        .target(name: "LoopbackServer", path: "Tests/LoopbackServer"),
        .target(
            name: "KitSupport", dependencies: ["RainyKit", "RainyStore", "LoopbackServer"], path: "Tests/KitSupport"
        ),
        .testTarget(name: "RainyModelTests", dependencies: ["RainyModel"], resources: [.copy("Fixtures")]),
        .testTarget(name: "RainyAPITests", dependencies: ["RainyAPI", "LoopbackServer"]),
        .testTarget(name: "RainyPlayerTests", dependencies: ["RainyPlayer"]),
        .testTarget(name: "RainyAudioTests", dependencies: ["RainyAudio", "KitSupport", "LoopbackServer"]),
        .testTarget(name: "RainyStoreTests", dependencies: ["RainyStore", "KitSupport"]),
        .testTarget(name: "RainyKitTests", dependencies: ["RainyKit", "KitSupport", "LoopbackServer"]),
        .testTarget(name: "RainyScreensTests", dependencies: ["RainyScreens", "KitSupport", "LoopbackServer"]),
    ],
    swiftLanguageModes: [.v6]
)
