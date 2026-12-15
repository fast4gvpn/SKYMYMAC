// swift-tools-version: 5.9
// SPDX-License-Identifier: MIT
import PackageDescription

let package = Package(
    name: "SkyMyMac",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SkyMyMac", targets: ["SkyMyMac"])
    ],
    targets: [
        .target(
            name: "SkyMacCore",
            path: "Sources/SkyMacCore",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("DiskArbitration"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CoreBluetooth"),
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Vision"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("ImageIO"),
                .linkedFramework("CoreImage"),
                .linkedFramework("EventKit"),
                .linkedFramework("Speech"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "SkyMyMac",
            dependencies: ["SkyMacCore"],
            path: "Sources/SkyMacApp"
        ),
        .testTarget(
            name: "SkyMacTests",
            dependencies: ["SkyMacCore"],
            path: "Tests/SkyMacTests"
        )
    ]
)
