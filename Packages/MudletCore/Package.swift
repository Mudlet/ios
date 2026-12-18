// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MudletCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "MudletCore", targets: ["MudletCore"]),
        .library(name: "MudletCoreTesting", targets: ["MudletCoreTesting"]),
        .library(name: "MudletSuggest", targets: ["MudletSuggest"]),
    ],
    dependencies: [
        .package(url: "https://github.com/weichsel/ZIPFoundation", .upToNextMinor(from: "0.9.19"))
    ],
    targets: [
        .target(name: "MudletCore", dependencies: ["ZIPFoundation"]),
        .target(name: "MudletCoreTesting", dependencies: ["MudletCore"]),
        .testTarget(name: "MudletCoreTests", dependencies: ["MudletCore", "ZIPFoundation"]),
        .testTarget(name: "MudletCoreTestingTests", dependencies: ["MudletCore", "MudletCoreTesting"]),
        .target(name: "MudletSuggest"),
        .testTarget(name: "MudletSuggestTests", dependencies: ["MudletSuggest"]),
    ]
)
