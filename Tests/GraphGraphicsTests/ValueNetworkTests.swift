// SPDX-License-Identifier: Apache-2.0
import Foundation
@testable import GraphGraphicsCore
import Testing

private func read<Value: Decodable>(_ type: Value.Type, _ name: String) throws -> Value {
    try JSONDecoder().decode(type, from: Data(contentsOf: Example.directory.appendingPathComponent(name + ".json")))
}

private func dot(_ id: String, _ side: Double = 20, caption: String? = nil, group: GroupID? = nil, color: GraphColor? = nil) throws -> MeasuredNode {
    try .init(id: .init(id), label: "", width: side, height: side, group: group, shape: .circle, color: color, caption: caption.map { .init($0, width: Double($0.count * 7), height: 15) })
}

/// Everything that is read as text or seen as a node, with its name.
private func boxes(_ scene: GraphScene) -> [(String, GraphRect)] {
    scene.nodes.map { ("node \($0.id)", $0.frame) } + scene.nodes.compactMap { node in node.caption.map { ("caption \(node.id)", $0.frame) } }
        + scene.groups.compactMap { group in group.label.map { ("title \(group.id)", $0.frame) } } + scene.edges.compactMap { edge in edge.label.map { ("label \(edge.id)", $0.frame) } }
}

private func collisions(_ scene: GraphScene) -> [String] {
    let all = boxes(scene)
    return all.indices.flatMap { a in all.indices.dropFirst(a + 1).filter { all[a].1.intersects(all[$0].1) }.map { "\(all[a].0) on \(all[$0].0)" } }
}

private func corners(_ rect: GraphRect) -> [GraphPoint] {
    [.init(x: rect.x, y: rect.y), .init(x: rect.maxX, y: rect.y), .init(x: rect.x, y: rect.maxY), .init(x: rect.maxX, y: rect.maxY)]
}

/// Whether a straight line runs through the inside of a circle.
private func passes(_ section: GraphSection, _ circle: GraphRect) -> Bool {
    section.flattened(steps: 60).contains { hypot($0.x - circle.center.x, $0.y - circle.center.y) < circle.width / 2 - 0.5 }
}

@Suite struct ValueNetworkTests {
    @Test func areaAndWidthFollowTheValue() {
        #expect(GraphValueScale.side(100, maximum: 100) == 64 && GraphValueScale.side(25, maximum: 100) == 32, "a quarter of the area is half of the side")
        #expect(GraphValueScale.side(0, maximum: 100) == 8 && GraphValueScale.side(.nan, maximum: 100) == 8 && GraphValueScale.side(5, maximum: 0) == 8)
        #expect(GraphValueScale.width(50, maximum: 100) == 4 && GraphValueScale.width(1, maximum: 1000) == 0.6)
        #expect(GraphValueScale.width(100, maximum: 100, largest: 50) == GraphLine.maximumWidth)
    }

    @Test func hullsHoldTheirNodesAndNamesStayFree() throws {
        let graph = try read(MeasuredGraph.self, "valued-network"), scene = try ForceNetworkLayout().layout(graph)
        #expect(scene.diagnostics.isEmpty && collisions(scene).isEmpty, "\(collisions(scene))")
        #expect(scene.nodes.map(\.value) == graph.nodes && scene.edges.map(\.line) == graph.edges.map(\.line))
        for group in scene.groups {
            #expect(group.outline != nil && group.color != nil)
            for node in scene.nodes {
                let isMember = node.value.group == group.id
                #expect((corners(node.frame) + corners(try #require(node.caption).frame)).allSatisfy(group.contains) == isMember, "\(node.id) in \(group.id)")
            }
        }
        #expect(try ForceNetworkLayout().layout(graph) == scene, "no randomness")
    }

