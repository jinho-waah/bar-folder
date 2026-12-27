// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BarFolder",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "BarKit"),
        .executableTarget(name: "BarFolder", dependencies: ["BarKit"]),
        .executableTarget(name: "barcheck", dependencies: ["BarKit"]),
        .testTarget(name: "BarKitTests", dependencies: ["BarKit"]),
    ]
)
