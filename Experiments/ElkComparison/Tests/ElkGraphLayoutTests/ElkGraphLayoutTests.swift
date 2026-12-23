// SPDX-License-Identifier: Apache-2.0
import ElkGraphLayout
import Foundation
import GraphGraphicsCore
import Testing

private func example(_ name: String) throws -> MeasuredGraph {
    let root = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    return try JSONDecoder().decode(MeasuredGraph.self, from: Data(contentsOf: root.appendingPathComponent("Examples/\(name).json")))
}

private func distanceToBorder(_ point: GraphPoint, _ frame: GraphRect) -> Double {
    let dx = max(frame.x - point.x, point.x - frame.maxX), dy = max(frame.y - point.y, point.y - frame.maxY)
    return dx <= 0 && dy <= 0 ? min(-dx, -dy) : hypot(max(dx, 0), max(dy, 0))
}

private func expectAttached(_ scene: GraphScene) throws {
    let frames = Dictionary(uniqueKeysWithValues: scene.nodes.map { (GraphElementID.node($0.id), $0.frame) } + scene.groups.map { (.group($0.id), $0.frame) })
    for edge in scene.edges where !edge.isConstraint {
        let first = try #require(edge.sections.first), last = try #require(edge.sections.last)
        let source = try #require(frames[edge.source.element]), target = try #require(frames[edge.target.element])
        #expect(distanceToBorder(first.start, source) < 1 && distanceToBorder(last.end, target) < 1, "\(edge.id)")
    }
}

@Suite struct ElkGraphLayoutTests {
    @Test func controlFlow() throws {
        let graph = try example("control-flow"), scene = try ElkGraphLayout().layout(graph)
        #expect(scene.nodes.map(\.value) == graph.nodes && scene.edges.map(\.id) == graph.edges.map(\.id))
        #expect(scene.edges[1].sections != scene.edges[2].sections)
        #expect(try ElkGraphLayout().layout(graph) == scene)
        try expectAttached(scene)
    }

    /// Routes inside groups come back relative to their container and are moved exactly once.
    @Test func nestedGroupsAndLabels() throws {
        let graph = try example("grouped-control-flow")
        #expect(throws: GraphIssue.unsupported(.ports, provider: "elk.layered", element: .edge("read"))) { _ = try ElkGraphLayout().layout(graph) }
        func plain(_ endpoint: GraphEndpoint) -> GraphEndpoint { if case .node(let id, _) = endpoint { .node(id) } else { endpoint } }
        let withoutPorts = try MeasuredGraph(
            direction: graph.direction, nodes: graph.nodes.map { try .init(id: $0.id, label: $0.label, width: $0.width, height: $0.height, group: $0.group) },
            groups: graph.groups,
            edges: graph.edges.map { .init(id: $0.id, source: plain($0.source), target: plain($0.target), arrows: $0.arrows, label: $0.label, isConstraint: $0.isConstraint) })
        let scene = try ElkGraphLayout().layout(withoutPorts)
        try expectAttached(scene)
        let groups = Dictionary(uniqueKeysWithValues: scene.groups.map { ($0.id, $0) })
        for node in scene.nodes {
            for (id, group) in groups {
                #expect((node.value.group == id || node.value.group.flatMap { groups[$0]?.parent } == id) == group.frame.intersects(node.frame))
            }
        }
        #expect(scene.edges.compactMap(\.label?.text) == ["DOT", "gültig", "error", "retry"])
        for label in scene.edges.compactMap(\.label?.frame) { #expect(!scene.nodes.contains { $0.frame.intersects(label) }) }
    }

    /// A newer revision that honors ports makes this fail. Then the capability can be declared.
    @Test func portsAreStillIgnored() throws {
        let nodes: [MeasuredNode] = try [.init(id: "a", label: "", width: 80, height: 40, ports: [.init(id: "p", side: .bottom, offset: 15)]),
                                         .init(id: "b", label: "", width: 80, height: 40, ports: [.init(id: "q", side: .top, offset: 60)])]
        let graph = try MeasuredGraph(nodes: nodes, edges: [.init(id: "e", source: .node("a", port: "p"), target: .node("b", port: "q"))])
        let scene = try ElkGraphLayout(triesPorts: true).layout(graph)
        let section = try #require(scene.edges[0].sections.first)
        #expect(section.start != nodes[0].ports[0].anchor(in: scene.nodes[0].frame))
    }

    @Test func timeoutIsAnError() throws {
        let nodes = try (0..<200).map { try MeasuredNode(id: .init("n\($0)"), label: "", width: 40, height: 20) }
        let edges = (1..<200).flatMap { index in [index / 2, index / 3, index / 5].enumerated().map { MeasuredEdge(id: .init("e\(index).\($0)"), source: .node(.init("n\($1)")), target: .node(.init("n\(index)"))) } }
        let graph = try MeasuredGraph(nodes: nodes, edges: edges)
        let start = ContinuousClock.now
        #expect(throws: GraphIssue.self) { _ = try ElkGraphLayout(timeout: 0.001).layout(graph) }
        print("stopped after \(ContinuousClock.now - start) with a timeout of 1 ms")
    }

    /// A newer request wins, but the running layout goes on until it ends or times out.
    @Test func sessionDropsObsoleteResults() async throws {
        let session = GraphLayoutSession<ElkGraphLayout>()
        let graph = try example("control-flow")
        async let old = session.scene(for: graph, using: .init(nodeSpacing: 10))
        await session.cancel()
        _ = try await old
        #expect(try await session.scene(for: graph, using: .init()) != nil)
    }
}
