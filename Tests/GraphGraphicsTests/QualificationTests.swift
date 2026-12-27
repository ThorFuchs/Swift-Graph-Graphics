// SPDX-License-Identifier: Apache-2.0
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
@testable import GraphGraphicsCore
import Testing

/// The layouts of Documentation/LayoutMatrix.md, each with its example. What they have to show is tested with each layout,
/// here is what all of them promise.
enum QualifiedLayout: String, CaseIterable, Sendable, CustomStringConvertible {
    case tournamentBracket = "tournament-bracket", structuredData = "structured-data", causeEffect = "cause-effect", containment
    case processCycle = "process-cycle", organizationChart = "organization-chart", familyTree = "family-tree"
    case ringNetwork = "ring-network", bipartiteNetwork = "bipartite-network", bundledNetwork = "bundled-network", causalLoop = "causal-loop"
    case decisionTree = "decision-tree", faultTree = "fault-tree", bowTie = "bow-tie"
    case entityRelationship = "entity-relationship", dataLineage = "data-lineage"

    var description: String { rawValue }

    func example() throws -> Data { try Data(contentsOf: Example.directory.appendingPathComponent(rawValue + ".json")) }

    func scene(_ data: Data) throws -> GraphScene {
        func place<Layout: GraphLayoutProvider>(_ layout: Layout) throws -> GraphScene where Layout.Input: Decodable {
            try layout.layout(JSONDecoder().decode(Layout.Input.self, from: data))
        }
        return switch self {
        case .tournamentBracket: try place(TournamentBracketLayout())
        case .structuredData: try place(StructuredDataLayout())
        case .causeEffect: try place(CauseEffectLayout())
        case .containment: try place(ContainmentLayout())
        case .processCycle: try place(ProcessCycleLayout())
        case .organizationChart: try place(OrganizationChartLayout())
        case .familyTree: try place(FamilyTreeLayout())
        case .ringNetwork: try place(RingNetworkLayout())
        case .bipartiteNetwork: try place(BipartiteNetworkLayout())
        case .bundledNetwork: try place(BundledNetworkLayout())
        case .causalLoop: try place(CausalLoopLayout())
        case .decisionTree: try place(DecisionTreeLayout())
        case .faultTree: try place(FaultTreeLayout())
        case .bowTie: try place(BowTieLayout())
        case .entityRelationship, .dataLineage: try place(TableGraphLayout())
        }
    }

    func scene() throws -> GraphScene { try scene(example()) }
}

private struct Frames: Equatable {
    let nodes: [NodeID: GraphRect], groups: [GroupID: GraphRect], routes: [EdgeID: [GraphSection]], texts: [GraphRect]

    init(_ scene: GraphScene) {
        nodes = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame) })
        groups = Dictionary(uniqueKeysWithValues: scene.groups.map { ($0.id, $0.frame) })
        routes = Dictionary(uniqueKeysWithValues: scene.edges.map { ($0.id, $0.sections) })
        texts = scene.edges.compactMap(\.label?.frame) + scene.groups.compactMap(\.label?.frame) + scene.nodes.compactMap(\.caption?.frame)
    }
}

private func holds(_ page: GraphRect, _ frame: GraphRect) -> Bool {
    frame.x >= page.x - 1e-6 && frame.y >= page.y - 1e-6 && frame.maxX <= page.maxX + 1e-6 && frame.maxY <= page.maxY + 1e-6
}

/// A grid of points over a box, borders included.
private func grid(_ frame: GraphRect, steps: Int = 60) -> [GraphPoint] {
    var result: [GraphPoint] = []
    for row in 0...steps {
        let y = frame.y + frame.height * Double(row) / Double(steps)
        for column in 0...steps { result.append(.init(x: frame.x + frame.width * Double(column) / Double(steps), y: y)) }
    }
    return result
}

/// Points along the route of an edge, between the corners.
private func samples(_ edge: GraphScene.Edge) -> [GraphPoint] {
    var result: [GraphPoint] = []
    for section in edge.sections {
        let points = section.flattened(steps: 40)
        for (a, b) in zip(points, points.dropFirst()) {
            for step in 1...5 { result.append(a.interpolated(to: b, Double(step) / 6)) }
        }
    }
    return result
}

/// Collects the text of an SVG through an XML parser.
private final class TextReader: NSObject, XMLParserDelegate {
    var text = ""
    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
}

