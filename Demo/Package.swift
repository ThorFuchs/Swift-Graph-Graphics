// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// The example app and the gallery, apart from the package that others depend on.
let package = Package(
    name: "Demo",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [.package(name: "Swift-Graph-Graphics", path: "..", traits: ["Graphviz"])],
    targets: [
        .executableTarget(name: "graph-example", dependencies: [
            .product(name: "GraphGraphicsGraphviz", package: "Swift-Graph-Graphics"),
            .product(name: "GraphGraphicsPDF", package: "Swift-Graph-Graphics"),
            .product(name: "GraphGraphicsSwiftUI", package: "Swift-Graph-Graphics"),
        ]),
        .executableTarget(name: "graph-gallery", dependencies: [
            .product(name: "GraphGraphicsGraphviz", package: "Swift-Graph-Graphics"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
