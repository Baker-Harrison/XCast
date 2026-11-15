// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "XCast",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "XCast", targets: ["XCast"]),
        .library(name: "XCastCore", targets: ["XCastCore"])
    ],
    targets: [
        // Platform-independent logic: fuzzy search, calculator, unit conversion,
        // clipboard history, snippets, script command parsing, window geometry...
        .target(
            name: "XCastCore",
            path: "Sources/XCastCore"
        ),
        // The macOS app (AppKit + SwiftUI).
        .executableTarget(
            name: "XCast",
            dependencies: ["XCastCore"],
            path: "Sources/XCast"
        ),
        .testTarget(
            name: "XCastCoreTests",
            dependencies: ["XCastCore"],
            path: "Tests/XCastCoreTests"
        )
    ]
)
