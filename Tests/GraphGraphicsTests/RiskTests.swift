// SPDX-License-Identifier: Apache-2.0
import Foundation
@testable import GraphGraphicsCore
import Testing

private func read<Value: Decodable>(_ type: Value.Type, _ name: String) throws -> Value {
    try JSONDecoder().decode(type, from: Data(contentsOf: Example.directory.appendingPathComponent(name + ".json")))
}

private func mark(_ id: String) throws -> MeasuredNode { try .init(id: .init(id), label: "", width: 20, height: 20) }

/// Every box and text, and what of it lies on each other.
private func collisions(_ scene: GraphScene) -> [String] {
    let all = scene.nodes.map { ("node \($0.id)", $0.frame) } + scene.nodes.compactMap { node in node.caption.map { ("caption \(node.id)", $0.frame) } }
        + scene.edges.compactMap { edge in edge.label.map { ("label \(edge.id)", $0.frame) } }
    return all.indices.flatMap { a in all.indices.dropFirst(a + 1).filter { all[a].1.intersects(all[$0].1) }.map { "\(all[a].0) on \(all[$0].0)" } }
}

/// Lines through nodes, captions or labels that they don't belong to.
private func crossed(_ scene: GraphScene) -> [String] {
    scene.edges.flatMap { edge -> [String] in
        let points = edge.sections.flatMap { $0.flattened() }
        func hit(_ frame: GraphRect) -> Bool { zip(points, points.dropFirst()).contains { frame.insetBy(0.5).crosses($0, $1) } }
        return scene.nodes.filter { ($0.id != edge.source.nodeID && $0.id != edge.target.nodeID && hit($0.frame)) || $0.caption.map { hit($0.frame) } == true }.map { "\(edge.id) through \($0.id)" }
            + scene.edges.filter { $0.label.map { hit($0.frame) } == true }.map { "\(edge.id) through the label of \($0.id)" }
    }
}

@Suite struct DecisionTreeTests {
    @Test func valuesRollBackToTheFirstDecision() throws {
        let points = try read([DecisionPoint].self, "decision-tree"), values = try DecisionValues(points)
        // 0.5 · 160 + 0.3 · 60 + 0.2 · 0 − 40, and 0.6 · 70 + 0.4 · 25 − 10.
        #expect(values.expected["new"] == 58 && abs((values.expected["better"] ?? 0) - 42) < 1e-9 && values.expected["plan"] == 58)
        #expect(values.best == ["new", "ads"])
        #expect(try DecisionValues(points, lowest: true).best == ["wait", "stop"])
        // The captions of the example show the same numbers, and its thick lines the same choices.
        for point in points { #expect(point.node.caption?.text == values.expected[point.node.id].map { String(Int($0.rounded())) }) }
        #expect(Set(points.filter { $0.line != nil }.map(\.node.id)) == values.best)
    }

    @Test func wrongTreesAreRefused() throws {
        let start = try DecisionPoint(mark("a"), kind: .chance)
        func with(_ shares: Double?...) throws -> [DecisionPoint] { try [start] + shares.enumerated().map { try .init(mark("r\($0)"), kind: .result, parent: "a", probability: $1, value: 1) } }
        for points in try [with(0.5, 0.4), with(0.5, nil), with(1.5, -0.5)] { #expect(throws: GraphIssue.invalidProbability("a")) { try DecisionValues(points) } }
        #expect(try DecisionValues(with(0.1, 0.2, 0.7)).expected["a"].map { abs($0 - 1) < 1e-9 } == true)
        #expect(throws: GraphIssue.misplaced("a")) { try DecisionTreeLayout().layout([start]) }
        #expect(throws: GraphIssue.misplaced("a")) { try DecisionTreeLayout().layout([.init(mark("a"), kind: .result), .init(mark("b"), kind: .result, parent: "a")]) }
    }

    @Test func marksTextsAndLinesStayApart() throws {
        let points = try read([DecisionPoint].self, "decision-tree"), scene = try DecisionTreeLayout().layout(points)
        #expect(collisions(scene).isEmpty && crossed(scene).isEmpty, "\(collisions(scene)) \(crossed(scene))")
        let shapes = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.value.shape) })
        for point in points { #expect(shapes[point.node.id] == [.decision: .box, .chance: .circle, .result: .triangle][point.kind]) }
        var random = SplitMix(state: 3)
        for _ in 0..<20 {
            // A random tree: whoever has no children is a result.
            let parents = (0..<24).map { $0 == 0 ? nil : Int.random(in: 0..<$0, using: &random) }, inner = Set(parents.compactMap(\.self))
            let tree = try parents.enumerated().map { index, parent in
                let kind: DecisionPoint.Kind = !inner.contains(index) ? .result : index % 2 == 0 ? .decision : .chance
                let side = Double(Int.random(in: 14...40, using: &random))
                return try DecisionPoint(.init(id: .init("n\(index)"), label: "", width: side, height: side, caption: index % 3 == 0 ? nil : .init("123", width: Double(Int.random(in: 10...70, using: &random)), height: 15)),
                                         kind: kind, parent: parent.map { .init("n\($0)") }, branch: index % 4 == 1 ? nil : .init("text", width: Double(Int.random(in: 10...120, using: &random)), height: 15))
            }
            let scene = try DecisionTreeLayout().layout(tree)
            #expect(collisions(scene).isEmpty, "\(collisions(scene))")
            #expect(scene.edges.allSatisfy { edge in scene.nodes.first { $0.id == edge.target.nodeID }.map { abs($0.frame.x - edge.sections[0].end.x) < 1e-6 && abs($0.frame.center.y - edge.sections[0].end.y) < 1e-6 } == true })
        }
    }
}

