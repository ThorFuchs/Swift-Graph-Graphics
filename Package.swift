// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

let package = Package(
    name: "Swift-Graph-Graphics",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "GraphGraphicsCore", targets: ["GraphGraphicsCore"]),
        .library(name: "GraphGraphicsSwiftUI", targets: ["GraphGraphicsSwiftUI"]),
    ],
    targets: [
        .target(name: "GraphGraphicsCore"),
        .target(name: "GraphGraphicsSwiftUI", dependencies: ["GraphGraphicsCore"]),
        .testTarget(name: "GraphGraphicsTests", dependencies: ["GraphGraphicsCore"]),
    ],
    swiftLanguageModes: [.v6]
)
