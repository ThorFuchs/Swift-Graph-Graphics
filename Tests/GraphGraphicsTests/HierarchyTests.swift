// SPDX-License-Identifier: Apache-2.0
import Foundation
@testable import GraphGraphicsCore
import Testing

private func read<Value: Decodable>(_ type: Value.Type, _ name: String) throws -> Value {
    try JSONDecoder().decode(type, from: Data(contentsOf: Example.directory.appendingPathComponent(name + ".json")))
}

/// Lines that pass through a node they don't belong to.
private func crossedNodes(_ scene: GraphScene) -> [String] {
    scene.edges.flatMap { edge in
        scene.nodes.filter { $0.id != edge.source.nodeID && $0.id != edge.target.nodeID }.compactMap { node in
            let box = node.frame.insetBy(0.5)
            let hit = edge.sections.contains { section in
                let points = section.flattened()
                return zip(points, points.dropFirst()).contains { box.crosses($0, $1) }
            }
            return hit ? "\(edge.id) through \(node.id)" : nil
        }
    }
}

/// Upright and level pieces of different edges that lie on each other, unless `allowed`.
private func sharedLines(_ scene: GraphScene, allowed: (GraphScene.Edge, GraphScene.Edge) -> Bool) -> [String] {
    func pieces(_ edge: GraphScene.Edge) -> [(upright: Bool, at: Double, low: Double, high: Double)] {
        edge.sections.flatMap { section in
            let points = section.flattened()
            return zip(points, points.dropFirst()).compactMap { a, b in
                if abs(a.x - b.x) < 0.01 { return (true, a.x, min(a.y, b.y), max(a.y, b.y)) }
                return abs(a.y - b.y) < 0.01 ? (false, a.y, min(a.x, b.x), max(a.x, b.x)) : nil
            }
        }
    }
    let all = scene.edges.map(pieces)
    return scene.edges.indices.flatMap { a in
        scene.edges.indices.dropFirst(a + 1).compactMap { b in
            guard !allowed(scene.edges[a], scene.edges[b]) else { return nil }
            let shared = all[a].contains { p in all[b].contains { q in p.upright == q.upright && abs(p.at - q.at) < 1 && min(p.high, q.high) - max(p.low, q.low) > 1 } }
            return shared ? "\(scene.edges[a].id) on \(scene.edges[b].id)" : nil
        }
    }
}

private func disjointGroups(_ scene: GraphScene) -> Bool {
    scene.groups.indices.allSatisfy { a in
        scene.groups.indices.dropFirst(a + 1).allSatisfy { scene.groups[a].parent != scene.groups[$0].parent || !scene.groups[a].frame.intersects(scene.groups[$0].frame) }
    }
}

private func holds(_ outer: GraphRect, _ inner: GraphRect) -> Bool {
    inner.x >= outer.x - 1e-6 && inner.y >= outer.y - 1e-6 && inner.maxX <= outer.maxX + 1e-6 && inner.maxY <= outer.maxY + 1e-6
}

@Suite struct TournamentTests {
    /// A tournament with `2 ^ rounds` sides. The first `decided` matches have a winner.
    private func tournament(rounds: Int, decided: Int, seed: UInt64 = 1) throws -> [TournamentMatch] {
        var random = SplitMix(state: seed), result: [TournamentMatch] = []
        for round in 0..<rounds {
            for number in 0..<(1 << (rounds - 1 - round)) {
                let id = "r\(round)m\(number)"
                result.append(.init(id: .init(id), label: .init(id, width: 40, height: 15), first: try node(id + "a", Double(Int.random(in: 40...140, using: &random)), 24),
                                    second: try node(id + "b", Double(Int.random(in: 40...140, using: &random)), 24),
                                    winner: result.count < decided ? (Bool.random(using: &random) ? .first : .second) : nil,
                                    next: round + 1 < rounds ? .init("r\(round + 1)m\(number / 2)") : nil))
            }
        }
        return result
    }

