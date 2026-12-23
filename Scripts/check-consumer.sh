#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Builds an empty package that depends on the committed state of this one, as an app would, and runs it.
#   Scripts/check-consumer.sh            without traits: trees, a prepared graph and SVG, no dependency at all
#   Scripts/check-consumer.sh graphviz   with the trait Graphviz, on macOS: also a control flow placed by dot
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mode=${1:-plain}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/Sources/consumer"
revision=$(git -C "$root" rev-parse HEAD)
traits='' provider=''
if [ "$mode" = graphviz ]; then traits=', traits: ["Graphviz"]' provider=", .product(name: \"GraphGraphicsGraphviz\", package: \"$(basename "$root")\")"; fi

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
#endif

let examples = URL(fileURLWithPath: CommandLine.arguments[1])
func read<Value: Decodable>(_ type: Value.Type, _ name: String) throws -> Value {
    try JSONDecoder().decode(type, from: Data(contentsOf: examples.appendingPathComponent(name)))
}
func check(_ name: String, _ scene: GraphScene, nodes: Int) {
    let svg = SVGExporter().svg(scene)
    precondition(scene.nodes.count == nodes && scene.diagnostics.isEmpty && svg.hasPrefix("<svg"), name)
    print("\(name): \(scene.nodes.count) nodes, \(scene.edges.count) edges, \(svg.utf8.count) bytes of SVG")
}

let tree = try read([TreeItem].self, "tree.json")
let layouts: [any GraphLayoutProvider<[TreeItem]>] = [IndentedTreeLayout(), TidyTreeLayout(), RadialTreeLayout(), MindMapLayout()]
for layout in layouts { check(layout.identity.name, try layout.layout(tree), nodes: tree.count) }
let network = try read(GraphScene.self, "prepared-directed-network.json")
check("prepared network", network, nodes: network.nodes.count)
#if GRAPHVIZ
let flow = try read(MeasuredGraph.self, "grouped-control-flow.json")
check("control flow", try GraphvizGraphLayout().layout(flow), nodes: flow.nodes.count)
#endif
SWIFT

cd "$work"
flags=()
if [ "$mode" = graphviz ]; then flags=(-Xswiftc -DGRAPHVIZ); fi
swift build ${flags[@]+"${flags[@]}"} ${CONSUMER_FLAGS:-}
swift run --skip-build ${flags[@]+"${flags[@]}"} ${CONSUMER_FLAGS:-} consumer "$root/Examples"
echo "Resolved packages:"
grep '"location"' Package.resolved
if [ "$mode" = plain ] && [ "$(grep -c '"location"' Package.resolved)" != 1 ]; then
    echo "The package without traits must not have dependencies" >&2
    exit 1
fi
