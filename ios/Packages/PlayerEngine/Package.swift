// swift-tools-version: 6.2

import Foundation
import PackageDescription

// Dolby Vision Profile 7 FEL composed from both layers. Off by default; it is
// built in only with MPG_DUAL_LAYER=1 in the environment of the build.
let dualLayer = ProcessInfo.processInfo.environment["MPG_DUAL_LAYER"] == "1"

var engineTraits: Set<Package.Dependency.Trait> = ["DolbyVisionFelCurves"]
var swiftSettings: [SwiftSetting] = [.swiftLanguageMode(.v5)]
if dualLayer {
    engineTraits.insert("DualLayerDolbyVision")
    swiftSettings.append(.define("MPG_DUAL_LAYER"))
}

let package = Package(
    name: "PlayerEngine",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "PlayerEngine", targets: ["PlayerEngine"]),
    ],
    dependencies: [
        .package(url: "https://github.com/superuser404notfound/AetherEngine", exact: "7.85.0", traits: engineTraits),
        // The engine lets these two float; they are part of what was tested.
        .package(url: "https://github.com/superuser404notfound/FFmpegBuild", exact: "4.2.2"),
        .package(url: "https://github.com/superuser404notfound/LibDovi", exact: "2.2.0"),
    ],
    targets: [
        .target(
            name: "PlayerEngine",
            dependencies: [.product(name: "AetherEngine", package: "AetherEngine")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "PlayerEngineTests",
            dependencies: ["PlayerEngine"],
            swiftSettings: swiftSettings
        ),
    ]
)
