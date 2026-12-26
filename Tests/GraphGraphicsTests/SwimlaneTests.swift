// SPDX-License-Identifier: Apache-2.0
import Foundation
import GraphGraphicsCore
import Testing

@Suite struct SwimlaneTests {
    private func lane(_ id: String) -> MeasuredGroup { .init(id: .init(id), label: .init(id, width: 40, height: 14)) }

    private func edge(_ index: Int, _ a: MeasuredNode, _ b: MeasuredNode, label: MeasuredLabel? = nil) -> MeasuredEdge {
        .init(id: .init("e\(index)"), source: .node(a.id), target: .node(b.id), label: label)
    }

    private func randomProcess(_ count: Int, lanes: Int, extra: Int, seed: UInt64, direction: GraphDirection) throws -> MeasuredGraph {
        var random = SplitMix(state: seed)
        let nodes = try (0..<count).map { index in
            let shape = GraphNodeShape.allCases[Int.random(in: 0..<GraphNodeShape.allCases.count, using: &random)]
            let size = shape.size(for: Double(Int.random(in: 20...110, using: &random)), height: 14)
            return try MeasuredNode(id: .init("n\(index)"), label: "n\(index)", width: size.width, height: size.height,
                                    group: .init("l\(Int.random(in: 0..<lanes, using: &random))"), shape: shape)
        }
        var pairs = (1..<count).map { (Int.random(in: max(0, $0 - 4)..<$0, using: &random), $0) }
        for _ in 0..<extra { pairs.append((Int.random(in: 0..<count, using: &random), Int.random(in: 0..<count, using: &random))) }
        return try MeasuredGraph(direction: direction, nodes: nodes, groups: (0..<lanes).map { lane("l\($0)") }, edges: pairs.enumerated().map { index, pair in
            edge(index, nodes[pair.0], nodes[pair.1], label: index % 4 == 0 ? .init("yes", width: 20, height: 14) : nil)
        })
    }

    private func pieces(_ edge: GraphScene.Edge) -> [(a: GraphPoint, b: GraphPoint)] {
        let points = edge.sections[0].flattened()
        return Array(zip(points, points.dropFirst())).map { (a: $0, b: $1) }
    }

