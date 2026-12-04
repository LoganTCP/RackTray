// swift-tools-version: 6.0
import Foundation
import PackageDescription

let cltTestingPluginPath = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
let testSwiftSettings: [SwiftSetting] = FileManager.default.fileExists(atPath: cltTestingPluginPath)
    ? [.unsafeFlags(["-plugin-path", cltTestingPluginPath])]
    : []

let package = Package(
    name: "Proxmon",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "ProxmonCore",
            targets: ["ProxmonCore"]
        ),
        .executable(
            name: "Proxmon",
            targets: ["Proxmon"]
        )
    ],
    targets: [
        .target(
            name: "ProxmonCore",
            path: "Sources/ProxmonCore"
        ),
        .executableTarget(
            name: "Proxmon",
            dependencies: ["ProxmonCore"],
            path: "Sources/Proxmon"
        ),
        .testTarget(
            name: "ProxmonTests",
            dependencies: ["ProxmonCore"],
            path: "Tests/ProxmonTests",
            swiftSettings: testSwiftSettings
        )
    ]
)
