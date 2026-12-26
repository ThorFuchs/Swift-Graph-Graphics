// SPDX-License-Identifier: Apache-2.0
// Draws every supported profile, or measures placement times:
//   swift run graph-gallery images <folder>
//   swift run -c release graph-gallery measure
import Foundation
import GraphGraphicsCore
import GraphGraphicsGraphviz

let examples = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }.appendingPathComponent("Examples")

func read<Value: Decodable>(_ type: Value.Type, _ name: String) throws -> Value {
    try JSONDecoder().decode(type, from: Data(contentsOf: examples.appendingPathComponent(name + ".json")))
}

func images(in folder: URL) throws {
    let tree = try read([TreeItem].self, "tree")
    let flow = try read(MeasuredGraph.self, "control-flow"), grouped = try read(MeasuredGraph.self, "grouped-control-flow")
    let network = try MeasuredGraph(name: flow.name, nodes: flow.nodes, edges: flow.edges)
    var scenes: [(String, GraphScene)] = [
        ("prepared-directed-network", try read(GraphScene.self, "prepared-directed-network")),
        ("indented-tree", try IndentedTreeLayout().layout(tree)),
        ("tidy-tree", try TidyTreeLayout().layout(tree)),
        ("tidy-tree-compact", try TidyTreeLayout(direction: .right, levels: .compact).layout(tree)),
        ("radial-node-tree", try RadialTreeLayout().layout(tree)),
        ("mindmap", try MindMapLayout().layout(tree)),
        ("work-breakdown", try WorkBreakdownLayout().layout(read([TreeItem].self, "work-breakdown"))),
        ("cause-effect", try CauseEffectLayout().layout(read([TreeItem].self, "cause-effect"))),
        ("containment", try ContainmentLayout().layout(read([TreeItem].self, "containment"))),
        ("structured-data", try StructuredDataLayout().layout(read([DataPart].self, "structured-data"))),
        ("tournament-bracket", try TournamentBracketLayout().layout(read([TournamentMatch].self, "tournament-bracket"))),
        ("organization-chart", try OrganizationChartLayout().layout(read(OrganizationChart.self, "organization-chart"))),
        ("organization-chart-stacked", try OrganizationChartLayout(stacksTeams: true).layout(read(OrganizationChart.self, "organization-chart"))),
        ("family-tree", try FamilyTreeLayout().layout(read(FamilyTree.self, "family-tree"))),
        ("process-cycle", try ProcessCycleLayout().layout(read(MeasuredGraph.self, "process-cycle"))),
        ("line-styles", try RankedNetworkLayout().layout(read(RankedGraph.self, "line-styles"))),
        ("circular-network", try CircularNetworkLayout().layout(read(MeasuredGraph.self, "circular-network"))),
        ("force-network", try ForceNetworkLayout().layout(read(MeasuredGraph.self, "force-network"))),
        ("clustered-network", try ClusteredNetworkLayout().layout(read(MeasuredGraph.self, "clustered-network"))),
        ("network-topology", try ClusteredNetworkLayout().layout(read(MeasuredGraph.self, "network-topology"))),
        ("radial-network", try RadialNetworkLayout().layout(read(RootedGraph.self, "radial-network"))),
        ("rank-constrained-network", try RankedNetworkLayout().layout(read(RankedGraph.self, "rank-constrained-network"))),
        ("valued-network", try ForceNetworkLayout().layout(read(MeasuredGraph.self, "valued-network"))),
        ("ring-network", try RingNetworkLayout().layout(read(RingNetwork.self, "ring-network"))
            .withLegend(read([GraphLegendEntry].self, "network-legend"))),
        ("bipartite-network", try BipartiteNetworkLayout().layout(read(BipartiteGraph.self, "bipartite-network"))),
        ("concept-map", try ForceNetworkLayout().layout(read(MeasuredGraph.self, "concept-map"))),
        ("neural-network", try RankedNetworkLayout(rankGap: 90, nodeGap: 14, line: .straight).layout(read(RankedGraph.self, "neural-network"))),
        ("bundled-network", try BundledNetworkLayout().layout(read(MeasuredGraph.self, "bundled-network"))),
        ("causal-loop", try CausalLoopLayout().layout(read(CausalGraph.self, "causal-loop"))),
        ("decision-tree", try DecisionTreeLayout().layout(read([DecisionPoint].self, "decision-tree"))),
        ("fault-tree", try FaultTreeLayout().layout(read([FaultEvent].self, "fault-tree"))),
        ("bow-tie", try BowTieLayout().layout(read(BowTie.self, "bow-tie"))),
        ("entity-relationship", try TableGraphLayout().layout(read(TableGraph.self, "entity-relationship"))),
        ("data-lineage", try TableGraphLayout().layout(read(TableGraph.self, "data-lineage"))),
        ("process-chain", try ProcessChainLayout(stepsPerRow: 4).layout(read(MeasuredGraph.self, "process-chain"))),
        ("shaped-control-flow", try RankedNetworkLayout().layout(read(RankedGraph.self, "shaped-control-flow"))),
        ("swimlane", try SwimlaneLayout().layout(read(MeasuredGraph.self, "swimlane"))),
        ("control-flow", try GraphvizGraphLayout().layout(flow)),
        ("control-flow-groups", try GraphvizGraphLayout().layout(grouped)),
        ("grouped-flowchart", try GraphvizGraphLayout().layout(read(MeasuredGraph.self, "grouped-flowchart"))),
    ]
    for engine in GraphvizGraphLayout.Engine.allCases where engine != .dot {
        scenes.append(("network-\(engine.rawValue)", try GraphvizGraphLayout(engine).layout(network)))
    }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (name, scene) in scenes {
        for (suffix, colors) in [("", GraphStyle.light), ("-dark", .dark)] {
            var style = colors
            // Rows of a card read like a table.
            if ["structured-data", "tournament-bracket"].contains(name) { style.nodeAlignment = .leading }
            if ["entity-relationship", "data-lineage"].contains(name) { (style.nodeAlignment, style.nodeBorderWidth) = (.leading, 0) }
            let svg = SVGExporter(style: style, title: name).svg(scene)
            try Data(svg.utf8).write(to: folder.appendingPathComponent("\(name)\(suffix).svg"))
        }
        print("\(name): \(scene.nodes.count) nodes, \(scene.edges.count) edges, \(Int(scene.width)) × \(Int(scene.height)) pt",
              scene.diagnostics.map { "\($0.code.rawValue) \($0.element ?? ""): \($0.message)" }.joined(separator: "; "))
    }
}

