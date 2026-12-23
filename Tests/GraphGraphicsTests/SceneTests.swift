// SPDX-License-Identifier: Apache-2.0
import Foundation
import GraphGraphicsCore
import Testing

@Suite struct MeasuredGraphTests {
    @Test func sharedFixtureKeepsEveryIdentity() throws {
        let graph = try Example.graph("control-flow.json")
        #expect(graph.direction == .right)
        #expect(graph.nodes.map(\.id) == ["entry", "review", "draw", "save", "idle"])
        #expect(graph.edges.map(\.id) == ["e1", "e2", "e3", "e4", "e5", "e6"])
        #expect(graph.nodes[1].label == "Prüfung")
        #expect(graph.requiredFeatures[.parallelEdges] == .some(.edge("e3")))
        #expect(graph.requiredFeatures[.selfLoops] == .some(.edge("e5")))
        #expect(graph.requiredFeatures[.groups] == nil)
        let again = try JSONDecoder().decode(MeasuredGraph.self, from: JSONEncoder().encode(graph))
        #expect(again == graph)
    }

    @Test func extendedInputRoundTrips() throws {
        let port = GraphPort(id: "out", side: .right, offset: 10)
        let graph = try MeasuredGraph(
            name: "G", direction: .up,
            nodes: [node("a", ports: [port], group: "inner"), node("b")],
            groups: [.init(id: "inner", parent: "outer"), .init(id: "outer", label: .init("Außen", width: 40, height: 14))],
            edges: [
                .init(id: "1", source: .node("a", port: "out"), target: .group("outer"), arrows: .both, label: .init("λ", width: 9, height: 14)),
                .init(id: "2", source: .node("b"), target: .node("a"), isConstraint: true),
            ])
        let again = try JSONDecoder().decode(MeasuredGraph.self, from: JSONEncoder().encode(graph))
        #expect(again == graph)
        let needed = Set(graph.requiredFeatures.keys)
        #expect(needed == [.measuredSizes, .groups, .nestedGroups, .groupLabels, .groupEndpoints, .ports, .edgeLabels, .constraints])
        #expect(port.anchor(in: .init(x: 5, y: 7, width: 100, height: 20)) == .init(x: 105, y: 17))
    }

    @Test func invalidInputNamesItsProblem() throws {
        let a = try node("a"), b = try node("b")
        func graph(_ nodes: [MeasuredNode], _ groups: [MeasuredGroup] = [], _ edges: [MeasuredEdge] = []) throws {
            _ = try MeasuredGraph(nodes: nodes, groups: groups, edges: edges)
        }
        #expect(throws: GraphIssue.invalidID("a")) { try graph([a, a]) }
        #expect(throws: GraphIssue.missingNode("b")) { try graph([a], [], [.init(id: "e", source: .node("a"), target: .node("b"))]) }
        #expect(throws: GraphIssue.missingPort("p", node: "a")) { try graph([a], [], [.init(id: "e", source: .node("a", port: "p"), target: .node("a"))]) }
        #expect(throws: GraphIssue.missingGroup("g")) { try graph([a], [], [.init(id: "e", source: .node("a"), target: .group("g"))]) }
        #expect(throws: GraphIssue.missingGroup("g")) { try graph([node("x", group: "g")]) }
        #expect(throws: GraphIssue.missingGroup("h")) { try graph([a], [.init(id: "g", parent: "h")]) }
        #expect(throws: GraphIssue.groupCycle("g")) { try graph([a], [.init(id: "g", parent: "h"), .init(id: "h", parent: "g")]) }
        let edge = MeasuredEdge(id: "e", source: .node("a"), target: .node("b"))
        #expect(throws: GraphIssue.invalidID("e")) { try graph([a, b], [], [edge, edge]) }
        #expect(throws: GraphIssue.invalidGeometry) {
            try graph([a, b], [], [.init(id: "e", source: .node("a"), target: .node("b"), label: .init("x", width: .nan, height: 3))])
        }
        for size in [0, -1, .nan, .infinity, 1e12] {
            #expect(throws: GraphIssue.invalidGeometry) { _ = try node("x", size) }
        }
        #expect(throws: GraphIssue.invalidID("")) { _ = try node("") }
        #expect(throws: GraphIssue.invalidPort("p", node: "x")) { _ = try node("x", 10, 10, ports: [.init(id: "p", side: .top, offset: 11)]) }
        #expect(throws: GraphIssue.tooLarge) { try graph((0...GraphLimits.nodes).map { try node("n\($0)") }) }
        #expect(throws: (any Error).self) {
            _ = try JSONDecoder().decode(MeasuredGraph.self, from: Data(#"{"units":"px","nodes":[],"edges":[]}"#.utf8))
        }
        #expect(throws: (any Error).self) {
            _ = try JSONDecoder().decode(GraphEndpoint.self, from: Data(#"{"node":"a","group":"g"}"#.utf8))
        }
    }
}

@Suite struct SceneTests {
    @Test func preparedNetworkRoundTrips() throws {
        let scene = try Example.scene("prepared-directed-network.json")
        #expect(scene.nodes.map(\.id) == ["entry", "review", "draw", "save", "idle"])
        #expect(scene.edges.map(\.id) == ["e1", "e2", "e3", "e4", "e5", "e6"])
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(scene)
        let again = try JSONDecoder().decode(GraphScene.self, from: data)
        #expect(again == scene)
        #expect(try encoder.encode(again) == data)
    }

