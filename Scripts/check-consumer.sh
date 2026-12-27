#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Builds an empty package that depends on the committed state of this one, as an app would, and runs it.
#   Scripts/check-consumer.sh            without traits: every layout of Documentation/LayoutMatrix.md, trees, a prepared graph and SVG, no dependency at all
#   Scripts/check-consumer.sh graphviz   with the trait Graphviz, on macOS: also control flows placed by dot, and all scenes in PDF and SwiftUI
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mode=${1:-plain}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/Sources/consumer"
revision=$(git -C "$root" rev-parse HEAD)
traits='' provider=''
if [ "$mode" = graphviz ]; then traits=', traits: ["Graphviz"]'; for product in Graphviz PDF SwiftUI; do provider+=", .product(name: \"GraphGraphics$product\", package: \"$(basename "$root")\")"; done; fi

cat > "$work/Package.swift" <<SWIFT
// swift-tools-version: 6.4
import PackageDescription
let package = Package(name: "consumer", platforms: [.macOS(.v15)],
    dependencies: [.package(url: "file://$root", revision: "$revision"$traits)],
    targets: [.executableTarget(name: "consumer", dependencies: [
        .product(name: "GraphGraphicsCore", package: "$(basename "$root")")$provider,
    ])])
SWIFT

cat > "$work/Sources/consumer/main.swift" <<'SWIFT'
import Foundation
import GraphGraphicsCore
#if GRAPHVIZ
import GraphGraphicsGraphviz
import GraphGraphicsPDF
import GraphGraphicsSwiftUI
import SwiftUI
#endif

let examples = URL(fileURLWithPath: CommandLine.arguments[1])
func read<Value: Decodable>(_ type: Value.Type, _ name: String) throws -> Value {
    try JSONDecoder().decode(type, from: Data(contentsOf: examples.appendingPathComponent(name)))
}
@MainActor func check(_ name: String, _ scene: GraphScene, nodes: Int? = nil) throws {
    let svg = SVGExporter().svg(scene)
    precondition(scene.nodes.count == nodes ?? scene.nodes.count && !scene.nodes.isEmpty && scene.diagnostics.isEmpty && svg.hasPrefix("<svg"), name)
    var outputs = "\(svg.utf8.count) bytes of SVG"
#if GRAPHVIZ
    let pdf = try GraphRenderer(scene).pdf(), view = ImageRenderer(content: GraphSceneView(scene: scene)).cgImage
    precondition(pdf.starts(with: Data("%PDF".utf8)) && view != nil, name)
    outputs += ", \(pdf.count) bytes of PDF, \(view!.width) × \(view!.height) pixels in SwiftUI"
#endif
    print("\(name): \(scene.nodes.count) nodes, \(scene.edges.count) edges, \(outputs)")
}
@MainActor func place<Layout: GraphLayoutProvider>(_ name: String, _ layout: Layout) throws where Layout.Input: Decodable {
    try check(name, layout.layout(read(Layout.Input.self, name + ".json")))
}

let tree = try read([TreeItem].self, "tree.json")
let layouts: [any GraphLayoutProvider<[TreeItem]>] = [IndentedTreeLayout(), TidyTreeLayout(), RadialTreeLayout(), MindMapLayout()]
for layout in layouts { try check(layout.identity.name, layout.layout(tree), nodes: tree.count) }
let network = try read(GraphScene.self, "prepared-directed-network.json")
try check("prepared network", network, nodes: network.nodes.count)
try place("tournament-bracket", TournamentBracketLayout())
try place("structured-data", StructuredDataLayout())
try place("cause-effect", CauseEffectLayout())
try place("containment", ContainmentLayout())
try place("process-cycle", ProcessCycleLayout())
try place("organization-chart", OrganizationChartLayout())
try place("family-tree", FamilyTreeLayout())
try place("ring-network", RingNetworkLayout())
try place("bipartite-network", BipartiteNetworkLayout())
try place("bundled-network", BundledNetworkLayout())
try place("causal-loop", CausalLoopLayout())
try place("decision-tree", DecisionTreeLayout())
try place("fault-tree", FaultTreeLayout())
try place("bow-tie", BowTieLayout())
try place("entity-relationship", TableGraphLayout())
try place("data-lineage", TableGraphLayout())
#if GRAPHVIZ
for name in ["grouped-control-flow", "grouped-flowchart"] {
    let flow = try read(MeasuredGraph.self, name + ".json")
    try check(name, GraphvizGraphLayout().layout(flow), nodes: flow.nodes.count)
}
#endif
SWIFT

cd "$work"
flags=()
if [ "$mode" = graphviz ]; then flags=(-Xswiftc -DGRAPHVIZ); fi
swift build ${flags[@]+"${flags[@]}"} ${CONSUMER_FLAGS:-}
swift run --skip-build ${flags[@]+"${flags[@]}"} ${CONSUMER_FLAGS:-} consumer "$root/Examples"
echo "Resolved packages:"
grep -E '"(location|version|revision)"' Package.resolved
if [ "$mode" = plain ] && [ "$(grep -c '"location"' Package.resolved)" != 1 ]; then
    echo "The package without traits must not have dependencies" >&2
    exit 1
fi
