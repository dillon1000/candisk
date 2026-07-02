// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "CanDisk",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "CanDisk", targets: ["CanDisk"]),
        .executable(name: "CanDiskPrivilegedHelper", targets: ["CanDiskPrivilegedHelper"])
    ],
    targets: [
        .target(
            name: "CanDiskCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "CanDisk",
            dependencies: ["CanDiskCore"],
            path: "Sources/CanDisk",
            exclude: ["PrivilegedHelper"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .linkedFramework("DiskArbitration"),
                .linkedFramework("IOKit"),
                .linkedFramework("Quartz"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "CanDiskPrivilegedHelper",
            dependencies: ["CanDiskCore"],
            path: "Sources/CanDisk/PrivilegedHelper",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
