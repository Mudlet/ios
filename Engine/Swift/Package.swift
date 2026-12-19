// swift-tools-version: 6.0
import PackageDescription

// The engine for the Swift app: MudletEngine's LiveEngineControl and LiveEngine implement MudletCore's protocols over
// MudletEngineCore.xcframework, the engine built for iOS (libmudlet, Qt and the bridge, merged by
// scripts/merge-engine-lib.py and scripts/make-xcframework.py; CI's artifact mudlet-engine-xcframework). The
// XCFramework is not in git: build it, or fetch CI's, into this folder first ("Building the engine" in CONTRIBUTING.md).
// What imports MudletEngine needs C++ interoperability on, as MudletEngine is built with it.
let package = Package(
    name: "MudletEngine",
    platforms: [.iOS(.v18)],
    products: [
        .library(name: "MudletEngine", targets: ["MudletEngine"]),
    ],
    dependencies: [
        .package(path: "../../Packages/MudletCore"),
    ],
    targets: [
        .binaryTarget(name: "MudletEngineCore", path: "MudletEngineCore.xcframework"),
        .target(
            name: "MudletEngine",
            dependencies: [.product(name: "MudletCore", package: "MudletCore"), "MudletEngineCore"],
            swiftSettings: [.interoperabilityMode(.Cxx)],
            // What the engine's own link needs of the system: scripts/check-package-links.py holds these to the
            // XCFramework's link.json
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CFNetwork"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreText"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("Foundation"),
                .linkedFramework("IOKit"),
                .linkedFramework("ImageIO"),
                .linkedFramework("Metal"),
                .linkedFramework("MobileCoreServices"),
                .linkedFramework("Network"),
                .linkedFramework("OpenGLES"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("Security"),
                .linkedFramework("UIKit"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedLibrary("c++"),
                .linkedLibrary("m"),
                .linkedLibrary("z"),
            ]
        ),
        .testTarget(
            name: "MudletEngineTests",
            dependencies: ["MudletEngine", .product(name: "MudletCoreTesting", package: "MudletCore")],
            swiftSettings: [.interoperabilityMode(.Cxx)]
        ),
    ]
)