@Suite struct FaultTreeTests {
    @Test func gatesCombineProbabilities() throws {
        let events = try read([FaultEvent].self, "fault-tree"), values = try FaultProbabilities(events).probability
        func near(_ id: NodeID, _ value: Double) -> Bool { abs((values[id] ?? -1) - value) < 1e-12 }
        #expect(near("lamps", 0.001) && near("ups", 1 - 0.95 * 0.98) && near("power", 0.01 * (1 - 0.95 * 0.98)))
        #expect(near("dark", 1 - (1 - 0.01 * 0.069) * (1 - 0.001) * (1 - 0.001)))
        #expect(throws: GraphIssue.invalidProbability("a")) { try FaultProbabilities([.init(mark("a"))]) }
    }

    @Test func everyEventWithCausesHasItsGate() throws {
        let events = try read([FaultEvent].self, "fault-tree"), scene = try FaultTreeLayout().layout(events)
        #expect(collisions(scene).isEmpty && crossed(scene).isEmpty, "\(collisions(scene)) \(crossed(scene))")
        let nodes = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0) })
        for event in events {
            guard let gate = event.gate else { continue }
            let symbol = try #require(nodes[.init("gate/" + event.node.id.rawValue)]), box = try #require(nodes[event.node.id])
            #expect(symbol.value.shape == (gate == .and ? .andGate : .orGate) && symbol.frame.y > box.frame.maxY)
            #expect(scene.edges.count { $0.source == .node(symbol.id) } == events.count { $0.parent == event.node.id })
            #expect(events.filter { $0.parent == event.node.id }.allSatisfy { nodes[$0.node.id]?.frame.y ?? 0 > symbol.frame.maxY })
        }
        let spoken = GraphInteraction(scene).accessibilityElements().first { $0.id == .node("gate/power") }
        #expect(spoken?.label == "No power" && spoken?.value == "And. Connects to Grid fails, Backup")
        #expect(throws: GraphIssue.misplaced("a")) { try FaultTreeLayout().layout([.init(mark("a"), gate: .or)]) }
        #expect(throws: GraphIssue.misplaced("a")) { try FaultTreeLayout().layout([.init(mark("a")), .init(mark("b"), parent: "a")]) }
    }
}

