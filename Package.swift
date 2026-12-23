// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

let package = Package(
    name: "Swift-Graph-Graphics",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "GraphGraphicsCore", targets: ["GraphGraphicsCore"]),
        .library(name: "GraphGraphicsPDF", targets: ["GraphGraphicsPDF"]),
        .library(name: "GraphGraphicsSwiftUI", targets: ["GraphGraphicsSwiftUI"]),
    ],
    targets: [
        // Portable: validation, tree layouts, interaction and SVG.
        .target(name: "GraphGraphicsCore"),
        // Apple platforms: Core Text measurement, Core Graphics drawing and PDF. Empty elsewhere.
        .target(name: "GraphGraphicsPDF", dependencies: ["GraphGraphicsCore"]),
        .target(name: "GraphGraphicsSwiftUI", dependencies: ["GraphGraphicsCore", "GraphGraphicsPDF"]),
        .testTarget(name: "GraphGraphicsTests", dependencies: ["GraphGraphicsCore"]),
        .testTarget(name: "GraphGraphicsAppleTests", dependencies: ["GraphGraphicsCore", "GraphGraphicsPDF", "GraphGraphicsSwiftUI"]),
    ],
    swiftLanguageModes: [.v6]
)