    @Test(arguments: [0, 5, 15]) func roundsAreColumnsAndWinnersLeadOn(decided: Int) throws {
        let matches = try tournament(rounds: 4, decided: decided), scene = try TournamentBracketLayout().layout(matches)
        #expect(scene.nodes.count == 30 && scene.groups.count == 15 && scene.edges.count == 14)
        #expect(overlaps(scene).isEmpty && disjointGroups(scene) && crossedNodes(scene).isEmpty)
        #expect(sharedLines(scene) { _, _ in false }.isEmpty)
        let frames = Dictionary(uniqueKeysWithValues: scene.groups.map { ($0.id, $0.frame) })
        for match in matches {
            let own = try #require(frames[match.id])
            for id in [match.first.id, match.second.id] {
                #expect(try holds(own, #require(scene.nodes.first { $0.id == id }).frame))
            }
            if let next = match.next { #expect(try own.maxX < #require(frames[next]).x) }
        }
        for edge in scene.edges {
            // An open match leads on as a whole, a decided one from the winner's row.
            let match = try #require(matches.first { "next/" + $0.id.rawValue == edge.id.rawValue })
            let winner = match.winner.map { $0 == .first ? match.first.id : match.second.id }
            #expect(edge.source == (winner.map { .node($0) } ?? .group(match.id)))
            #expect((edge.line != nil) == (winner != nil))
        }
    }

    @Test func aWinnerCanTakeAChosenSide() throws {
        func match(_ id: String, next: GroupID?, side: TournamentMatch.Side? = nil) throws -> TournamentMatch {
            .init(id: .init(id), first: try node(id + "1"), second: try node(id + "2"), next: next, nextSide: side)
        }
        let scene = try TournamentBracketLayout().layout([match("a", next: "f", side: .second), match("b", next: "f"), match("f", next: nil)])
        #expect(scene.edges.map(\.target) == [.node("f2"), .node("f1")])
        // No crossing: the match for the lower side stands below.
        #expect(try #require(scene.groups.first { $0.id == "a" }).frame.y > #require(scene.groups.first { $0.id == "b" }).frame.y)
        #expect(throws: GraphIssue.crowdedMatch("f")) {
            _ = try TournamentBracketLayout().layout([match("a", next: "f", side: .first), match("b", next: "f", side: .first), match("f", next: nil)])
        }
        #expect(throws: GraphIssue.crowdedMatch("f")) {
            _ = try TournamentBracketLayout().layout([match("a", next: "f"), match("b", next: "f"), match("c", next: "f"), match("f", next: nil)])
        }
    }

    @Test func rejectsWhatIsNoTournament() throws {
        func match(_ id: String, next: GroupID?) throws -> TournamentMatch { .init(id: .init(id), first: try node(id + "1"), second: try node(id + "2"), next: next) }
        let layout = TournamentBracketLayout()
        #expect(throws: GraphIssue.emptyTree) { _ = try layout.layout([]) }
        #expect(throws: GraphIssue.multipleRoots("a", "b")) { _ = try layout.layout([match("a", next: nil), match("b", next: nil)]) }
        #expect(throws: GraphIssue.missingGroup("x")) { _ = try layout.layout([match("a", next: "x")]) }
        #expect(throws: GraphIssue.cycle("a")) { _ = try layout.layout([match("a", next: "b"), match("b", next: "a"), match("f", next: nil)]) }
        #expect(throws: GraphIssue.invalidID("a")) { _ = try layout.layout([match("a", next: nil), match("a", next: nil)]) }
    }

    @Test func exampleNamesTheWinners() throws {
        let scene = try TournamentBracketLayout().layout(read([TournamentMatch].self, "tournament-bracket"))
        #expect(scene.edges.count { $0.line != nil } == 5)
        let words = GraphInteraction(scene).accessibilityElements(.german)
        #expect(words.first { $0.id == .node("Q1/first") }?.value == "Sieger. In Gruppe Quarter-final 1 · 3 : 1. Verbunden mit Otters")
    }
}

@Suite struct StructuredDataTests {
    @Test func everyPartIsARowAndContentHasACard() throws {
        let parts = try read([DataPart].self, "structured-data"), scene = try StructuredDataLayout().layout(parts)
        #expect(scene.nodes.count == parts.count && scene.groups.map(\.id) == ["book", "author", "publisher", "address", "tags"])
        #expect(scene.edges.map(\.source) == scene.groups.map { .node(.init($0.id.rawValue)) })
        #expect(scene.nodes.first { $0.id == "city" }?.value.group == "address")
        #expect(scene.nodes.first { $0.id == "reviews" }?.value.group == "book")
    }

