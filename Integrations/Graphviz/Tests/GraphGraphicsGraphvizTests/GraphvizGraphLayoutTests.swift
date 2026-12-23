// SPDX-License-Identifier: Apache-2.0
import Foundation
import GraphGraphicsCore
import GraphGraphicsGraphviz
import GraphViz
import Testing

private func example(_ name: String) throws -> MeasuredGraph {
    let root = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    return try JSONDecoder().decode(MeasuredGraph.self, from: Data(contentsOf: root.appendingPathComponent("Examples/\(name).json")))
}

/// Everything a layout must return unchanged.
private func expectSameTopology(_ scene: GraphScene, _ graph: MeasuredGraph) {
    #expect(scene.nodes.map(\.value) == graph.nodes)
    #expect(Set(scene.groups.map { [$0.id, $0.parent] }) == Set(graph.groups.map { [$0.id, $0.parent] }))
    #expect(scene.edges.map(\.id) == graph.edges.map(\.id))
    #expect(scene.edges.map(\.source) == graph.edges.map(\.source) && scene.edges.map(\.target) == graph.edges.map(\.target))
    #expect(scene.edges.map(\.arrows) == graph.edges.map(\.arrows))
    #expect(scene.edges.map(\.label?.text) == graph.edges.map { $0.isConstraint ? nil : $0.label?.text })
}

/// Where an edge visibly starts or ends.
private func tip(_ edge: GraphScene.Edge?, start: Bool) throws -> GraphPoint {
    let section = try #require(start ? edge?.sections.first : edge?.sections.last)
    return start ? section.startTip ?? section.start : section.endTip ?? section.end
}

private func distanceToBorder(_ point: GraphPoint, _ frame: GraphRect) -> Double {
    let dx = max(frame.x - point.x, point.x - frame.maxX), dy = max(frame.y - point.y, point.y - frame.maxY)
    return dx <= 0 && dy <= 0 ? min(-dx, -dy) : hypot(max(dx, 0), max(dy, 0))
}