@Suite struct BowTieTests {
    @Test func barriersStandBetweenTheEventAndBothSides() throws {
        let input = try read(BowTie.self, "bow-tie"), scene = try BowTieLayout().layout(input)
        #expect(collisions(scene).isEmpty && crossed(scene).isEmpty, "\(collisions(scene)) \(crossed(scene))")
        let frames = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame) }), event = try #require(frames[input.event.id])
        for (paths, isThreat) in [(input.threats, true), (input.consequences, false)] {
            for path in paths {
                let row = try (isThreat ? [path.end] + path.barriers : path.barriers + [path.end]).map { try #require(frames[$0.id]) }
                #expect(Set(row.map { ($0.center.y * 1000).rounded() }).count == 1, "one level")
                #expect(zip(row, row.dropFirst()).allSatisfy { $0.maxX < $1.x })
                #expect(isThreat ? row.last!.maxX < event.x : row[0].x > event.maxX)
            }
            #expect(Set(paths.compactMap { frames[$0.end.id].map { ($0.center.x * 1000).rounded() } }).count == 1, "one column")
        }
        #expect(scene.edges.count == 6 + 11 && scene.edges.dropFirst().allSatisfy { $0.arrows == .forward })
        // Nothing is needed but the event.
        #expect(try BowTieLayout().layout(.init(event: input.event, threats: [.init(node("t"))], consequences: [])).edges.count == 1)
    }
}