    @Test func randomHullsAreConvexAndCompleteOrReported() throws {
        var random = SplitMix(state: 5)
        for _ in 0..<12 {
            let nodes = try (0..<18).map { try dot("n\($0)", Double(Int.random(in: 10...50, using: &random)), caption: "Name \($0)", group: $0 < 15 ? .init("g\($0 % 3)") : nil) }
            let edges = (0..<24).map { MeasuredEdge(id: .init("e\($0)"), source: .node(nodes[Int.random(in: 0..<18, using: &random)].id), target: .node(nodes[Int.random(in: 0..<18, using: &random)].id), arrows: .none) }
            let scene = try ForceNetworkLayout().layout(.init(nodes: nodes, groups: (0..<3).map { .init(id: .init("g\($0)")) }, edges: edges))
            #expect(overlaps(scene).isEmpty)
            let reported = Set(scene.diagnostics.compactMap(\.element))
            for group in scene.groups {
                let points = try #require(group.outline).flattened(), count = points.count - 1
                #expect(points.first == points.last)
                for index in 0..<count {
                    let a = points[index], b = points[(index + 1) % count], c = points[(index + 2) % count]
                    #expect((b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x) > -1e-3, "convex")
                }
                for node in scene.nodes {
                    if node.value.group == group.id { #expect(corners(node.frame).allSatisfy(group.contains)) }
                    else if group.contains(node.frame.center) { #expect(reported.contains("node \(node.id)")) }
                }
            }
        }
    }

    @Test func nestedHullsContainEachOther() throws {
        let nodes = try (0..<6).map { try dot("n\($0)", group: $0 < 3 ? "inner" : "outer") }
        let edges = (0..<5).map { MeasuredEdge(id: .init("e\($0)"), source: .node(nodes[$0].id), target: .node(nodes[$0 + 1].id)) }
        let scene = try ForceNetworkLayout().layout(.init(nodes: nodes, groups: [.init(id: "outer"), .init(id: "inner", parent: "outer")], edges: edges))
        let inner = try #require(scene.groups.last), outer = scene.groups[0]
        #expect(inner.id == "inner" && inner.parent == "outer")
        #expect(try #require(inner.outline).flattened().allSatisfy(outer.contains))
        #expect(throws: GraphIssue.self) { try ForceNetworkLayout().layout(.init(nodes: [dot("a")], groups: [.init(id: "empty")])) }
    }

    @Test func plainNetworksLookLikeBefore() throws {
        let graph = try Example.graph("force-network.json")
        #expect(try ForceNetworkLayout().layout(graph) == ClusteredNetworkLayout().layout(graph))
    }

    @Test func layoutsWithoutRoomForCaptionsRefuseThem() throws {
        let named = try dot("a", caption: "Name"), graph = try MeasuredGraph(nodes: [named]), tree = try MeasuredNode(id: "a", label: "", width: 9, height: 9, caption: .init("Name", width: 30, height: 15))
        #expect(throws: GraphIssue.unsupported(.captions, provider: "circular-network", element: .node("a"))) { try CircularNetworkLayout().layout(graph) }
        #expect(throws: GraphIssue.unsupported(.captions, provider: "tree", element: .node("a"))) { try TidyTreeLayout().layout([.init(tree)]) }
        #expect(throws: GraphIssue.unsupported(.captions, provider: "family-tree", element: .node("a"))) { try FamilyTreeLayout().layout(.init(people: [tree], families: [])) }
        #expect(throws: GraphIssue.unsupported(.captions, provider: "card", element: .node("a"))) { try RowCard(id: "c", rows: [tree], padding: 4) }
    }

    @Test func theMostImportantNodesStandInTheMiddle() throws {
        let input = try read(RingNetwork.self, "ring-network"), scene = try RingNetworkLayout().layout(input)
        #expect(scene.diagnostics.isEmpty && overlaps(scene).isEmpty)
        let frames = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame) }), circles = Dictionary(uniqueKeysWithValues: scene.groups.map { ($0.id, $0.frame) })
        let middle = scene.groups[0].frame.center
        var inside = 0.0
        for ring in input.rings {
            let border = try #require(circles[ring.id]).width / 2
            for id in ring.nodes {
                let frame = try #require(frames[id]), distances = corners(frame).map { hypot($0.x - middle.x, $0.y - middle.y) }
                #expect(hypot(frame.center.x - middle.x, frame.center.y - middle.y) > inside && distances.allSatisfy { $0 < border }, "\(id) on \(ring.id)")
            }
            let title = try #require(scene.groups.first { $0.id == ring.id }?.label).frame
            #expect(corners(title).allSatisfy { hypot($0.x - middle.x, $0.y - middle.y) < border }, "the title of \(ring.id) leaves its ring")
            #expect(scene.edges.allSatisfy { edge in let way = edge.sections[0].flattened(steps: 60); return !zip(way, way.dropFirst()).contains { title.crosses($0, $1) } })
            inside = border
        }
        #expect(scene.nodes.allSatisfy { node in input.rings.first { $0.nodes.contains(node.id) }?.id == node.value.group })
        #expect(throws: GraphIssue.invalidRank("Ada")) { try RingNetworkLayout().layout(.init(input.graph, rings: Array(input.rings.dropFirst()))) }
        // One node alone in the middle.
        let star = try MeasuredGraph(nodes: (0..<7).map { try dot("n\($0)") }, edges: (1..<7).map { .init(id: .init("e\($0)"), source: .node("n0"), target: .node(.init("n\($0)"))) })
        let small = try RingNetworkLayout().layout(.init(star, rings: [.init(id: "a", nodes: ["n0"]), .init(id: "b", nodes: star.nodes.dropFirst().map(\.id))]))
        #expect(abs(small.nodes[0].frame.center.x - small.width / 2) < 1e-6 && overlaps(small).isEmpty)
    }

    @Test func twoColumnsHaveEdgesOnlyBetweenThem() throws {
        let input = try read(BipartiteGraph.self, "bipartite-network"), scene = try BipartiteNetworkLayout().layout(input), left = Set(input.left)
        #expect(overlaps(scene).isEmpty && scene.diagnostics.isEmpty)
        #expect(Set(scene.nodes.filter { left.contains($0.id) }.map(\.frame.center.x)).count == 1)
        let end = scene.nodes.filter { left.contains($0.id) }.map(\.frame.maxX).max() ?? 0
        #expect(scene.nodes.filter { !left.contains($0.id) }.allSatisfy { $0.frame.x > end + 100 })
        let wrong = try MeasuredGraph(nodes: [node("a"), node("b"), node("c")], edges: [.init(id: "ok", source: .node("a"), target: .node("c")), .init(id: "no", source: .node("a"), target: .node("b"))])
        #expect(throws: GraphIssue.sameSide("no")) { try BipartiteNetworkLayout().layout(.init(wrong, left: ["a", "b"], right: ["c"])) }
    }

    @Test func layersOfANeuralNetworkHaveStraightLines() throws {
        let scene = try RankedNetworkLayout(rankGap: 90, nodeGap: 14, line: .straight).layout(read(RankedGraph.self, "neural-network"))
        #expect(scene.edges.count == 4 * 5 + 5 * 5 + 5 * 3)
        for edge in scene.edges {
            guard case .line = edge.sections[0].segments[0] else { Issue.record("\(edge.id) is bent"); continue }
            #expect(!scene.nodes.contains { edge.source.nodeID != $0.id && edge.target.nodeID != $0.id && passes(edge.sections[0], $0.frame) })
        }
        // Two edges between the same nodes don't cover each other, and a node in the way bends the line.
        let nodes = try [dot("a"), dot("b")], double = try MeasuredGraph(direction: .right, nodes: nodes, edges: ["x", "y"].map { .init(id: $0, source: .node("a"), target: .node("b")) })
        let two = try RankedNetworkLayout(line: .straight).layout(.init(double, ranks: [["a"], ["b"]]))
        #expect(two.edges[0].sections != two.edges[1].sections)
    }

    @Test func legendsStandBelowAndAreAnnounced() throws {
        let green = GraphColor(hex: 0x3C8D5A), dashed = GraphLine.dashed
        let nodes = try [GraphScene.Node(dot("a", caption: "Ada", color: green), origin: .init(x: 0, y: 0)), .init(node("b"), origin: .init(x: 90, y: 0))]
        let plain = try GraphScene(nodes: nodes, edges: [.init(id: "e", source: "a", target: "b", points: [.init(x: 20, y: 10), .init(x: 90, y: 10)], line: dashed)])
        let entries = [GraphLegendEntry(.init("Biology", width: 50, height: 15), color: green), .init(.init("planned", width: 50, height: 15), line: dashed), .init(.init("a very long entry", width: 150, height: 15), color: green, shape: .box)]
        let scene = try plain.withLegend(entries)
        #expect(scene.legend.map(\.entry) == entries && scene.legend.allSatisfy { $0.frame.y >= plain.bounds.maxY + 20 })
        #expect(scene.legend[2].frame.y > scene.legend[0].frame.maxY, "a new row")
        for (index, item) in scene.legend.enumerated() { #expect(!scene.legend.dropFirst(index + 1).contains { $0.frame.intersects(item.frame) }) }
        #expect(try scene.withLegend(entries) == scene, "a second legend replaces the first")
        #expect(try JSONDecoder().decode(GraphScene.self, from: JSONEncoder().encode(scene)) == scene)
        let spoken = Dictionary(uniqueKeysWithValues: GraphInteraction(scene).accessibilityElements().map { ($0.id, $0) })
        #expect(spoken[.node("a")]?.label == "Ada" && spoken[.node("a")]?.value.contains("Biology") == true && spoken[.edge("e")]?.value == "planned")
        #expect(SVGExporter().svg(scene).contains("class=\"legend-label\" data-id=\"0\""))
        #expect(GraphInteraction(scene).element(at: scene.legend[0].frame.center) == nil)
    }

    @Test func wordsOnColoredNodesStayReadable() throws {
        let colors = [0x000000, 0xFFFFFF, 0x2F6FB7, 0xFFE066, 0xC6463C, 0x777777].map { GraphColor(hex: $0) }
        for style in [GraphStyle.light, .dark] {
            let scene = try GraphScene(nodes: colors.enumerated().map { try .init(.init(id: .init("n\($0)"), label: "Name", width: 60, height: 30, symbol: .server, color: $1), origin: .init(x: Double($0) * 80, y: 0)) }, edges: [])
            for (index, color) in colors.enumerated() {
                let items = GraphDrawing(scene, style: style).items.filter { $0.element == .node(.init("n\(index)")) }
                #expect(items[0].color == color && items[0].stroke == color)
                for item in items.dropFirst() { #expect(try #require(item.color).contrast(with: color) >= 4.4, "\(color)") }
            }
            #expect(SVGExporter(style: style).svg(scene).contains("fill=\"#2f6fb7\" stroke=\"#2f6fb7\""))
        }
    }

    @Test func captionsAreHitDrawnAndMoved() throws {
        let scene = try GraphScene(nodes: [.init(dot("a", caption: "Ada\n46"), origin: .init(x: 40, y: 7))], edges: []), caption = try #require(scene.nodes[0].caption)
        #expect(caption.frame.y == 30 && scene.bounds.maxY == caption.frame.maxY)
        #expect(GraphInteraction(scene).element(at: caption.frame.center) == .node("a"))
        #expect(GraphDrawing(scene, style: .light).items.compactMap { if case .text(let text, _, _) = $0.shape { text } else { nil } } == ["Ada", "46"])
        let moved = try scene.movedToOrigin()
        #expect(moved.nodes[0].caption?.frame.x == caption.frame.x - scene.bounds.x)
        #expect(try JSONDecoder().decode(GraphScene.self, from: JSONEncoder().encode(moved)) == moved)
        let spoken = try MeasuredNode(id: "a", label: "", width: 9, height: 9, caption: .init("58", width: 9, height: 9), spokenName: "Decision")
        #expect(spoken.name == "Decision")
        #expect(try JSONDecoder().decode(MeasuredNode.self, from: JSONEncoder().encode(spoken)) == spoken)
    }
}

@Suite struct BundledNetworkTests {
    @Test func namesStayFreeAndBandsHoldTheirNodes() throws {
        let graph = try read(MeasuredGraph.self, "bundled-network"), scene = try BundledNetworkLayout().layout(graph)
        #expect(collisions(scene).isEmpty && scene.diagnostics.isEmpty, "\(collisions(scene))")
        #expect(scene.groups.count == 5 && scene.edges.count == graph.edges.count)
        // Lines stay inside the circle.
        for edge in scene.edges { #expect(!scene.nodes.contains { passes(edge.sections[0], $0.frame) }) }
        for a in scene.groups { for b in scene.groups where a.id < b.id { #expect(try !#require(a.outline).flattened().contains(where: b.contains)) } }
    }

    @Test(arguments: [1, 2, 3, 17, 160]) func anyNumberOfNodesFits(count: Int) throws {
        var random = SplitMix(state: UInt64(count))
        let nodes = try (0..<count).map { try dot("n\($0)", 8, caption: String(repeating: "x", count: Int.random(in: 2...14, using: &random)), group: .init("g\($0 % 5 % count)")) }
        let edges = (0..<(count < 2 ? 0 : count * 2)).map { index -> MeasuredEdge in
            let a = Int.random(in: 0..<count, using: &random)
            return MeasuredEdge(id: .init("e\(index)"), source: .node(nodes[a].id), target: .node(nodes[(a + Int.random(in: 1..<count, using: &random)) % count].id))
        }
        let groups = (0..<min(5, count)).map { MeasuredGroup(id: .init("g\($0)"), parent: $0 < 2 ? "top" : nil) }
        let scene = try BundledNetworkLayout().layout(.init(nodes: nodes, groups: [.init(id: "top")] + groups, edges: edges))
        #expect(collisions(scene).isEmpty)
    }

    @Test func strengthDecidesBetweenLinesAndBundles() throws {
        let graph = try read(MeasuredGraph.self, "bundled-network")
        func bend(_ strength: Double) throws -> Double {
            try BundledNetworkLayout(strength: strength).layout(graph).edges.reduce(0) { sum, edge in
                let points = edge.sections[0].flattened(), a = points[0], b = points[points.count - 1]
                return sum + (points.map { $0.distance(toSegment: a, b) }.max() ?? 0)
            }
        }
        #expect(try bend(0) < 1e-6)
        let half = try bend(0.5), full = try bend(1)
        #expect(full > half && half > 0)
        #expect(throws: GraphIssue.invalidGeometry) { try BundledNetworkLayout(strength: 1.5).layout(graph) }
    }
}

@Suite struct CausalLoopTests {
    @Test func loopsAreReinforcingOrBalancing() throws {
        let graph = try read(CausalGraph.self, "causal-loop")
        #expect(try graph.loops.map { try graph.kind(of: $0.nodes) } == [.reinforcing, .balancing, .balancing])
        #expect(graph.loops.map(\.mark.label) == ["R", "B", "B"])
        #expect(throws: GraphIssue.notACycle("births")) { try graph.kind(of: ["births", "food"]) }
        #expect(throws: GraphIssue.notACycle("births")) { try graph.kind(of: ["births", "people", "births", "people"]) }
    }

    @Test func arcsSignsAndMarksStayApart() throws {
        let graph = try read(CausalGraph.self, "causal-loop"), scene = try CausalLoopLayout().layout(graph)
        #expect(scene.diagnostics.isEmpty && collisions(scene).isEmpty, "\(collisions(scene))")
        #expect(scene.nodes.count == graph.nodes.count + graph.loops.count)
        for (link, edge) in zip(graph.links, scene.edges) {
            let line = edge.sections[0].flattened(steps: 60), sign = try #require(edge.label).frame.center
            #expect(edge.arrows == .forward)
            let frame = try #require(edge.label).frame
            #expect(scene.edges.allSatisfy { other in let way = other.sections[0].flattened(steps: 60); return !zip(way, way.dropFirst()).contains { frame.crosses($0, $1) } }, "\(edge.id): a line runs through the sign")
            #expect(hypot(sign.x - edge.sections[0].end.x, sign.y - edge.sections[0].end.y) < hypot(sign.x - edge.sections[0].start.x, sign.y - edge.sections[0].start.y), "the sign belongs to the arrowhead")
            #expect(!scene.nodes.contains { node in node.id != link.source && node.id != link.target && line.contains { node.frame.insetBy(0.5).contains($0) } })
        }
        // There and back are two arcs with room between them.
        let there = scene.edges[0].sections[0].flattened(), back = scene.edges[1].sections[0].flattened()
        #expect(hypot(there[8].x - back[8].x, there[8].y - back[8].y) > 20)
    }

    @Test func linksWithoutALoopNeedNoMark() throws {
        let names = try ["a", "b", "c"].map { try node($0, 50, 20) }, sign = MeasuredLabel("+", width: 8, height: 14)
        let scene = try CausalLoopLayout().layout(.init(nodes: names, links: [("a", "b"), ("b", "a"), ("b", "c")].enumerated().map { .init(id: .init("l\($0)"), source: $1.0, target: $1.1, polarity: .same, sign: sign) }))
        #expect(scene.nodes.count == 3 && collisions(scene).isEmpty)
        #expect(scene.edges[0].sections[0].flattened()[8] != scene.edges[1].sections[0].flattened()[8])
    }
}
