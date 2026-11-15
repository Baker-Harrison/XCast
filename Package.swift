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
            name: "CMonitor",
            path: "Sources/Modules/MonitorC",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]
        ),
        .target(
            name: "MonitorKit",
            dependencies: ["XCastKit", "CMonitor"],
            path: "Sources/Modules/Monitor",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("EventKit"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("UserNotifications"),
            ]
        ),
        // The macOS app (AppKit + SwiftUI).
        .executableTarget(
            name: "XCast",
            dependencies: ["XCastCore", "XCastKit", "AwakeKit", "MonitorKit"],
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
            name: "MonitorKitTests",
            dependencies: ["MonitorKit"],
            path: "Tests/MonitorKitTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
