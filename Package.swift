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
        .target(name: "XCastCore"),
        .target(name: "XCastKit"),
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
            name: "CaptureKit",
            dependencies: ["XCastKit", "XCastCore"],
            path: "Sources/Modules/Capture",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Vision"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("AVKit"),
            ]
        ),
        .target(
            name: "WindowsKit",
            dependencies: ["XCastKit", "XCastCore"],
            path: "Sources/Modules/Windows",
            linkerSettings: [
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Security"),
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
        .target(
            name: "FocusKit",
            dependencies: ["XCastKit", "XCastCore"],
            path: "Sources/Modules/Focus"
        ),
        .target(
            name: "PDFLibraryKit",
            dependencies: ["XCastKit"],
            path: "Sources/Modules/PDFLibrary"
        ),
        .target(
            name: "MediaKit",
            dependencies: ["XCastKit"],
            path: "Sources/Modules/Media"
        ),
        .executableTarget(
            name: "XCast",
            dependencies: [
                "XCastCore", "XCastKit",
                "CaptureKit", "WindowsKit", "SwitcherKit", "MonitorKit", "FocusKit", "AwakeKit", "PDFLibraryKit", "MediaKit"
            ]
        ),
        .testTarget(name: "ArchitectureTests"),
        .testTarget(name: "XCastTests", dependencies: ["XCast"]),
        .testTarget(name: "XCastKitTests", dependencies: ["XCastKit"]),
        .testTarget(name: "XCastCoreTests", dependencies: ["XCastCore"]),
        .testTarget(name: "AwakeKitTests", dependencies: ["AwakeKit"]),
        .testTarget(name: "PDFLibraryKitTests", dependencies: ["PDFLibraryKit"]),
        .testTarget(name: "CaptureKitTests", dependencies: ["CaptureKit", "XCastKit"]),
        .testTarget(name: "WindowsKitTests", dependencies: ["WindowsKit", "XCastKit"]),
        .testTarget(name: "SwitcherKitTests", dependencies: ["SwitcherKit"]),
        .testTarget(name: "MonitorKitTests", dependencies: ["MonitorKit"]),
        .testTarget(name: "FocusKitTests", dependencies: ["FocusKit", "XCastKit"]),
        .testTarget(name: "MediaKitTests", dependencies: ["MediaKit", "XCastKit"])
    ],
    swiftLanguageModes: [.v6]
)