@Suite struct QualificationTests {
    @Test(arguments: QualifiedLayout.allCases) func sameInputGivesTheSameSceneAndSurvivesJSON(layout: QualifiedLayout) throws {
        let scene = try layout.scene()
        #expect(try layout.scene() == scene)
        #expect(try JSONDecoder().decode(GraphScene.self, from: JSONEncoder().encode(scene)) == scene)
        #expect(scene.diagnostics.isEmpty, "\(scene.diagnostics)")
        #expect(!scene.edges.contains { $0.sections.isEmpty })
    }

    /// Geometry depends on the measured sizes only, so another language moves nothing and renames no element.
    @Test(arguments: QualifiedLayout.allCases) func anyWritingKeepsIdentityAndGeometry(layout: QualifiedLayout) throws {
        let words = ["Größe <&\"'>", "日本語テキスト", "نص عربي", "👩‍👩‍👧 é", "Ελληνικά"]
        var used: Set<String> = [], next = 0
        func translated(_ value: Any, key: String? = nil) -> Any {
            switch value {
            case let object as [String: Any]: return object.reduce(into: [String: Any]()) { $0[$1.key] = translated($1.value, key: $1.key) }
            case let list as [Any]: return list.map { translated($0) }
            case let text as String where !text.isEmpty && (key == "label" || key == "text"):
                return text.split(separator: "\n", omittingEmptySubsequences: false).map { _ in
                    next += 1
                    used.insert(words[next % words.count])
                    return words[next % words.count]
                }.joined(separator: "\n")
            default: return value
            }
        }
        let data = try layout.example(), before = try layout.scene(data)
        let after = try layout.scene(JSONSerialization.data(withJSONObject: translated(JSONSerialization.jsonObject(with: data))))
        #expect(Frames(after) == Frames(before))
        #expect(after.nodes.map(\.id) == before.nodes.map(\.id))
        #expect(after.edges.map(\.id) == before.edges.map(\.id))
        let reader = TextReader(), parser = XMLParser(data: Data(SVGExporter().svg(after).utf8))
        parser.delegate = reader
        #expect(parser.parse())
        #expect(!used.isEmpty && used.allSatisfy(reader.text.contains), "every text is in the SVG as it was given")
    }

