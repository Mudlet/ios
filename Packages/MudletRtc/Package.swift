// swift-tools-version: 6.0
import PackageDescription

// The WebRTC data channel to Mudlet on a PC (docs/architecture.md, "Playing through Mudlet on a PC"), over
// libdatachannel's C interface, the module CDataChannel. The library is not in git: Scripts/build.sh builds it into
// Built, for iOS on a Mac, and on Linux for the tests.
#if os(Linux)
    let library = Target.systemLibrary(name: "CDataChannel", path: "Built/linux/include")
    let links: [LinkerSetting] = [
        .unsafeFlags(["-L\(Context.packageDirectory)/Built/linux/lib"]),
        .linkedLibrary("datachannel-static"), .linkedLibrary("juice-static"), .linkedLibrary("usrsctp"),
        .linkedLibrary("ssl"), .linkedLibrary("crypto"), .linkedLibrary("stdc++"),
    ]
#else
    let library = Target.binaryTarget(name: "CDataChannel", path: "Built/MudletRtcCore.xcframework")
    let links: [LinkerSetting] = [.linkedLibrary("c++")]
#endif

let package = Package(
    name: "MudletRtc",
    platforms: [.iOS(.v18)],
    products: [
        .library(name: "MudletRtc", targets: ["MudletRtc"]),
    ],
    dependencies: [
        .package(path: "../MudletCore"),
    ],
    targets: [
        library,
        .target(
            name: "MudletRtc",
            dependencies: ["CDataChannel", .product(name: "MudletCore", package: "MudletCore")],
            linkerSettings: links
        ),
        .testTarget(name: "MudletRtcTests", dependencies: ["MudletRtc", "CDataChannel"]),
    ]
)
