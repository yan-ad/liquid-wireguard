// swift-tools-version:6.4

import PackageDescription

let package = Package(
    name: "LiquidWireGuardLocal",
    platforms: [
        .macOS(.v27)
    ],
    products: [
        .executable(name: "LiquidWireGuard", targets: ["LiquidWireGuard"])
    ],
    targets: [
        .target(
            name: "CLiquidWireGuard",
            path: "Sources/CLiquidWireGuard",
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("include")
            ]
        ),
        .executableTarget(
            name: "LiquidWireGuard",
            dependencies: ["CLiquidWireGuard"],
            path: "Sources/LiquidWireGuard",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("LocalAuthentication"),
                .linkedFramework("Network"),
                .linkedFramework("Security"),
                .linkedFramework("SwiftUI")
            ]
        )
    ]
)