    /// Whatever is drawn can be clicked where it is drawn.
    @Test(arguments: QualifiedLayout.allCases) func everyElementIsHit(layout: QualifiedLayout) throws {
        let scene = try layout.scene(), interaction = GraphInteraction(scene)
        for node in scene.nodes {
            #expect(interaction.element(at: node.frame.center) == .node(node.id))
            if let caption = node.caption { #expect(interaction.element(at: caption.frame.center) == .node(node.id)) }
        }
        for edge in scene.edges {
            if let label = edge.label { #expect(interaction.element(at: label.frame.center) == .edge(edge.id)) }
            // Lines may share a trunk, but each has a part of its own.
            #expect(samples(edge).contains { interaction.element(at: $0) == .edge(edge.id) }, "\(edge.id) can't be hit")
        }
        for group in scene.groups {
            #expect(grid(group.frame.insetBy(0.5)).contains { interaction.element(at: $0, tolerance: 0) == .group(group.id) }, "\(group.id) can't be hit")
        }
    }

    /// The keyboard and assistive technologies reach every element once, in the same order, and each has a name and a frame.
    @Test(arguments: QualifiedLayout.allCases) func everyElementGetsTheFocus(layout: QualifiedLayout) throws {
        let scene = try layout.scene(), interaction = GraphInteraction(scene), canvas = GraphDrawing(scene, style: .light).canvas
        func walk(backward: Bool) -> [GraphElementID] {
            var result: [GraphElementID] = []
            while let next = interaction.element(following: result.last, backward: backward), result.count <= interaction.readingOrder.count { result.append(next) }
            return result
        }
        let order = walk(backward: false)
        #expect(order == interaction.readingOrder && Set(order).count == order.count)
        let count: Int = scene.nodes.count + scene.edges.count + scene.groups.count
        #expect(order.count == count)
        #expect(walk(backward: true) == order.reversed())
        for element in order { #expect(interaction.frame(of: element).map { holds(canvas, $0) } == true, "\(element)") }
        for words in [GraphVocabulary.english, .german] {
            let spoken = interaction.accessibilityElements(words)
            #expect(spoken.map(\.id) == order)
            for element in spoken { #expect(!element.label.isEmpty, "\(element.id) has no name") }
        }
        // The arrow keys lead away from every node.
        if scene.nodes.count > 1 { for node in scene.nodes { #expect(GraphDirection.allCases.contains { interaction.node(from: node.id, towards: $0) != nil }, "\(node.id)") } }
    }

    @Test(arguments: QualifiedLayout.allCases) func everyTextStaysOnThePage(layout: QualifiedLayout) throws {
        let scene = try layout.scene(), drawing = GraphDrawing(scene, style: .light)
        for item in drawing.items { if case .text(let text, let frame, _) = item.shape { #expect(holds(drawing.canvas, frame), "\(text)") } }
        for group in scene.groups { if let label = group.label { for node in scene.nodes { #expect(!node.frame.intersects(label.frame), "\(label.text) on \(node.id)") } } }
    }

    // MARK: Loops and parallel edges

    /// Every kind of graph that the new layouts take, with the same three nodes: there twice, back, and to itself.
    @Test func parallelEdgesAndLoopsHaveTheirOwnLines() throws {
        let nodes = try ["a", "b", "c"].map { try node($0, 50, 24) }, word = MeasuredLabel("+", width: 9, height: 14)
        let pairs: [(EdgeID, NodeID, NodeID)] = [("ab", "a", "b"), ("ab2", "a", "b"), ("ba", "b", "a"), ("bc", "b", "c")], loop: (EdgeID, NodeID, NodeID) = ("aa", "a", "a")
        func graph(_ pairs: [(EdgeID, NodeID, NodeID)]) throws -> MeasuredGraph {
            try .init(nodes: nodes, edges: pairs.map { .init(id: $0.0, source: .node($0.1), target: .node($0.2), arrows: .forward) })
        }
        func links(_ pairs: [(EdgeID, NodeID, NodeID)]) -> CausalGraph {
            .init(nodes: nodes, links: pairs.map { .init(id: $0.0, source: $0.1, target: $0.2, polarity: .same, sign: word) })
        }
        func tables(_ pairs: [(EdgeID, NodeID, NodeID)]) -> TableGraph {
            .init(tables: nodes.map { .init(id: .init("table " + $0.id.rawValue), rows: [$0]) }, links: pairs.map { .init(id: $0.0, source: .node($0.1), target: .node($0.2)) })
        }
        let scenes: [(String, [(EdgeID, NodeID, NodeID)], GraphScene)] = [
            ("ring", pairs + [loop], try RingNetworkLayout().layout(.init(graph(pairs + [loop]), rings: [.init(id: "in", nodes: ["a"]), .init(id: "out", nodes: ["b", "c"])]))),
            ("bipartite", pairs, try BipartiteNetworkLayout().layout(.init(graph(pairs), left: ["a", "c"], right: ["b"]))),
            ("bundled", pairs, try BundledNetworkLayout().layout(.init(nodes: nodes.map { try .init(id: $0.id, label: $0.label, width: 50, height: 24, group: $0.id == "a" ? "g" : "h") }, groups: [.init(id: "g"), .init(id: "h")],
                                                                       edges: graph(pairs).edges))),
            ("causal", pairs, try CausalLoopLayout().layout(links(pairs))),
            ("table", pairs + [loop], try TableGraphLayout().layout(tables(pairs + [loop]))),
        ]
        for (name, input, scene) in scenes {
            #expect(scene.edges.count == input.count && scene.diagnostics.isEmpty, "\(name) \(scene.diagnostics)")
            for (edge, given) in zip(scene.edges, input) {
                #expect(edge.id == given.0 && edge.source.nodeID == given.1 && edge.target.nodeID == given.2, "\(name)")
            }
            let interaction = GraphInteraction(scene)
            for edge in scene.edges {
                #expect(samples(edge).contains { interaction.element(at: $0, tolerance: 1) == .edge(edge.id) }, "\(name): \(edge.id) lies under another line")
            }
        }
        // Where a loop has no meaning or no room, it is named and not left out.
        #expect(throws: GraphIssue.sameSide("aa")) { try BipartiteNetworkLayout().layout(.init(graph(pairs + [loop]), left: ["a", "c"], right: ["b"])) }
        #expect(throws: GraphIssue.unsupported(.parallelEdges, provider: "process-cycle", element: .edge("ab2"))) { try ProcessCycleLayout().layout(graph(pairs)) }
        #expect(throws: GraphIssue.unsupported(.selfLoops, provider: "process-cycle", element: .edge("aa"))) { try ProcessCycleLayout().layout(graph([loop])) }
        #expect(throws: GraphIssue.unsupported(.selfLoops, provider: "bundled-network", element: .edge("aa"))) { try BundledNetworkLayout().layout(graph([loop])) }
        #expect(throws: GraphIssue.unsupported(.selfLoops, provider: "causal-loop", element: .edge("aa"))) { try CausalLoopLayout().layout(links(pairs + [loop])) }
    }

    // MARK: Wrong input

    @Test func wrongInputNamesItsProblem() throws {
        let a = try node("a"), b = try node("b"), twice = [TreeItem(a), .init(b, parent: "a"), .init(b, parent: "a")], lost = [TreeItem(a), .init(b, parent: "x")]
        let graph = try MeasuredGraph(nodes: [a, b], edges: [.init(id: "e", source: .node("a"), target: .node("b"))])
        for layout in [CauseEffectLayout(), ContainmentLayout()] as [any GraphLayoutProvider<[TreeItem]>] {
            #expect(throws: GraphIssue.emptyTree) { try layout.layout([]) }
            #expect(throws: GraphIssue.invalidID("b")) { try layout.layout(twice) }
            #expect(throws: GraphIssue.missingNode("x")) { try layout.layout(lost) }
        }
        #expect(throws: GraphIssue.missingNode("x")) { try StructuredDataLayout().layout([.init(a), .init(b, parent: "x")]) }
        #expect(throws: GraphIssue.invalidID("b")) { try StructuredDataLayout().layout([.init(a), .init(b, parent: "a"), .init(b, parent: "a")]) }
        #expect(throws: GraphIssue.invalidID("a")) { try BowTieLayout().layout(.init(event: a, threats: [.init(a)], consequences: [])) }
        #expect(throws: GraphIssue.missingNode("x")) { try RingNetworkLayout().layout(.init(graph, rings: [.init(id: "r", nodes: ["a", "b", "x"])])) }
        #expect(throws: GraphIssue.invalidRank("b")) { try RingNetworkLayout().layout(.init(graph, rings: [.init(id: "r", nodes: ["a"])])) }
        #expect(throws: GraphIssue.missingNode("x")) { try BipartiteNetworkLayout().layout(.init(graph, left: ["a"], right: ["b", "x"])) }
        #expect(throws: GraphIssue.invalidRank("b")) { try BipartiteNetworkLayout().layout(.init(graph, left: ["a"], right: [])) }
        #expect(throws: GraphIssue.missingNode("x")) { try CausalLoopLayout().layout(.init(nodes: [a], links: [.init(id: "l", source: "a", target: "x", polarity: .same, sign: .init("+", width: 8, height: 14))])) }
    }

    // MARK: Identity

    /// More families and causes elsewhere rename no line, so a selection stays where it was.
    @Test func newElementsRenameNothing() throws {
        let people = try ["a", "b", "c", "d", "e"].map { try node($0) }, first = Family("a", children: ["b"]), more = Family("c", children: ["d", "e"])
        func lines(_ families: [Family]) throws -> Set<EdgeID> { try Set(FamilyTreeLayout().layout(.init(people: people, families: families)).edges.map(\.id)) }
        #expect(try lines([first]).isSubset(of: lines([more, first])))
        for (name, front) in [("cause-effect", false), ("containment", false), ("cause-effect", true), ("containment", true)] {
            let items = try Example.tree(name + ".json"), layout: any GraphLayoutProvider<[TreeItem]> = name == "containment" ? ContainmentLayout() : CauseEffectLayout()
            let before = try layout.layout(items), extra = TreeItem(try node("new"), parent: items[0].node.id)
            let after = try layout.layout(front ? [items[0], extra] + items.dropFirst() : items + [extra])
            let nodes = Set(after.nodes.map(\.id)), edges = Set(after.edges.map(\.id)), groups = Set(after.groups.map(\.id))
            #expect(before.nodes.allSatisfy { nodes.contains($0.id) }, "\(name)")
            #expect(before.edges.allSatisfy { edges.contains($0.id) }, "\(name)")
            #expect(before.groups.allSatisfy { groups.contains($0.id) }, "\(name)")
        }
    }

    // MARK: Without a solver

    /// Given coordinates are drawn as given, with groups, ports, a loop and parallel edges. Nothing is placed and no trait is needed.
    @Test func givenCoordinatesNeedNoSolver() throws {
        let port = GraphPort(id: "out", side: .right, offset: 10)
        let a = try node("a", 80, 40, ports: [port], group: "inner"), b = try node("b", 80, 40), origins = [GraphPoint(x: 31.25, y: 40.5), .init(x: 260.125, y: 90)]
        let start = port.anchor(in: .init(x: origins[0].x, y: origins[0].y, width: 80, height: 40))
        func line(_ points: GraphPoint...) -> [GraphSection] { [GraphSection(polyline: points)!] }
        let edges: [GraphScene.Edge] = [
            .init(id: "port", source: .node("a", port: "out"), target: .node("b"), arrows: .forward, sections: line(start, .init(x: 260.125, y: 100)), label: .init("größer", frame: .init(x: 170, y: 55, width: 40, height: 14))),
            .init(id: "parallel", source: .node("a"), target: .node("b"), arrows: .forward, sections: line(.init(x: 111.25, y: 75), .init(x: 260.125, y: 122))),
            .init(id: "loop", source: .node("b"), target: .node("b"), arrows: .forward, sections: line(.init(x: 280, y: 90), .init(x: 280, y: 60), .init(x: 320, y: 60), .init(x: 320, y: 90))),
            .init(id: "group", source: .group("inner"), target: .node("b"), sections: line(.init(x: 70, y: 90), .init(x: 70, y: 160), .init(x: 300, y: 160), .init(x: 300, y: 130))),
            .init(id: "order", source: .node("a"), target: .node("b"), sections: [], isConstraint: true),
        ]
        let scene = try GraphScene(nodes: [.init(a, origin: origins[0]), .init(b, origin: origins[1])], groups: [
            .init(id: "inner", parent: "outer", frame: .init(x: 20, y: 25, width: 110, height: 65)), .init(id: "outer", frame: .init(x: 0, y: 0, width: 150, height: 120), label: .init("Außen", frame: .init(x: 8, y: 4, width: 50, height: 16))),
        ], edges: edges)
        #expect(scene.nodes.map(\.origin) == origins, "nothing has moved")
        #expect(scene.edges == edges, "nothing has moved")
        #expect(scene.groups.map(\.id) == ["outer", "inner"])
        let interaction = GraphInteraction(scene)
        #expect(start == GraphPoint(x: 111.25, y: 50.5))
        #expect(interaction.element(at: start.interpolated(to: .init(x: 260.125, y: 100), 0.2)) == .edge("port"))
        #expect(interaction.element(at: .init(x: 300, y: 60)) == .edge("loop") && interaction.element(at: .init(x: 200, y: 160)) == .edge("group"))
        #expect(!interaction.readingOrder.contains(.edge("order")))
        #expect(SVGExporter().svg(scene).contains("größer"))
    }

    /// Without Graphviz no layout can place ports. It says so with the element, instead of dropping the port.
    @Test func portsWithoutTheirProviderAreNamed() throws {
        let graph = try Example.graph("grouped-control-flow.json")
        let layouts: [any GraphLayoutProvider<MeasuredGraph>] = [CircularNetworkLayout(), ForceNetworkLayout(), ClusteredNetworkLayout(), BundledNetworkLayout(), ProcessChainLayout(), ProcessCycleLayout(), SwimlaneLayout()]
        for layout in layouts {
            do {
                _ = try layout.layout(graph)
                Issue.record("\(layout.identity.name) dropped a port")
            } catch GraphIssue.unsupported(let feature, let provider, let element) {
                #expect(!layout.capabilities.contains(feature) && provider == layout.identity.name && element != nil)
            }
            let ports = try MeasuredGraph(nodes: [node("a", ports: [.init(id: "p", side: .right, offset: 10)], group: "g"), node("b", group: "g")], groups: [.init(id: "g")],
                                          edges: [.init(id: "e", source: .node("a", port: "p"), target: .node("b"), arrows: .forward)])
            let order = try MeasuredGraph(nodes: [node("a"), node("b")], edges: [.init(id: "e", source: .node("a"), target: .node("b"), isConstraint: true)])
            #expect(throws: GraphIssue.unsupported(.constraints, provider: layout.identity.name, element: .edge("e"))) { try layout.layout(order) }
            if layout.capabilities.contains(.groups) { #expect(throws: GraphIssue.unsupported(.ports, provider: layout.identity.name, element: .edge("e"))) { try layout.layout(ports) } }
        }
        // The same groups without ports need no Graphviz.
        let groups = try Example.graph("clustered-network.json"), scene = try ClusteredNetworkLayout().layout(groups)
        let given = Set(groups.groups.map(\.id)), drawn = Set(scene.groups.map(\.id))
        #expect(given == drawn && scene.diagnostics.isEmpty)
        for (node, input) in zip(scene.nodes, groups.nodes) { #expect(node.id == input.id && node.value.group == input.group) }
    }

    /// The public matrix names every example, and every example is there.
    @Test func theMatrixIsComplete() throws {
        let page = try String(contentsOf: Example.directory.deletingLastPathComponent().appendingPathComponent("Documentation/LayoutMatrix.md"), encoding: .utf8)
        for layout in QualifiedLayout.allCases { #expect(page.contains("../Examples/\(layout.rawValue).json"), "\(layout)") }
    }
}