@Suite struct TableGraphTests {
    @Test(arguments: ["entity-relationship", "data-lineage"]) func linesEndAtTheirRows(name: String) throws {
        let input = try read(TableGraph.self, name), scene = try TableGraphLayout().layout(input)
        #expect(scene.diagnostics.isEmpty && collisions(scene).isEmpty, "\(collisions(scene))")
        let owner = Dictionary(uniqueKeysWithValues: input.tables.flatMap { table in table.rows.map { ($0.id, table.id) } })
        let groups = Dictionary(uniqueKeysWithValues: scene.groups.map { ($0.id, $0.frame) }), rows = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame) })
        for (index, edge) in scene.edges.enumerated() {
            #expect(edge.sourceEnd == input.links[index].sourceEnd && edge.targetEnd == input.links[index].targetEnd && edge.line == input.links[index].line)
            for (endpoint, point) in [(edge.source, edge.sections[0].start), (edge.target, edge.sections[0].end)] {
                let row = try #require(endpoint.nodeID), table = try #require(owner[row].flatMap { groups[$0] })
                #expect(abs(point.y - (rows[row]?.center.y ?? 0)) < 1e-6 && min(abs(point.x - table.x), abs(point.x - table.maxX)) < 1e-6, "\(edge.id)")
            }
            let points = edge.sections[0].flattened(steps: 40)
            #expect(!scene.groups.contains { group in points.contains { group.frame.insetBy(0.5).contains($0) } }, "\(edge.id) crosses a table")
        }
        #expect(!scene.groups.indices.contains { a in scene.groups.indices.dropFirst(a + 1).contains { scene.groups[a].frame.intersects(scene.groups[$0].frame) } })
    }

    @Test func circlesWholeTablesAndGivenColumns() throws {
        func table(_ id: String) throws -> TableGraph.Table { .init(id: .init(id), title: .init(id, width: 20, height: 15), rows: try (0..<3).map { try node("\(id).\($0)", 70, 22) }) }
        let tables = try ["a", "b", "c", "d"].map(table)
        func link(_ id: String, _ a: GraphEndpoint, _ b: GraphEndpoint) -> TableGraph.Link { .init(id: .init(id), source: a, target: b, arrows: .forward, label: .init(id, width: 20, height: 14)) }
        let links = [link("1", .node("a.0"), .node("b.1")), link("2", .node("b.2"), .node("c.0")), link("3", .node("c.1"), .node("a.2")), link("4", .group("a"), .group("c")), link("5", .group("d"), .group("d")), link("6", .node("a.1"), .node("a.1"))]
        let scene = try TableGraphLayout().layout(.init(tables: tables, links: links))
        #expect(scene.edges.map(\.id) == links.map(\.id) && scene.edges.allSatisfy { !$0.sections.isEmpty && $0.label != nil })
        #expect(collisions(scene).isEmpty, "\(collisions(scene))")
        let given = try TableGraphLayout().layout(.init(tables: tables, links: links, columns: [["a", "c"], ["b"], ["d"]])), x = Dictionary(uniqueKeysWithValues: given.groups.map { ($0.id, $0.frame.x) })
        #expect(x["a"] == x["c"] && x["a"]! < x["b"]! && x["b"]! < x["d"]!)
        #expect(throws: GraphIssue.invalidRank("d")) { try TableGraphLayout().layout(.init(tables: tables, links: [], columns: [["a", "b", "c"]])) }
        #expect(throws: GraphIssue.missingNode("a.9")) { try TableGraphLayout().layout(.init(tables: tables, links: [link("x", .node("a.9"), .node("b.0"))])) }
        #expect(throws: GraphIssue.invalidID("a.0")) { try TableGraphLayout().layout(.init(tables: [tables[0], .init(id: "z", rows: tables[0].rows)], links: [])) }
    }

    /// Two relations between the same rows, or the same tables, are two lines. Both still end at their row.
    @Test(arguments: [2, 3, 6]) func parallelLinksStandSideBySide(count: Int) throws {
        let tables = try ["a", "b"].map { id in try TableGraph.Table(id: .init(id), title: .init(id, width: 20, height: 15), rows: (0..<2).map { try node("\(id).\($0)", 70, 22) }) }
        for (source, target) in [(GraphEndpoint.node("a.0"), GraphEndpoint.node("b.1")), (.group("a"), .group("b")), (.node("a.1"), .group("b"))] {
            let links = (0..<count).map { TableGraph.Link(id: .init("e\($0)"), source: $0 % 2 == 0 ? source : target, target: $0 % 2 == 0 ? target : source) }
            for columns in [nil, [["a", "b"]]] as [[[GroupID]]?] {
                let scene = try TableGraphLayout().layout(.init(tables: tables, links: links, columns: columns)), rows = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame) })
                var ways: Set<[GraphPoint]> = []
                for edge in scene.edges {
                    let points = edge.sections[0].flattened(), first = points[0], last = points[points.count - 1]
                    ways.insert(edge.source == source ? points : points.reversed())
                    for (end, point) in [(edge.source, first), (edge.target, last)] {
                        if let row = end.nodeID.flatMap({ rows[$0] }) { #expect(point.y > row.y && point.y < row.maxY, "\(edge.id)") }
                    }
                }
                #expect(ways.count == count, "\(source) to \(target)")
            }
        }
    }

    @Test func marksOfRelationsAreDrawnAndAnnounced() throws {
        for end in GraphEnd.allCases {
            let strokes = end.strokes(at: .init(x: 100, y: 50), from: .init(x: 40, y: 50)), points = strokes.flatMap { $0.flattened() }
            #expect(!strokes.isEmpty && points.allSatisfy { $0.x <= 100 && $0.x >= 100 - GraphEnd.length && abs($0.y - 50) <= 5 }, "\(end)")
            #expect(GraphVocabulary.english.ends[end] != nil && GraphVocabulary.german.ends[end] != nil)
        }
        let scene = try TableGraphLayout().layout(read(TableGraph.self, "entity-relationship"))
        let spoken = GraphInteraction(scene).accessibilityElements().first { $0.label == "places" }
        #expect(spoken?.value == "id: integer PK (one) to customer_id: integer FK (zero or many)")
        let routes = GraphDrawing(scene, style: .light).items.count { if case .route = $0.shape { $0.role == .edge } else { false } }
        #expect(routes > scene.edges.count * 3)
    }
}
