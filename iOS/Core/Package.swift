// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MyDayCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "MyDayCore", targets: ["MyDayCore"])],
    targets: [
        .target(name: "MyDayCore"),
        .testTarget(name: "MyDayCoreTests", dependencies: ["MyDayCore"])
    ]
)