    @Test func parallelEdgesAndIsolatedNodesStay() throws {
        let nodes: [GraphScene.Node] = try [
            .init(node("a"), origin: .init(x: 0, y: 0)), .init(node("b"), origin: .init(x: 200, y: 0)), .init(node("c"), origin: .init(x: 0, y: 100)),
        ]
        let edges: [GraphScene.Edge] = [5.0, 15.0].map { y in
            .init(id: .init("e\(y)"), source: "a", target: "b", points: [.init(x: 100, y: y), .init(x: 200, y: y)])
        }
        let scene = try GraphScene(nodes: nodes, edges: edges)
        #expect(scene.nodes.count == 3)
        #expect(scene.edges == edges)
        #expect(scene.bounds == .init(x: 0, y: 0, width: 300, height: 120))
        #expect(throws: GraphIssue.missingNode("b")) { _ = try GraphScene(nodes: [nodes[0]], edges: edges) }
        #expect(throws: GraphIssue.invalidGeometry) {
            _ = try GraphScene(nodes: [.init(node("x"), origin: .init(x: .infinity, y: 0))], edges: [])
        }
    }

    @Test func boundsCoverRoutesTipsAndLabelsButNotConstraints() throws {
        let nodes: [GraphScene.Node] = [.init(try node("a", 10, 10), origin: .init(x: 0, y: 0))]
        func edge(_ sections: [GraphSection], label: GraphScene.Label? = nil, constraint: Bool = false) -> GraphScene.Edge {
            .init(id: "e", source: .node("a"), target: .node("a"), sections: sections, label: label, isConstraint: constraint)
        }
        let first = GraphSection(start: .init(x: -5, y: 5), segments: [.cubic(.init(x: -9, y: 0), .init(x: 0, y: -8), to: .init(x: 5, y: 0))],
                                 endTip: .init(x: 5, y: 30))
        let second = GraphSection(start: .init(x: 40, y: 0), segments: [.line(to: .init(x: 41, y: 0))])
        let scene = try GraphScene(nodes: nodes, edges: [edge([first, second], label: .init("x", frame: .init(x: 0, y: 40, width: 10, height: 10)))])
        #expect(scene.bounds == .init(x: -9, y: -8, width: 50, height: 58))
        #expect(scene.edges[0].sections.count == 2)
        #expect(try GraphScene(nodes: nodes, edges: [edge([first], constraint: true)]).bounds.width == 10)
    }

    @Test func aMissingRouteMustBeReported() throws {
        let nodes: [GraphScene.Node] = [.init(try node("a"), origin: .init(x: 0, y: 0))]
        let edge = GraphScene.Edge(id: "e", source: .node("a"), target: .node("a"), sections: [])
        #expect(throws: GraphIssue.invalidGeometry) { _ = try GraphScene(nodes: nodes, edges: [edge]) }
        let scene = try GraphScene(nodes: nodes, edges: [edge], diagnostics: [.init(.missingRoute, element: .edge("e"), message: "no route")])
        #expect(scene.edges.count == 1 && scene.diagnostics.count == 1)
    }

    @Test func groupsAreOrderedParentsFirst() throws {
        let box = GraphRect(x: 0, y: 0, width: 10, height: 10)
        let scene = try GraphScene(nodes: [], groups: [.init(id: "c", parent: "b", frame: box), .init(id: "b", parent: "a", frame: box), .init(id: "a", frame: box)], edges: [])
        #expect(scene.groups.map(\.id) == ["a", "b", "c"])
        #expect(try GraphScene(nodes: [], edges: []).bounds.width == 0)
    }
}

/// Counts and optionally delays layouts.
private struct Probe: GraphLayoutProvider {
    var name = "probe"
    var delay: Double = 0
    var fails = false
    var identity: GraphLayoutIdentity { .init(name: name, version: "1") }
    let capabilities: Set<GraphFeature> = []
    func layout(_ input: [TreeItem]) throws -> GraphScene {
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        if fails { throw GraphIssue.provider(name, message: "broken") }
        return try IndentedTreeLayout().layout(input)
    }
}

@Suite struct LayoutSessionTests {
    @Test func sameInputIsLaidOutOnce() async throws {
        let session = GraphLayoutSession<Probe>()
        let items = [TreeItem(try node("a"))]
        let first = try await session.scene(for: items, using: Probe())
        let second = try await session.scene(for: items, using: Probe())
        #expect(first == second && first != nil)
        #expect(await session.layoutCount == 1)
        // New font metrics and another provider are other keys.
        _ = try await session.scene(for: [TreeItem(try node("a", 101))], using: Probe())
        _ = try await session.scene(for: items, using: Probe(name: "other"))
        #expect(await session.layoutCount == 3)
    }

    @Test func obsoleteResultsAreNotPresented() async throws {
        let session = GraphLayoutSession<Probe>()
        let old = [TreeItem(try node("old"))], new = [TreeItem(try node("new"))]
        async let stale = session.scene(for: old, using: Probe(delay: 0.3))
        while await session.layoutCount == 0 { await Task.yield() }
        let fresh = try await session.scene(for: new, using: Probe())
        #expect(fresh?.nodes.map(\.id) == ["new"])
        #expect(try await stale == nil)
    }

    @Test func failuresReachOnlyTheCurrentRequest() async throws {
        let session = GraphLayoutSession<Probe>()
        let items = [TreeItem(try node("a"))]
        await #expect(throws: GraphIssue.provider("probe", message: "broken")) {
            _ = try await session.scene(for: items, using: Probe(fails: true))
        }
        #expect(try await session.scene(for: [TreeItem(try node("b"))], using: Probe()) != nil)
    }
}
