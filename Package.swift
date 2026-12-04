// swift-tools-version: 6.0
import Foundation
import PackageDescription

let cltTestingPluginPath = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
let testSwiftSettings: [SwiftSetting] = FileManager.default.fileExists(atPath: cltTestingPluginPath)
    ? [.unsafeFlags(["-plugin-path", cltTestingPluginPath])]
    : []

let package = Package(
    name: "RackTray",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "RackTrayCore",
            targets: ["RackTrayCore"]
        ),
        .executable(
            name: "RackTray",
            targets: ["RackTray"]
        )
    ],
    targets: [
        .target(
            name: "RackTrayCore",
            path: "Sources/RackTrayCore"
        ),
        .executableTarget(
            name: "RackTray",
            dependencies: ["RackTrayCore"],
            path: "Sources/RackTray"
        ),
        .testTarget(
            name: "RackTrayTests",
            dependencies: ["RackTrayCore"],
            path: "Tests/RackTrayTests",
            swiftSettings: testSwiftSettings
        )
    ]
)