@Suite struct GraphvizGraphLayoutTests {
    @Test(arguments: GraphvizGraphLayout.Engine.allCases) func controlFlowKeepsItsTopology(engine: GraphvizGraphLayout.Engine) throws {
        let graph = try example("control-flow")
        let plain = engine == .dot ? graph : try MeasuredGraph(name: graph.name, nodes: graph.nodes, edges: graph.edges)
        let provider = GraphvizGraphLayout(engine)
        let scene = try provider.layout(plain)
        expectSameTopology(scene, plain)
        #expect(scene.diagnostics.isEmpty, "\(scene.diagnostics)")
        #expect(scene.edges[1].sections != scene.edges[2].sections)
        let frames = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame) })
        for edge in scene.edges {
            let source = try #require(edge.source.nodeID.flatMap { frames[$0] }), target = try #require(edge.target.nodeID.flatMap { frames[$0] })
            let start = try tip(edge, start: true), end = try tip(edge, start: false)
            #expect(distanceToBorder(start, source) < 1.5, "\(engine) \(edge.id)")
            #expect(distanceToBorder(end, target) < 1.5, "\(engine) \(edge.id)")
            #expect(edge.sections.last?.endTip != nil && edge.sections.first?.startTip == nil)
        }
        #expect(try provider.layout(plain) == scene, "repeated layouts are identical")
    }

    @Test func groupsPortsLabelsAndConstraints() throws {
        let graph = try example("grouped-control-flow")
        let scene = try GraphvizGraphLayout().layout(graph)
        expectSameTopology(scene, graph)
        #expect(scene.diagnostics.isEmpty, "\(scene.diagnostics)")
        let frames = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame) })
        let groups = Dictionary(uniqueKeysWithValues: scene.groups.map { ($0.id, $0) })
        let edges = Dictionary(uniqueKeysWithValues: scene.edges.map { ($0.id, $0) })
        for node in scene.nodes {
            for (id, group) in groups {
                let isInside = node.value.group == id || node.value.group.flatMap { groups[$0]?.parent } == id
                #expect(isInside == group.frame.intersects(node.frame), "\(node.id) and \(id)")
            }
        }
        // Ports are hit exactly, after Graphviz's rounding to whole points.
        let parse = try #require(scene.nodes.first { $0.id == "parse" })
        for (edge, port, start) in [("read", "in", false), ("valid", "ok", true), ("invalid", "error", true)] as [(EdgeID, PortID, Bool)] {
            let anchor = try #require(parse.value.ports.first { $0.id == port }).anchor(in: parse.frame)
            let end = try tip(edges[edge], start: start)
            #expect(abs(end.x - anchor.x) < 1e-9 && abs(end.y - anchor.y) < 1e-9)
        }
        // The edge ends at the group, not at a node inside.
        let checks = try #require(groups["checks"]), atGroup = try tip(edges["valid"], start: false)
        #expect(distanceToBorder(atGroup, checks.frame) < 1.5)
        #expect(edges["order"]?.isConstraint == true && edges["order"]?.sections.isEmpty == true)
        #expect(edges["s2"]?.sections.first?.startTip != nil && edges["s3"]?.sections.last?.endTip == nil)
        // Labels cover neither nodes nor each other.
        let labels = scene.edges.compactMap(\.label?.frame)
        #expect(labels.count == 4)
        for (index, label) in labels.enumerated() {
            #expect(!frames.values.contains { $0.intersects(label, tolerance: 1) })
            #expect(!labels.dropFirst(index + 1).contains { $0.intersects(label, tolerance: 1) })
        }
        for group in scene.groups { #expect(group.label.map { group.frame.insetBy(-1).contains($0.frame.center) } == true) }
    }

    @Test(arguments: GraphDirection.allCases) func directionsAndPorts(direction: GraphDirection) throws {
        // Fractional sizes and ports everywhere, corners and neighbors included.
        let sides: [(GraphSide, Double)] = [(.top, 0), (.top, 40.3), (.top, 41.1), (.top, 90.4), (.right, 0), (.right, 20.7), (.right, 50.9), (.bottom, 33.3), (.left, 50.9), (.left, 12)]
        let ports = sides.enumerated().map { GraphPort(id: .init("p\($0)"), side: $1.0, offset: $1.1) }
        let hub = try MeasuredNode(id: "hub", label: "Hub", width: 90.4, height: 50.9, ports: ports)
        let others = try (0..<ports.count).map { try MeasuredNode(id: .init("n\($0)"), label: "", width: 30, height: 20) }
        let edges = ports.enumerated().map { index, port in
            let node = GraphEndpoint.node(.init("n\(index)")), end = GraphEndpoint.node("hub", port: port.id)
            return MeasuredEdge(id: .init("e\(index)"), source: index.isMultiple(of: 2) ? end : node, target: index.isMultiple(of: 2) ? node : end)
        }
        let scene = try GraphvizGraphLayout().layout(MeasuredGraph(direction: direction, nodes: [hub] + others, edges: edges))
        #expect(scene.diagnostics.isEmpty, "\(scene.diagnostics)")
        for (index, port) in ports.enumerated() {
            let anchor = port.anchor(in: scene.nodes[0].frame)
            let end = try tip(scene.edges[index], start: index.isMultiple(of: 2))
            #expect(abs(end.x - anchor.x) < 1e-9 && abs(end.y - anchor.y) < 1e-9, "\(port)")
        }
    }

    @Test func dotFollowsTheDirection() throws {
        let nodes = try ["a", "b"].map { try MeasuredNode(id: .init($0), label: $0, width: 40, height: 20) }
        for direction in GraphDirection.allCases {
            let scene = try GraphvizGraphLayout(layerSpacing: 50).layout(MeasuredGraph(direction: direction, nodes: nodes, edges: [.init(id: "e", source: .node("a"), target: .node("b"))]))
            let a = scene.nodes[0].frame, b = scene.nodes[1].frame
            let gap = switch direction { case .down: b.y - a.maxY; case .up: a.y - b.maxY; case .right: b.x - a.maxX; case .left: a.x - b.maxX }
            #expect(abs(gap - 50) < 0.5, "\(direction)")
        }
    }

    @Test(arguments: [GraphvizGraphLayout.Engine.dot, .fdp]) func groupEndpoints(engine: GraphvizGraphLayout.Engine) throws {
        func node(_ id: String, _ group: GroupID?) throws -> MeasuredNode { try .init(id: .init(id), label: id, width: 60, height: 30, group: group) }
        let graph = try MeasuredGraph(
            nodes: [node("a", "g"), node("b", "inner"), node("c", "h"), node("d", nil)],
            groups: [.init(id: "g"), .init(id: "inner", parent: "g"), .init(id: "h"), .init(id: "empty")],
            edges: [.init(id: "groups", source: .group("g"), target: .group("h")),
                    .init(id: "toNode", source: .group("inner"), target: .node("d")),
                    .init(id: "toEmpty", source: .node("d"), target: .group("empty")),
                    .init(id: "own", source: .group("g"), target: .node("b")),
                    .init(id: "loop", source: .group("h"), target: .group("h"))])
        let scene = try GraphvizGraphLayout(engine).layout(graph)
        expectSameTopology(scene, graph)
        #expect(scene.nodes.count == 4, "the placeholder of the empty group isn't a node")
        let frames = Dictionary(uniqueKeysWithValues: scene.groups.map { (GraphElementID.group($0.id), $0.frame) } + scene.nodes.map { (.node($0.id), $0.frame) })
        for edge in scene.edges.prefix(3) {
            let source = try #require(frames[edge.source.element]), target = try #require(frames[edge.target.element])
            let start = try tip(edge, start: true), end = try tip(edge, start: false)
            #expect(distanceToBorder(start, source) < 1.5, "\(edge.id)")
            #expect(distanceToBorder(end, target) < 1.5, "\(edge.id)")
        }
        #expect(scene.diagnostics.map(\.code) == [.missingRoute, .missingRoute] && scene.diagnostics.map(\.element) == ["edge own", "edge loop"], "\(scene.diagnostics)")
    }

    @Test func enginesRejectWhatTheyCantHonor() throws {
        let grouped = try example("grouped-control-flow")
        for engine in [GraphvizGraphLayout.Engine.neato, .sfdp, .twopi, .circo] {
            #expect(throws: GraphIssue.unsupported(.groups, provider: "graphviz.\(engine.rawValue)", element: .group("service"))) {
                _ = try GraphvizGraphLayout(engine).layout(grouped)
            }
        }
        #expect(throws: GraphIssue.unsupported(.constraints, provider: "graphviz.fdp", element: .edge("order"))) {
            _ = try GraphvizGraphLayout(.fdp).layout(grouped)
        }
    }

    @Test func callerTextNeverReachesGraphviz() throws {
        let hostile = "\"]; x [URL=\"file:///etc/passwd\"] /* \\N <TABLE> größe 描画"
        let nodes = try [hostile, "n1", "node", "cluster_0"].map { try MeasuredNode(id: .init($0), label: hostile, width: 40, height: 20, group: .init(hostile)) }
        let graph = try MeasuredGraph(name: hostile, nodes: nodes, groups: [.init(id: .init(hostile), label: .init(hostile, width: 50, height: 12))],
                                      edges: [.init(id: .init(hostile), source: .node(.init(hostile)), target: .node("n1"), label: .init(hostile, width: 30, height: 12))])
        let source = try GraphvizGraphLayout().source(for: graph)
        #expect(source.allSatisfy(\.isASCII) && !source.contains("URL") && !source.contains("cluster_1"))
        let scene = try GraphvizGraphLayout().layout(graph)
        expectSameTopology(scene, graph)
        #expect(scene.groups[0].label?.text == hostile)
    }

    @Test func emptyAndSingle() throws {
        #expect(try GraphvizGraphLayout().layout(MeasuredGraph(nodes: [])).nodes.isEmpty)
        for engine in GraphvizGraphLayout.Engine.allCases {
            let scene = try GraphvizGraphLayout(engine).layout(MeasuredGraph(nodes: [.init(id: "a", label: "a", width: 33.3, height: 21.7)]))
            #expect(scene.nodes[0].frame.width == 33.3)
        }
    }

    @Test func sessionUsesTheProvider() async throws {
        let session = GraphLayoutSession<GraphvizGraphLayout>()
        let graph = try example("grouped-control-flow")
        let first = try await session.scene(for: graph, using: .init()), second = try await session.scene(for: graph, using: .init())
        #expect(first != nil && first == second)
        #expect(await session.layoutCount == 1)
        _ = try await session.scene(for: graph, using: .init(nodeSpacing: 40))
        #expect(await session.layoutCount == 2)
    }
}