/// A repeatable tree with `count` nodes and one to four children for each inner node.
func tree(_ count: Int) throws -> [TreeItem] {
    try (0..<count).map { index in
        .init(try .init(id: .init("n\(index)"), label: "", width: Double(60 + index * 37 % 90), height: Double(20 + index * 13 % 20)),
              parent: index == 0 ? nil : .init("n\((index - 1) / (1 + index % 4 + 1))"))
    }
}

/// Median and 95th percentile in milliseconds, after three runs to warm up.
func time(_ name: String, _ count: Int, samples: Int = 30, _ body: () throws -> Void) rethrows {
    var times: [Double] = []
    for index in 0..<(samples + 3) {
        let duration = try ContinuousClock().measure(body)
        if index >= 3 { times.append(Double(duration.components.attoseconds) / 1e15 + Double(duration.components.seconds) * 1e3) }
    }
    times.sort()
    let p95 = times[min(times.count - 1, Int((Double(times.count) * 0.95).rounded(.up)) - 1)]
    print("\(name),\(count),\(samples),\(String(format: "%.3f,%.3f", times[times.count / 2], p95))")
}

func measure() throws {
    print("layout,nodes,samples,median ms,p95 ms")
    for count in [50, 500, 5_000] {
        let items = try tree(count)
        try time("indented", count) { _ = try IndentedTreeLayout().layout(items) }
        try time("tidy", count) { _ = try TidyTreeLayout().layout(items) }
        try time("radial", count) { _ = try RadialTreeLayout().layout(items) }
        try time("mindmap", count) { _ = try MindMapLayout().layout(items) }
        let scene = try TidyTreeLayout().layout(items)
        time("svg export", count) { _ = SVGExporter().svg(scene) }
    }
    for count in [50, 200, 1_000] {
        let nodes = try tree(count).map(\.node)
        let edges = (1..<count).flatMap { index in
            [MeasuredEdge(id: .init("a\(index)"), source: .node(nodes[index / 3].id), target: .node(nodes[index].id))]
                + (index % 3 == 0 ? [MeasuredEdge(id: .init("b\(index)"), source: .node(nodes[index].id), target: .node(nodes[index * 7 % count].id))] : [])
        }
        let network = try MeasuredGraph(nodes: nodes, edges: edges)
        try time("force", count, samples: 5) { _ = try ForceNetworkLayout().layout(network) }
        try time("circular", count, samples: 5) { _ = try CircularNetworkLayout().layout(network) }
        let lanes = try MeasuredGraph(nodes: nodes.enumerated().map { try .init(id: $1.id, label: "", width: $1.width, height: $1.height, group: .init("l\($0 % 5)")) },
                                      groups: (0..<5).map { .init(id: .init("l\($0)")) }, edges: edges)
        try time("swimlane", count, samples: 3) { _ = try SwimlaneLayout().layout(lanes) }
        // Long edges need a place on every rank they pass, so the largest network has too many of them.
        guard count < 1_000 else { continue }
        try time("ranked", count, samples: 5) {
            _ = try RankedNetworkLayout().layout(.init(network, ranks: (0...count / 12).map { row in nodes[(row * 12)..<min(count, row * 12 + 12)].map(\.id) }))
        }
    }
    let flow = try read(MeasuredGraph.self, "control-flow"), grouped = try read(MeasuredGraph.self, "grouped-control-flow")
    try time("dot control-flow", flow.nodes.count) { _ = try GraphvizGraphLayout().layout(flow) }
    try time("dot grouped-control-flow", grouped.nodes.count) { _ = try GraphvizGraphLayout().layout(grouped) }
}

switch CommandLine.arguments.dropFirst().first {
case "images" where CommandLine.arguments.count == 3: try images(in: URL(fileURLWithPath: CommandLine.arguments[2]))
case "measure": try measure()
default:
    print("usage: graph-gallery images <folder> | measure")
    exit(2)
}
