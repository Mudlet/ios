// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MudletCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "MudletCore", targets: ["MudletCore"]),
        .library(name: "MudletCoreTesting", targets: ["MudletCoreTesting"]),
    ],
    targets: [
        .target(name: "MudletCore"),
        .target(name: "MudletCoreTesting", dependencies: ["MudletCore"]),
        .testTarget(name: "MudletCoreTests", dependencies: ["MudletCore"]),
        .testTarget(name: "MudletCoreTestingTests", dependencies: ["MudletCore", "MudletCoreTesting"]),
    ]
)
