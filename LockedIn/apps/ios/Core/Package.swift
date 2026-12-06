// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LockedInKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "LockedInKit", targets: ["LockedInKit"])],
    targets: [
        .target(name: "LockedInKit"),
        .testTarget(name: "LockedInKitTests", dependencies: ["LockedInKit"])
    ]
)
