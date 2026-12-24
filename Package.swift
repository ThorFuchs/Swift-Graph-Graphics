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
        .library(name: "GraphGraphicsVectorKit", targets: ["GraphGraphicsVectorKit"]),
        .library(name: "GraphGraphicsGraphviz", targets: ["GraphGraphicsGraphviz"]),
    ],
    traits: [
        .trait(name: "VectorKit", description: "PDF and PNG from the exported SVG with Swift-VectorKit, on Apple platforms."),
        .trait(name: "Graphviz", description: "Automatic layout of graphs with Swift-GraphViz, on Apple platforms."),
        .default(enabledTraits: []),
    ],
    dependencies: [
        // Each is resolved only with its trait. The other products have no dependencies.
        .package(url: "https://github.com/ThorFuchs/Swift-VectorKit.git", from: "0.4.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-GraphViz.git", from: "0.3.0"),
    ],
    targets: [
        // Portable: validation, tree layouts, interaction and SVG.
        .target(name: "GraphGraphicsCore"),
        // Apple platforms: Core Text measurement, Core Graphics drawing and PDF. Empty elsewhere.
        .target(name: "GraphGraphicsPDF", dependencies: ["GraphGraphicsCore"]),
        .target(name: "GraphGraphicsSwiftUI", dependencies: ["GraphGraphicsCore", "GraphGraphicsPDF"]),
        // Empty without the trait.
        .target(name: "GraphGraphicsVectorKit", dependencies: [
            "GraphGraphicsCore",
            .product(name: "VectorKit", package: "Swift-VectorKit", condition: .when(traits: ["VectorKit"])),
        ]),
        // Empty without the trait.
        .target(name: "GraphGraphicsGraphviz", dependencies: [
            "GraphGraphicsCore",
            .product(name: "GraphViz", package: "Swift-GraphViz", condition: .when(traits: ["Graphviz"])),
        ]),
        .testTarget(name: "GraphGraphicsTests", dependencies: ["GraphGraphicsCore"]),
        .testTarget(name: "GraphGraphicsAppleTests", dependencies: ["GraphGraphicsCore", "GraphGraphicsPDF", "GraphGraphicsSwiftUI", "GraphGraphicsVectorKit"]),
        .testTarget(name: "GraphGraphicsGraphvizTests", dependencies: ["GraphGraphicsGraphviz"]),
    ],
    swiftLanguageModes: [.v6]
)
