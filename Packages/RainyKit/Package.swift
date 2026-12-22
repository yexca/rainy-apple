// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "RainyKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "RainyKit", targets: ["RainyKit", "RainyModel", "RainyAPI", "RainyPlayer", "RainyAudio"]),
    ],
    targets: [
        .target(name: "RainyModel"),
        .target(name: "RainyAPI", dependencies: ["RainyModel"]),
        .target(name: "RainyPlayer", dependencies: ["RainyModel"]),
        .target(name: "RainyAudio", dependencies: ["RainyModel", "RainyPlayer"]),
        .target(name: "RainyKit", dependencies: ["RainyModel", "RainyAPI", "RainyPlayer", "RainyAudio"]),

        .target(name: "LoopbackServer", path: "Tests/LoopbackServer"),
        .testTarget(name: "RainyModelTests", dependencies: ["RainyModel"], resources: [.copy("Fixtures")]),
        .testTarget(name: "RainyAPITests", dependencies: ["RainyAPI", "LoopbackServer"]),
        .testTarget(name: "RainyPlayerTests", dependencies: ["RainyPlayer"]),
        .testTarget(name: "RainyAudioTests", dependencies: ["RainyAudio", "LoopbackServer"]),
        .testTarget(name: "RainyKitTests", dependencies: ["RainyKit", "LoopbackServer"]),
    ],
    swiftLanguageModes: [.v6]
)
