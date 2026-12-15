// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FourStrings",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "FourStringsCore", path: "Sources/FourStringsCore"),
        .executableTarget(name: "FourStrings", dependencies: ["FourStringsCore"], path: "Sources/FourStrings"),
        .testTarget(name: "FourStringsCoreTests", dependencies: ["FourStringsCore"], path: "Tests/FourStringsCoreTests"),
    ]
)
