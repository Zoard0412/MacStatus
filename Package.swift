// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "MacStatus",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "CSensors",
            path: "Sources/CSensors",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]
        ),
        .executableTarget(
            name: "MacStatus",
            dependencies: ["CSensors"],
            path: "Sources/MacStatus",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SystemConfiguration"),
            ]
        ),
    ]
)
