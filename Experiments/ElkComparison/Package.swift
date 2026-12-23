// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// An experiment, not a product: nothing in the distributable package depends on it.
// ElkSwift is EPL-2.0 and pinned to the revision that was measured (its tag 1.0.2).
let package = Package(
    name: "ElkComparison",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        .package(path: "../.."),
        .package(path: "../../Integrations/Graphviz"),
        .package(url: "https://github.com/lukilabs/elk-swift.git", revision: "32f8042e3509a4819f00ff9cd46e829ec2b26da0"),
    ],
    targets: [
        .target(name: "ElkGraphLayout", dependencies: [
            .product(name: "GraphGraphicsCore", package: "Swift-Graph-Graphics"),
            .product(name: "ElkSwift", package: "elk-swift"),
        ]),
        .executableTarget(name: "elk-comparison", dependencies: [
            "ElkGraphLayout",
            .product(name: "GraphGraphicsGraphviz", package: "Graphviz"),
        ]),
        .testTarget(name: "ElkGraphLayoutTests", dependencies: ["ElkGraphLayout"]),
    ],
    swiftLanguageModes: [.v6]
)
