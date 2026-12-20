// swift-tools-version: 6.0
import PackageDescription

// Stand-ins, for a Linux build of the app, for the macro plugins SwiftUI's macros name: Xcode's are macOS binaries.
// Each is an executable named as the module the SDK's `#externalMacro` names, given to swiftc with
// -load-plugin-executable (App/Scripts/linux-build.sh).
let package = Package(
    name: "MacroStandIns",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-syntax.git", exact: "602.0.0"),
    ],
    targets: [
        .executableTarget(
            name: "SwiftUIMacros",
            dependencies: [
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
            ]
        ),
        .executableTarget(
            name: "PreviewsMacros",
            dependencies: [
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
            ]
        ),
    ]
)
