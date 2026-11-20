// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "XCast",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "XCast", targets: ["XCast"]),
        .executable(name: "XCastProcessHost", targets: ["XCastProcessHost"]),
        .library(name: "XCastCore", targets: ["XCastCore"])
    ],
    targets: [
        .target(
            name: "XCastCore",
            path: "Sources/XCastCore"
        ),
        .target(
            name: "XCastKit",
            path: "Sources/XCastKit"
        ),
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
            name: "AgentsKit",
            dependencies: ["XCastKit", "XCastCore"],
            path: "Sources/Modules/Agents",
            linkerSettings: [
                .linkedFramework("NaturalLanguage"),
                .linkedFramework("UserNotifications"),
            ]
        ),
        .executableTarget(
            name: "XCast",
            dependencies: [
                "XCastCore", "XCastKit",
                "CaptureKit", "WindowsKit", "SwitcherKit", "MonitorKit", "FocusKit", "AwakeKit", "PDFLibraryKit",
                "AgentsKit"
            ],
            path: "Sources/XCast"
        ),
        .executableTarget(
            name: "XCastProcessHost",
            dependencies: ["XCastCore"],
            path: "Sources/XCastProcessHost"
        ),
        .testTarget(
            name: "ArchitectureTests",
            path: "Tests/ArchitectureTests"
        ),
        .testTarget(
            name: "XCastTests",
            dependencies: ["XCast"],
            path: "Tests/XCastTests"
        ),
        .testTarget(
            name: "XCastKitTests",
            dependencies: ["XCastKit"],
            path: "Tests/XCastKitTests"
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
            name: "PDFLibraryKitTests",
            dependencies: ["PDFLibraryKit"],
            path: "Tests/PDFLibraryKitTests"
        ),
        .testTarget(
            name: "CaptureKitTests",
            dependencies: ["CaptureKit", "XCastKit"],
            path: "Tests/CaptureKitTests"
        ),
        .testTarget(
            name: "WindowsKitTests",
            dependencies: ["WindowsKit", "XCastKit"],
            path: "Tests/WindowsKitTests"
        ),
        .testTarget(
            name: "SwitcherKitTests",
            dependencies: ["SwitcherKit"],
            path: "Tests/SwitcherKitTests"
        ),
        .testTarget(
            name: "MonitorKitTests",
            dependencies: ["MonitorKit"],
            path: "Tests/MonitorKitTests"
        ),
        .testTarget(
            name: "AgentsKitTests",
            dependencies: ["AgentsKit", "XCastCore"],
            path: "Tests/AgentsKitTests",
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "FocusKitTests",
            dependencies: ["FocusKit", "XCastKit"],
            path: "Tests/FocusKitTests"
        )
    ],
    swiftLanguageModes: [.v6]
)
