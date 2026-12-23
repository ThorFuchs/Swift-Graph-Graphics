// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Development harness. It needs sibling checkouts of Swift-Graph-Graphics and Swift-GraphViz, which
// downloads its bridge. The target moves into the root package once a version of Swift-GraphViz
// with `GraphvizEngine.layout` is published.
let package = Package(
    name: "GraphGraphicsGraphviz",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "GraphGraphicsGraphviz", targets: ["GraphGraphicsGraphviz"]),
    ],
    dependencies: [
        .package(path: "../.."),
        .package(path: "../../../Swift-GraphViz"),
    ],
    targets: [
        .target(name: "GraphGraphicsGraphviz", dependencies: [
            .product(name: "GraphGraphicsCore", package: "Swift-Graph-Graphics"),
            .product(name: "GraphViz", package: "Swift-GraphViz"),
        ]),
        .executableTarget(name: "graph-example", dependencies: [
            "GraphGraphicsGraphviz",
            .product(name: "GraphGraphicsPDF", package: "Swift-Graph-Graphics"),
            .product(name: "GraphGraphicsSwiftUI", package: "Swift-Graph-Graphics"),
        ]),
        .executableTarget(name: "graph-gallery", dependencies: ["GraphGraphicsGraphviz"]),
        .testTarget(name: "GraphGraphicsGraphvizTests", dependencies: ["GraphGraphicsGraphviz"]),
    ],
    swiftLanguageModes: [.v6]
)
