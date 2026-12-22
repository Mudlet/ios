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

// REMOTE_PLAY is in debug builds, and in a release only where App/Scripts/build-ipa.sh --remote-play asks for it: without
// it the package is empty, and no OpenSSL is linked
var settings: [SwiftSetting] = [.define("REMOTE_PLAY", .when(configuration: .debug))]
if Context.environment["MUDLET_REMOTE_PLAY"] == "REMOTE_PLAY" { settings = [.define("REMOTE_PLAY")] }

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
            swiftSettings: settings,
            linkerSettings: links
        ),
        .testTarget(name: "MudletRtcTests", dependencies: ["MudletRtc", "CDataChannel"]),
    ]
)
