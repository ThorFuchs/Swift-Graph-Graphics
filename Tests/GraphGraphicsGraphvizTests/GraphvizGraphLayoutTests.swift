// SPDX-License-Identifier: Apache-2.0
#if Graphviz
import Foundation
@testable import GraphGraphicsCore
@testable import GraphGraphicsGraphviz
import GraphViz
import Testing

private func example(_ name: String) throws -> MeasuredGraph {
    let root = (0..<3).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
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

    /// Whether a line touches the box.
    private func passes(_ edge: GraphScene.Edge, _ box: GraphRect) -> Bool {
        edge.sections.contains { section in
            let points = section.flattened()
            return zip(points, points.dropFirst()).contains { box.crosses($0, $1) }
        }
    }

    @Test func flowchartWithGroupsAndOutlines() throws {
        let graph = try example("grouped-flowchart"), scene = try GraphvizGraphLayout().layout(graph)
        expectSameTopology(scene, graph)
        #expect(scene.diagnostics.isEmpty, "\(scene.diagnostics)")
        #expect(scene.edges.map(\.line) == graph.edges.map(\.line))
        for group in scene.groups {
            let title = try #require(group.label).frame
            #expect(!scene.edges.contains { passes($0, title) }, "a line runs through the title of \(group.id)")
            for node in scene.nodes where node.value.group == group.id { #expect(!node.frame.intersects(title) && group.frame.contains(node.frame.center)) }
        }
    }

    @Test(arguments: GraphvizGraphLayout.Engine.allCases, [GraphDirection.down, .right]) func linesEndAtTheOutline(engine: GraphvizGraphLayout.Engine, direction: GraphDirection) throws {
        let shapes = GraphNodeShape.allCases
        var nodes: [MeasuredNode] = [], edges: [MeasuredEdge] = []
        for index in 0..<12 {
            let width: Int = 60 + index * 17 % 80, height: Int = 30 + index * 11 % 50
            nodes.append(try MeasuredNode(id: NodeID("n\(index)"), label: "", width: Double(width), height: Double(height), shape: shapes[index % 8]))
        }
        for index in 0..<18 {
            let source: Int = index * 5 % 12, target: Int = (index * 7 + 3) % 12
            let arrows: GraphArrows = index % 3 == 0 ? .both : .forward
            edges.append(MeasuredEdge(id: EdgeID("e\(index)"), source: .node(NodeID("n\(source)")), target: .node(NodeID("n\(target)")), arrows: arrows))
        }
        let graph = try MeasuredGraph(direction: engine == .dot ? direction : .down, nodes: nodes, edges: edges), scene = try GraphvizGraphLayout(engine).layout(graph)
        for edge in scene.edges where !scene.diagnostics.contains(where: { $0.element == "edge \(edge.id)" }) {
            for (endpoint, start) in [(edge.source, true), (edge.target, false)] {
                let node = try #require(scene.nodes.first { $0.id == endpoint.nodeID }), point = try tip(edge, start: start), center = node.frame.center
                func moved(_ distance: Double) -> GraphPoint {
                    let length = max(1, hypot(center.x - point.x, center.y - point.y))
                    return .init(x: point.x + (center.x - point.x) / length * distance, y: point.y + (center.y - point.y) / length * distance)
                }
                #expect(node.outline.contains(moved(3)) && !node.outline.contains(moved(-3)), "\(engine) \(edge.id) at \(node.id), \(node.value.shape)")
            }
        }
    }

    /// Graphviz only places. The scene keeps every ID and end of the input, like the scene of a native layout, and once stored
    /// it is drawn again without Graphviz.
    @Test func nativeAndGraphvizScenesHaveTheSameIdentities() throws {
        let graph = try example("clustered-network"), scenes = [try ClusteredNetworkLayout().layout(graph), try GraphvizGraphLayout().layout(graph), try GraphvizGraphLayout(.fdp).layout(graph)]
        for scene in scenes {
            expectSameTopology(scene, graph)
            let stored = try JSONDecoder().decode(GraphScene.self, from: JSONEncoder().encode(scene))
            #expect(stored == scene)
            #expect(SVGExporter().svg(stored) == SVGExporter().svg(scene))
            let interaction = GraphInteraction(scene), native = GraphInteraction(scenes[0])
            #expect(Set(interaction.readingOrder) == Set(native.readingOrder))
            let labels = interaction.accessibilityElements().map(\.label), expected = native.accessibilityElements().map(\.label)
            #expect(labels.sorted() == expected.sorted())
            for node in scene.nodes { #expect(interaction.element(at: node.frame.center) == .node(node.id)) }
        }
    }

    /// Multilingual words, a loop, parallel edges and a circle, with groups and a port.
    @Test func wordsLoopsAndParallelEdgesWithGroupsAndPorts() throws {
        let port = GraphPort(id: "out", side: .right, offset: 12)
        let graph = try MeasuredGraph(direction: .right, nodes: [
            .init(id: "größe", label: "Größe <&>", width: 90, height: 30, ports: [port], group: "gruppe"),
            .init(id: "日本", label: "日本語", width: 70, height: 30, group: "gruppe"),
            .init(id: "عربي", label: "نص عربي", width: 70, height: 30),
        ], groups: [.init(id: "gruppe", label: .init("Übersicht \"1\"", width: 80, height: 16))], edges: [
            .init(id: "ü1", source: .node("größe", port: "out"), target: .node("عربي"), arrows: .forward, label: .init("ja 👍", width: 40, height: 14)),
            .init(id: "ü2", source: .node("größe"), target: .node("عربي"), arrows: .forward),
            .init(id: "zurück", source: .node("عربي"), target: .node("größe"), arrows: .forward),
            .init(id: "schleife", source: .node("日本"), target: .node("日本"), arrows: .forward),
        ])
        let scene = try GraphvizGraphLayout().layout(graph)
        expectSameTopology(scene, graph)
        #expect(scene.diagnostics.isEmpty, "\(scene.diagnostics)")
        #expect(try GraphvizGraphLayout().layout(graph) == scene, "the same input gives the same scene")
        let interaction = GraphInteraction(scene)
        for edge in scene.edges {
            let points = edge.sections.flatMap { $0.flattened(steps: 40) }
            #expect(points.contains { interaction.element(at: $0, tolerance: 1) == .edge(edge.id) }, "\(edge.id) can be hit")
        }
        let node = try #require(scene.nodes.first), start = try tip(scene.edges.first, start: true), anchor = port.anchor(in: node.frame)
        #expect(abs(start.x - anchor.x) < 1e-9 && abs(start.y - anchor.y) < 1e-9)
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

    @Test func directionsOutsideOfDotAreReported() throws {
        let nodes = try ["a", "b"].map { try MeasuredNode(id: .init($0), label: $0, width: 40, height: 20) }
        let graph = try MeasuredGraph(direction: .right, nodes: nodes, edges: [.init(id: "e", source: .node("a"), target: .node("b"))])
        #expect(try GraphvizGraphLayout().layout(graph).diagnostics.isEmpty)
        #expect(try GraphvizGraphLayout(.circo).layout(graph).diagnostics == [.init(.approximated, message: "circo has no direction, right was ignored")])
    }

    /// circo, in Graphviz itself too, places nodes of dense graphs on top of each other. That may never go unnoticed.
    @Test func everyFlawOfTheGeometryIsReported() throws {
        var state: UInt64 = 11, flawed = 0
        func random(_ limit: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(state >> 33) % limit
        }
        for _ in 0..<12 {
            let nodes = try (0..<20).map { try MeasuredNode(id: .init("node \($0)"), label: "", width: Double(40 + random(100)), height: Double(20 + random(30))) }
            let edges = (0..<34).map { MeasuredEdge(id: .init("edge \($0)"), source: .node(nodes[random(20)].id), target: .node(nodes[random(20)].id), arrows: .forward) }
            for engine in GraphvizGraphLayout.Engine.allCases {
                let scene = try GraphvizGraphLayout(engine).layout(MeasuredGraph(nodes: nodes, edges: edges))
                let reported = Set(scene.diagnostics.compactMap(\.element))
                let frames = Dictionary(uniqueKeysWithValues: scene.nodes.map { (GraphEndpoint.node($0.id), $0.frame) })
                for (index, node) in scene.nodes.enumerated() {
                    for other in scene.nodes.dropFirst(index + 1) where node.frame.intersects(other.frame, tolerance: 0.2) {
                        #expect(reported.contains("node \(node.id)") || reported.contains("node \(other.id)"))
                        flawed += 1
                    }
                }
                for edge in scene.edges {
                    let start = try distanceToBorder(tip(edge, start: true), #require(frames[edge.source])), end = try distanceToBorder(tip(edge, start: false), #require(frames[edge.target]))
                    #expect(max(start, end) < 3.1 || reported.contains("edge \(edge.id)"), "\(engine) \(edge.id)")
                }
                if engine == .dot { #expect(scene.diagnostics.isEmpty, "\(scene.diagnostics)") }
            }
        }
        #expect(flawed > 0, "the graphs are dense enough")
    }

    @Test func warningsUseTheCallersNames() throws {
        let graph = try MeasuredGraph(nodes: [.init(id: "Eingabe", label: "", width: 40, height: 20)], groups: [.init(id: "Dienst")],
                                      edges: [.init(id: "Schleife", source: .node("Eingabe"), target: .node("Eingabe"))])
        let plan = try DotPlan(graph, options: .init())
        #expect(plan.named("node n0 in cluster_0, edge e0, but not n1 or xn0") == "node Eingabe in Dienst, edge Schleife, but not n1 or xn0")
    }

    @Test func largeGraphsAreLaidOut() throws {
        let nodes = try (0..<2_000).map { try MeasuredNode(id: .init("\($0)"), label: "", width: 108, height: 36) }
        let edges = (1..<2_000).map { MeasuredEdge(id: .init("\($0)"), source: .node(nodes[max(0, $0 - 1 - $0 % 3)].id), target: .node(nodes[$0].id)) }
        let scene = try GraphvizGraphLayout().layout(MeasuredGraph(nodes: nodes, edges: edges))
        #expect(max(scene.width, scene.height) > 16_384, "larger than any drawing of Swift-GraphViz")
        #expect(scene.diagnostics.isEmpty, "\(scene.diagnostics.prefix(3))")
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
#endif