    @Test(arguments: 1...12) func randomRecordsHaveNoFaults(seed: UInt64) throws {
        let items = try randomTree(60, seed: seed), scene = try StructuredDataLayout().layout(items.map { .init($0.node, parent: $0.parent) })
        #expect(scene.nodes.count == 60 && overlaps(scene).isEmpty && disjointGroups(scene) && crossedNodes(scene).isEmpty)
        let groups = Dictionary(uniqueKeysWithValues: scene.groups.map { ($0.id, $0.frame) }), nodes = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0) })
        for item in items {
            let node = try #require(nodes[item.node.id])
            #expect(node.value.group?.rawValue == item.parent?.rawValue)
            if let group = node.value.group { #expect(try holds(#require(groups[group]), node.frame)) }
        }
        // Rows in one card keep their order and share their width.
        for card in Dictionary(grouping: scene.nodes.filter { $0.value.group != nil }, by: { $0.value.group }).values {
            let order = card.sorted { $0.frame.y < $1.frame.y }.compactMap { Int($0.id.rawValue.dropFirst()) }
            #expect(order == order.sorted() && Set(card.map(\.value.width)).count == 1)
        }
    }

    @Test func aSingleValueIsARecord() throws {
        let scene = try StructuredDataLayout().layout([.init(node("a"))])
        #expect(scene.nodes.count == 1 && scene.groups.isEmpty && scene.edges.isEmpty)
        #expect(throws: GraphIssue.emptyTree) { _ = try StructuredDataLayout().layout([]) }
    }
}

