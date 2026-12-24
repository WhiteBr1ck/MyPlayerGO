// swift-tools-version: 6.2
import PackageDescription

// libass, built by ios/scripts/build-libass.sh.
let package = Package(
    name: "Ass",
    platforms: [.iOS(.v26)],
    products: [.library(name: "AssLibrary", targets: ["AssLibrary"])],
    targets: [
        .binaryTarget(name: "Ass", path: "build/Ass.xcframework"),
        .target(name: "AssBlend", cSettings: [.unsafeFlags(["-O3"])]),
        .target(name: "AssLibrary", dependencies: ["Ass", "AssBlend"]),
    ]
)