    /// What must never happen in a drawing, whatever the input.
    private func faults(_ scene: GraphScene) -> [String] {
        var result = overlaps(scene)
        let nodes = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0) }), groups = Dictionary(uniqueKeysWithValues: scene.groups.map { ($0.id, $0.frame) })
        for node in scene.nodes {
            for (id, frame) in groups {
                if id == node.value.group {
                    if !(frame.contains(.init(x: node.frame.x, y: node.frame.y)) && frame.contains(.init(x: node.frame.maxX, y: node.frame.maxY))) { result.append("\(node.id) leaves its lane") }
                } else if frame.intersects(node.frame) { result.append("\(node.id) reaches into \(id)") }
            }
        }
        for (index, group) in scene.groups.enumerated() { for other in scene.groups[..<index] where other.frame.intersects(group.frame) { result.append("\(group.id) covers \(other.id)") } }
        struct Piece { let edge: EdgeID, flat: Bool, at, low, high: Double }
        var all: [Piece] = []
        for edge in scene.edges {
            guard let a = edge.source.nodeID.flatMap({ nodes[$0] }), let b = edge.target.nodeID.flatMap({ nodes[$0] }), edge.sections.count == 1 else { result.append("\(edge.id) has no line"); continue }
            for (node, point) in [(a, edge.sections[0].start), (b, edge.sections[0].end)] where !node.frame.insetBy(-0.01).contains(point) { result.append("\(edge.id) misses \(node.id)") }
            for (p, q) in pieces(edge) {
                let flat = abs(p.y - q.y) < 1e-6
                if !flat, abs(p.x - q.x) > 1e-6 { result.append("\(edge.id) runs askew") }
                all.append(flat ? .init(edge: edge.id, flat: true, at: p.y, low: min(p.x, q.x), high: max(p.x, q.x)) : .init(edge: edge.id, flat: false, at: p.x, low: min(p.y, q.y), high: max(p.y, q.y)))
                let box = GraphRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(p.x - q.x), height: abs(p.y - q.y)).insetBy(-0.5)
                // A line may touch its own steps only where it begins and ends.
                for node in scene.nodes where node.id != a.id && node.id != b.id && node.frame.intersects(box) { result.append("\(edge.id) crosses \(node.id)") }
            }
        }
        for (index, piece) in all.enumerated() {
            for other in all[..<index] where other.edge != piece.edge && other.flat == piece.flat && abs(other.at - piece.at) < 0.5 && min(other.high, piece.high) - max(other.low, piece.low) > 0.5 {
                result.append("\(piece.edge) lies on \(other.edge)")
            }
        }
        return result
    }

    @Test(arguments: GraphDirection.allCases) func randomProcessesHaveNoFaults(direction: GraphDirection) throws {
        for seed in 0..<40 as Range<UInt64> {
            let graph = try randomProcess(4 + Int(seed % 20), lanes: 1 + Int(seed % 5), extra: Int(seed % 7), seed: seed, direction: direction)
            let scene = try SwimlaneLayout().layout(graph)
            #expect(faults(scene) == [], "seed \(seed)")
            #expect(try SwimlaneLayout().layout(graph) == scene)
        }
    }

    @Test func lanesFollowTheInputAndStepsRunForward() throws {
        let nodes = try [node("a", group: "one"), node("b", group: "two"), node("c", group: "one")]
        let graph = try MeasuredGraph(direction: .right, nodes: nodes, groups: [lane("two"), lane("empty"), lane("one")], edges: [edge(0, nodes[0], nodes[1]), edge(1, nodes[1], nodes[2])])
        let scene = try SwimlaneLayout().layout(graph)
        #expect(scene.groups.map(\.id) == ["two", "empty", "one"])
        #expect(zip(scene.groups, scene.groups.dropFirst()).allSatisfy { $0.frame.maxY < $1.frame.y })
        #expect(scene.groups.allSatisfy { $0.frame.width == scene.width })
        #expect(zip(scene.nodes, scene.nodes.dropFirst()).allSatisfy { $0.frame.maxX < $1.frame.x })
        #expect(scene.nodes[0].frame.y == scene.nodes[2].frame.y)
        for (direction, first) in [(GraphDirection.down, \GraphPoint.y), (.up, \.y), (.left, \.x)] {
            let turned = try SwimlaneLayout().layout(MeasuredGraph(direction: direction, nodes: nodes, groups: graph.groups, edges: graph.edges))
            let centers = turned.nodes.map { $0.frame.center[keyPath: first] }
            #expect(direction == .down ? centers == centers.sorted() : centers == centers.sorted(by: >))
            #expect(faults(turned) == [])
        }
    }

    @Test func theDirectWayStaysStraight() throws {
        let nodes = try [node("ask", group: "one"), node("order", group: "two"), node("repair", group: "one")]
        let graph = try MeasuredGraph(direction: .right, nodes: nodes, groups: [lane("one"), lane("two")],
                                      edges: [edge(0, nodes[0], nodes[1]), edge(1, nodes[1], nodes[2]), edge(2, nodes[0], nodes[2])])
        let scene = try SwimlaneLayout().layout(graph)
        #expect(scene.edges[2].sections[0].segments.count == 1)
        #expect(scene.edges[2].sections[0].start.y == scene.nodes[0].frame.center.y)
    }

    @Test func waysBackAndLoopsAreDrawn() throws {
        let nodes = try [node("a", group: "one"), node("b", group: "one")]
        let graph = try MeasuredGraph(direction: .right, nodes: nodes, groups: [lane("one")],
                                      edges: [edge(0, nodes[0], nodes[1]), edge(1, nodes[1], nodes[0]), edge(2, nodes[0], nodes[1]), edge(3, nodes[1], nodes[1])])
        let scene = try SwimlaneLayout().layout(graph)
        #expect(faults(scene) == [])
        #expect(scene.nodes[0].frame.maxX < scene.nodes[1].frame.x)
    }

    @Test func linesEndAtTheOutline() throws {
        for shape in GraphNodeShape.allCases {
            let size = shape.size(for: 60, height: 14)
            let nodes = try [node("a", group: "one"), MeasuredNode(id: "s", label: "s", width: size.width, height: size.height, group: "one", shape: shape), node("b", group: "one"), node("c", group: "one")]
            let graph = try MeasuredGraph(direction: .right, nodes: nodes, groups: [lane("one")], edges: [edge(0, nodes[0], nodes[1]), edge(1, nodes[1], nodes[2]), edge(2, nodes[1], nodes[3]), edge(3, nodes[1], nodes[2])])
            let scene = try SwimlaneLayout().layout(graph), frame = scene.nodes[1].frame, c = frame.center
            for point in [scene.edges[0].sections[0].end] + scene.edges.dropFirst().map({ $0.sections[0].start }) {
                let x = abs(point.x - c.x), y = abs(point.y - c.y)
                switch shape {
                case .box: #expect(abs(x - frame.width / 2) < 1e-6 || abs(y - frame.height / 2) < 1e-6)
                case .diamond: #expect(abs(2 * x / frame.width + 2 * y / frame.height - 1) < 1e-6)
                case .capsule:
                    let r = frame.height / 2, past = max(0, x - (frame.width / 2 - r))
                    #expect(abs((past * past + y * y).squareRoot() - r) < 1e-6)
                case .parallelogram:
                    let slanted = 0.35 * (c.y - point.y) + (point.x < c.x ? -1 : 1) * (frame.width - 0.35 * frame.height) / 2
                    #expect(abs(y - frame.height / 2) < 1e-6 || abs(point.x - c.x - slanted) < 1e-6)
                case .circle: #expect(abs((x * x + y * y).squareRoot() - frame.width / 2) < 1e-6)
                // NetworkTests check these with an outline of their own.
                case .triangle, .andGate, .orGate: break
                }
            }
        }
    }

    @Test func theRoleOfAStepIsAnnounced() throws {
        let scene = try SwimlaneLayout().layout(Example.graph("swimlane.json"))
        func value(_ words: GraphVocabulary) -> String? { GraphInteraction(scene).accessibilityElements(words).first { $0.label == "Complete?" }?.value }
        #expect(value(.english)?.hasPrefix("Decision. In group Sales") == true)
        #expect(value(.german)?.hasPrefix("Entscheidung. In Gruppe Sales") == true)
    }

    @Test func inputWithoutLanesIsRefused() throws {
        let nodes = try [node("a", group: "one"), node("b")]
        #expect(throws: GraphIssue.noLane("b")) { try SwimlaneLayout().layout(MeasuredGraph(nodes: nodes, groups: [self.lane("one")])) }
        let nested = try MeasuredGraph(nodes: [node("a", group: "in")], groups: [lane("out"), .init(id: "in", parent: "out")])
        #expect(throws: GraphIssue.unsupported(.nestedGroups, provider: "swimlane", element: .group("in"))) { try SwimlaneLayout().layout(nested) }
    }

    @Test func otherLayoutsRefuseShapesTheyWouldMiss() throws {
        let shaped = try MeasuredNode(id: "a", label: "a", width: 60, height: 40, shape: .diamond)
        #expect(throws: GraphIssue.unsupported(.nodeShapes, provider: "tree", element: .node("a"))) {
            try TidyTreeLayout().layout([TreeItem(shaped)])
        }
        #expect(try JSONDecoder().decode(MeasuredNode.self, from: JSONEncoder().encode(shaped)) == shaped)
    }

    @Test(arguments: ["swimlane"]) func exampleDraws(name: String) throws {
        let scene = try SwimlaneLayout().layout(Example.graph(name + ".json"))
        #expect(faults(scene) == [] && scene.diagnostics.isEmpty)
        let svg = SVGExporter().svg(scene)
        #expect(svg.contains("Z\"") && svg.contains("<title>Complete?</title>"))
    }

    @Test func largeProcessesStayFast() throws {
        let graph = try randomProcess(200, lanes: 6, extra: 30, seed: 3, direction: .right)
        let clock = ContinuousClock(), start = clock.now
        let scene = try SwimlaneLayout().layout(graph)
        #expect(scene.nodes.count == 200)
        #expect(clock.now - start < .seconds(20))
    }
}