@Suite struct CauseEffectTests {
    @Test(arguments: 1...20) func randomCausesHaveNoFaults(seed: UInt64) throws {
        let items = try randomTree(Int(seed) * 4, seed: seed), scene = try CauseEffectLayout().layout(items)
        #expect(scene.nodes.map(\.value.width).sorted() == items.map(\.node.width).sorted())
        #expect(overlaps(scene).isEmpty, "\(overlaps(scene))")
        #expect(crossedNodes(scene).isEmpty, "\(crossedNodes(scene))")
        let effect = scene.nodes[0].frame
        #expect(scene.nodes.dropFirst().allSatisfy { $0.frame.maxX < effect.x })
        // Exactly one arrow, into the effect.
        let arrows = scene.edges.filter { $0.arrows != .none }
        #expect(arrows.count == (items.count > 1 ? 1 : 0))
        for arrow in arrows { #expect(arrow.sections.last?.end == .init(x: effect.x, y: effect.center.y)) }
    }

    @Test func groupsAlternate() throws {
        let scene = try CauseEffectLayout().layout(read([TreeItem].self, "cause-effect")), spine = scene.nodes[0].frame.center.y
        let groups = try ["Track", "Trains", "People", "Weather", "Timetable"].map { id in try #require(scene.nodes.first { $0.id.rawValue == id }).frame.center }
        #expect(groups.map { $0.y < spine } == [true, false, true, false, true])
        #expect(groups[0].x < groups[2].x && groups[2].x < groups[4].x && groups[1].x < groups[3].x)
    }
}

@Suite struct ContainmentTests {
    @Test(arguments: 1...12) func randomBoxesNest(seed: UInt64) throws {
        let items = try randomTree(80, seed: seed), scene = try ContainmentLayout().layout(items)
        let parents = Set(items.compactMap(\.parent))
        #expect(scene.groups.count == parents.count && scene.nodes.count == 80 - parents.count)
        #expect(overlaps(scene).isEmpty && disjointGroups(scene))
        let groups = Dictionary(uniqueKeysWithValues: scene.groups.map { ($0.id, $0) })
        for group in scene.groups {
            let title = try #require(group.label).frame
            #expect(holds(group.frame, title))
            if let parent = group.parent { #expect(try holds(#require(groups[parent]).frame, group.frame)) }
            #expect(!scene.nodes.contains { $0.frame.intersects(title) } && !scene.groups.contains { $0.parent == group.id && $0.frame.intersects(title) })
        }
        for node in scene.nodes { if let group = node.value.group { #expect(try holds(#require(groups[group]).frame, node.frame)) } }
    }

    @Test func severalOutermostBoxes() throws {
        let scene = try ContainmentLayout().layout([.init(node("all")), .init(node("b")), .init(node("c"), parent: "b")])
        #expect(scene.nodes.map(\.id) == ["all", "c"] && scene.groups.map(\.id) == ["b"])
        #expect(throws: GraphIssue.emptyTree) { _ = try ContainmentLayout().layout([]) }
        #expect(throws: GraphIssue.missingNode("x")) { _ = try ContainmentLayout().layout([.init(node("a"), parent: "x")]) }
        #expect(throws: GraphIssue.cycle("a")) { _ = try ContainmentLayout().layout([.init(node("a"), parent: "b"), .init(node("b"), parent: "a")]) }
    }

    @Test func rowsAimForTheWantedShape() throws {
        let items = try (0..<60).map { TreeItem(try node("n\($0)", 80, 26)) }
        for aspect in [0.5, 1, 2.5] {
            let scene = try ContainmentLayout(aspect: aspect).layout(items)
            #expect(scene.width / scene.height > aspect / 1.6 && scene.width / scene.height < aspect * 1.6)
        }
    }
}

@Suite struct ProcessCycleTests {
    private func ring(_ count: Int, labels: Bool, seed: UInt64 = 3) throws -> MeasuredGraph {
        var random = SplitMix(state: seed)
        return try MeasuredGraph(
            nodes: (0..<count).map { index in
                try .init(id: .init("s\(index)"), label: "", width: Double(Int.random(in: 30...180, using: &random)), height: Double(Int.random(in: 20...70, using: &random)),
                          shape: GraphNodeShape.allCases[index % 4])
            },
            edges: (0..<count).map { .init(id: .init("e\($0)"), source: .node(.init("s\($0)")), target: .node(.init("s\(($0 + 1) % count)")),
                                           label: labels ? .init("then", width: Double(Int.random(in: 20...150, using: &random)), height: 15) : nil) })
    }

    @Test(arguments: [2, 3, 5, 8, 20], [true, false]) func arcsJoinTheStepsInOrder(count: Int, clockwise: Bool) throws {
        let graph = try ring(count, labels: true), scene = try ProcessCycleLayout(clockwise: clockwise).layout(graph)
        #expect(scene.nodes.map(\.value) == graph.nodes && scene.edges.map(\.id) == graph.edges.map(\.id))
        #expect(overlaps(scene).isEmpty && crossedNodes(scene).isEmpty)
        let labels = scene.edges.compactMap(\.label?.frame)
        #expect(labels.count == count && !labels.contains { label in scene.nodes.contains { $0.frame.intersects(label) } })
        let centers = scene.nodes.map(\.frame.center), middle = GraphPoint(x: centers.map(\.x).reduce(0, +) / Double(count), y: centers.map(\.y).reduce(0, +) / Double(count))
        for (index, a) in centers.enumerated() where count > 2 {
            let b = centers[(index + 1) % count]
            // With y down, a positive cross product turns clockwise.
            #expect(((a.x - middle.x) * (b.y - middle.y) - (a.y - middle.y) * (b.x - middle.x) > 0) == clockwise)
        }
        for edge in scene.edges {
            let nodes = scene.nodes.filter { $0.id == edge.source.nodeID || $0.id == edge.target.nodeID }
            for point in [edge.sections[0].start, edge.sections[0].end] {
                #expect(nodes.contains { $0.outline.contains(.init(x: point.x + ($0.frame.center.x - point.x) * 0.02, y: point.y + ($0.frame.center.y - point.y) * 0.02)) && !$0.frame.insetBy(1).contains(point) || $0.value.shape != .box })
            }
        }
    }

    @Test func rejectsWhatIsNoCycle() throws {
        func graph(_ pairs: [(String, String)]) throws -> MeasuredGraph {
            try .init(nodes: ["a", "b", "c", "d"].map { try node($0) }, edges: pairs.enumerated().map { .init(id: .init("\($0)"), source: .node(.init($1.0)), target: .node(.init($1.1))) })
        }
        let layout = ProcessCycleLayout()
        #expect(throws: GraphIssue.notACycle("d")) { _ = try layout.layout(graph([("a", "b"), ("b", "c"), ("c", "d")])) }
        #expect(throws: GraphIssue.notACycle("a")) { _ = try layout.layout(graph([("a", "b"), ("a", "c")])) }
        #expect(throws: GraphIssue.notACycle("c")) { _ = try layout.layout(graph([("a", "b"), ("b", "a"), ("c", "d"), ("d", "c")])) }
        #expect(throws: GraphIssue.notACycle("b")) { _ = try layout.layout(graph([("a", "b"), ("b", "c"), ("c", "d"), ("d", "b")])) }
    }
}

@Suite struct OrganizationChartTests {
    private func random(_ count: Int, seed: UInt64) throws -> OrganizationChart {
        var random = SplitMix(state: seed)
        let items = try randomTree(count, seed: seed), managers = Set(items.compactMap(\.parent))
        return OrganizationChart(items.map { item in
            .init(item.node, manager: item.parent, isAssistant: item.parent != nil && !managers.contains(item.node.id) && Int.random(in: 0..<4, using: &random) == 0)
        })
    }

    @Test(arguments: 1...12, [true, false]) func randomChartsHaveNoFaults(seed: UInt64, stacked: Bool) throws {
        let chart = try random(50, seed: seed), scene = try OrganizationChartLayout(stacksTeams: stacked).layout(chart)
        #expect(scene.nodes.count == 50 && scene.edges.count == 49)
        #expect(overlaps(scene).isEmpty, "\(overlaps(scene))")
        #expect(crossedNodes(scene).isEmpty, "\(crossedNodes(scene))")
        #expect(sharedLines(scene) { $0.source == $1.source }.isEmpty)
        let frames = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame) })
        for item in chart.items {
            guard let manager = item.manager else { continue }
            #expect(try #require(frames[item.node.id]).y > #require(frames[manager]).maxY)
        }
    }

    @Test func assistantsStandBesideTheLine() throws {
        let scene = try OrganizationChartLayout().layout(read(OrganizationChart.self, "organization-chart"))
        func frame(_ id: NodeID) throws -> GraphRect { try #require(scene.nodes.first { $0.id == id }).frame }
        let head = try frame("Mira Sand"), left = try frame("Ole Brandt"), right = try frame("Ida Voss")
        #expect(left.maxX < head.center.x && right.x > head.center.x && left.center.y == right.center.y)
        #expect(try left.maxY < frame("Lea Horn").y)
        #expect(scene.nodes.map(\.id).prefix(3) == ["Mira Sand", "Ole Brandt", "Ida Voss"], "assistants are read after their manager")
        // The second line is dashed, the others follow the style.
        #expect(scene.edges.filter { $0.line != nil }.map(\.id) == ["design-apps"] && scene.edges.last?.line == .dashed)
    }

    @Test func rejectsAssistantsWithReports() throws {
        let head = OrganizationItem(try node("a")), helper = OrganizationItem(try node("b"), manager: "a", isAssistant: true)
        #expect(throws: GraphIssue.assistantWithReports("b")) { _ = try OrganizationChartLayout().layout(.init([head, helper, .init(node("c"), manager: "b")])) }
        #expect(throws: GraphIssue.assistantWithReports("a")) { _ = try OrganizationChartLayout().layout(.init([.init(node("a"), isAssistant: true)])) }
        #expect(throws: GraphIssue.missingNode("x")) {
            _ = try OrganizationChartLayout().layout(.init([head], secondLines: [.init(id: "e", source: .node("a"), target: .node("x"))]))
        }
    }
}

@Suite struct FamilyTreeTests {
    private func union(_ number: Int) throws -> MeasuredNode { try .init(id: .init("u\(number)"), label: "", width: 30, height: 20, shape: .capsule) }

    /// Several generations with partners from outside, second partners, single parents and partners with parents of their own.
    private func family(_ count: Int, seed: UInt64) throws -> FamilyTree {
        var random = SplitMix(state: seed), people: [MeasuredNode] = [], families: [Family] = [], open: [Int] = []
        func person() throws -> NodeID {
            let id = "p\(people.count)"
            people.append(try node(id, Double(Int.random(in: 40...110, using: &random)), Double(Int.random(in: 20...50, using: &random))))
            return .init(id)
        }
        _ = try person()
        open.append(0)
        while people.count < count, !open.isEmpty {
            let parent = people[open.removeFirst()].id
            for _ in 0..<(Int.random(in: 0..<5, using: &random) == 0 ? 3 : 1) {
                let single = Int.random(in: 0..<6, using: &random) == 0
                let partner = single ? nil : try person()
                let children = try (0..<Int.random(in: 1...4, using: &random)).map { _ in try person() }
                if let partner {
                    families.append(.init(parent, partner, union: try union(families.count), children: children))
                    if Int.random(in: 0..<3, using: &random) == 0 {
                        // The partner's own parents.
                        let (a, b) = (try person(), try person())
                        families.append(.init(a, b, union: try union(families.count), children: [partner]))
                    }
                } else { families.append(.init(parent, children: children)) }
                open += children.compactMap { id in people.firstIndex { $0.id == id } }
            }
        }
        return .init(people: people, families: families)
    }

    @Test(arguments: 1...40) func randomFamiliesHaveNoFaults(seed: UInt64) throws {
        let input = try family(12 + Int(seed) * 2, seed: seed), scene = try FamilyTreeLayout().layout(input)
        #expect(Set(scene.nodes.map(\.id)) == Set(input.people.map(\.id) + input.families.compactMap(\.union?.id)))
        #expect(overlaps(scene).isEmpty, "\(overlaps(scene))")
        #expect(crossedNodes(scene).isEmpty, "\(crossedNodes(scene))")
        let shared = sharedLines(scene) { $0.source == $1.source }
        #expect(shared.isEmpty, "\(shared)")
        let frames = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame) })
        for family in input.families {
            for child in family.children { for parent in family.partners { #expect(try #require(frames[parent]).maxY < #require(frames[child]).y) } }
            if family.partners.count == 2 { #expect(try abs(#require(frames[family.partners[0]]).center.y - #require(frames[family.partners[1]]).center.y) < 1e-6) }
        }
        #expect(try FamilyTreeLayout().layout(input) == scene, "repeated layouts are identical")
    }

    @Test func siblingsKeepTheirOrderAndParentsStandInTheMiddle() throws {
        let children = try (0..<5).map { try node("c\($0)", 60 + Double($0) * 10) }
        let scene = try FamilyTreeLayout().layout(.init(people: [node("a"), node("b")] + children, families: [.init("a", "b", union: union(0), children: children.map(\.id))]))
        let x = scene.nodes.filter { $0.id.rawValue.hasPrefix("c") }.map(\.frame.center.x)
        #expect(x == x.sorted())
        let mark = try #require(scene.nodes.first { $0.id == "u0" }).frame.center.x
        #expect(abs(mark - (x[0] + x[4]) / 2) < 0.5)
    }

    @Test func aPartnerFromALaterGenerationPullsTheRowDown() throws {
        // Someone marries a niece of the partner's: the line of the parents passes a generation.
        let people = try ["a", "b", "c", "d", "e", "f", "g"].map { try node($0, 60) }
        let scene = try FamilyTreeLayout().layout(.init(people: people, families: [
            .init("a", "b", union: union(0), children: ["c", "d"]), .init("c", children: ["e"]), .init("d", "e", union: union(1), children: ["f", "g"]),
        ]))
        #expect(overlaps(scene).isEmpty && crossedNodes(scene).isEmpty)
        let frames = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame) })
        #expect(try #require(frames["d"]).y == #require(frames["e"]).y)
    }

    @Test func rejectsImpossibleFamilies() throws {
        let people = try ["a", "b", "c"].map { try node($0) }, layout = FamilyTreeLayout()
        func check(_ issue: GraphIssue, _ families: [Family]) { #expect(throws: issue) { _ = try layout.layout(.init(people: people, families: families)) } }
        check(.invalidFamily("a"), [.init("a", "a", union: try! union(0))])
        check(.invalidFamily("c"), [.init("a", children: ["c"]), .init("b", children: ["c"])])
        check(.invalidFamily("a"), [.init("a", children: ["b"]), .init("b", children: ["a"])])
        check(.invalidFamily("b"), [.init("a", "b", union: try! union(0)), .init("a", children: ["b"])])
        check(.missingNode("x"), [.init("a", children: ["x"])])
        #expect(try layout.layout(.init(people: people, families: [])).nodes.count == 3)
    }
}
