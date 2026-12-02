// swift-tools-version: 6.0
import PackageDescription
import Foundation

// This mode is for offline tests only. Distribution builds always include Sparkle.
let offline = ProcessInfo.processInfo.environment["PRPULSE_OFFLINE_BUILD"] == "1"

let package = Package(
    name: "PRPulse",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "PRPulse", targets: ["PRPulse"]),
        .library(name: "PRPulseCore", targets: ["PRPulseCore"])
    ],
    dependencies: offline ? [] : [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")
    ],
    targets: [
        .target(name: "PRPulseCore"),
        .executableTarget(
            name: "PRPulse",
            dependencies: [.target(name: "PRPulseCore")] + (offline ? [] : [.product(name: "Sparkle", package: "Sparkle")]),
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "PRPulseCoreTests", dependencies: ["PRPulseCore"])
    ]
)
