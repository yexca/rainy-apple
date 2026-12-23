// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "RainyKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "RainyKit", targets: [
            "RainyKit", "RainyModel", "RainyAPI", "RainyPlayer", "RainyAudio", "RainyScreens",
        ]),
    ],
    targets: [
        .target(name: "RainyModel"),
        .target(name: "RainyAPI", dependencies: ["RainyModel"]),
        .target(name: "RainyPlayer", dependencies: ["RainyModel"]),
        .target(name: "RainyAudio", dependencies: ["RainyModel", "RainyPlayer"]),
        .target(name: "RainyKit", dependencies: ["RainyModel", "RainyAPI", "RainyPlayer", "RainyAudio"]),
        .target(name: "RainyScreens", dependencies: ["RainyKit", "RainyModel", "RainyAPI", "RainyPlayer"]),

        .target(name: "LoopbackServer", path: "Tests/LoopbackServer"),
        .target(name: "KitSupport", dependencies: ["RainyKit", "LoopbackServer"], path: "Tests/KitSupport"),
        .testTarget(name: "RainyModelTests", dependencies: ["RainyModel"], resources: [.copy("Fixtures")]),
        .testTarget(name: "RainyAPITests", dependencies: ["RainyAPI", "LoopbackServer"]),
        .testTarget(name: "RainyPlayerTests", dependencies: ["RainyPlayer"]),
        .testTarget(name: "RainyAudioTests", dependencies: ["RainyAudio", "LoopbackServer"]),
        .testTarget(name: "RainyKitTests", dependencies: ["RainyKit", "KitSupport", "LoopbackServer"]),
        .testTarget(name: "RainyScreensTests", dependencies: ["RainyScreens", "KitSupport", "LoopbackServer"]),
    ],
    swiftLanguageModes: [.v6]
)
