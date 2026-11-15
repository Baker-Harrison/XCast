// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "XCast",
    platforms: [
        .macOS(.v15)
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
        // Shared by the app and its modules: the module protocol and global hotkeys.
        .target(
            name: "XCastKit",
            path: "Sources/XCastKit"
        ),
        // Modules. Each one used to be a standalone app.
        .target(
            name: "AwakeKit",
            dependencies: ["XCastKit"],
            path: "Sources/Modules/Awake",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("UserNotifications"),
            ]
        ),
        .target(
            name: "SwitcherKit",
            dependencies: ["XCastKit"],
            path: "Sources/Modules/Switcher",
            linkerSettings: [
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Carbon"),
            ]
        ),
        // The macOS app (AppKit + SwiftUI).
        .executableTarget(
            name: "XCast",
            dependencies: ["XCastCore", "XCastKit", "AwakeKit", "SwitcherKit"],
            path: "Sources/XCast"
        ),
        .testTarget(
            name: "XCastCoreTests",
            dependencies: ["XCastCore"],
            path: "Tests/XCastCoreTests"
        ),
        .testTarget(
            name: "AwakeKitTests",
            dependencies: ["AwakeKit"],
            path: "Tests/AwakeKitTests"
        ),
        .testTarget(
            name: "SwitcherKitTests",
            dependencies: ["SwitcherKit"],
            path: "Tests/SwitcherKitTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
