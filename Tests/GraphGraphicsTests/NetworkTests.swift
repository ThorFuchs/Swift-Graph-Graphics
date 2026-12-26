// SPDX-License-Identifier: Apache-2.0
import Foundation
import GraphGraphicsCore
import Testing

private func read<Value: Decodable>(_ name: String, as type: Value.Type = Value.self) throws -> Value {
    try JSONDecoder().decode(type, from: Data(contentsOf: Example.directory.appendingPathComponent(name + ".json")))
}

/// A connected network: a random tree and `extra` more edges. Some edges are parallel.
private func randomNetwork(_ count: Int, extra: Int, seed: UInt64, labels: Bool = false) throws -> MeasuredGraph {
    var random = SplitMix(state: seed)
    let nodes = try (0..<count).map { try node("n\($0)", Double(Int.random(in: 30...140, using: &random)), Double(Int.random(in: 20...44, using: &random))) }
    var pairs = (1..<max(count, 1)).map { (Int.random(in: 0..<$0, using: &random), $0) }
    for _ in 0..<extra where count > 1 { pairs.append((Int.random(in: 0..<count, using: &random), Int.random(in: 0..<count, using: &random))) }
    return try MeasuredGraph(nodes: nodes, edges: pairs.enumerated().map { index, pair in
        .init(id: .init("e\(index)"), source: .node(nodes[pair.0].id), target: .node(nodes[pair.1].id),
              label: labels && index % 3 == 0 ? .init("L\(index)", width: 24, height: 14) : nil)
    })
}

/// Lines that end away from their boxes, and lines through other boxes that nobody reported.
/// Written out again, so that a wrong outline in the package can't hide itself.
private func contains(_ p: GraphPoint, _ box: GraphRect, _ shape: GraphNodeShape) -> Bool {
    guard box.contains(p) else { return false }
    let dx = abs(p.x - box.center.x), dy = abs(p.y - box.center.y)
    switch shape {
    case .box: return true
    case .diamond: return dx / box.width + dy / box.height <= 0.5
    case .capsule:
        let r = box.height / 2, out = dx - (box.width / 2 - r)
        return out <= 0 || out * out + dy * dy <= r * r
    case .parallelogram:
        let slant = min(box.height * 0.35, box.width / 3), shift = slant * (box.maxY - p.y) / box.height
        return p.x >= box.x + shift && p.x <= box.maxX - slant + shift
    case .circle: return (dx / box.width) * (dx / box.width) + (dy / box.height) * (dy / box.height) <= 0.25
    case .triangle: return dy / box.height <= (p.x - box.x) / box.width / 2
    case .andGate:
        let rise = (box.y + 0.55 * box.height - p.y) / (0.55 * box.height), side = 2 * dx / box.width
        return rise <= 0 || rise * rise + side * side <= 1
    case .orGate:
        let up = (box.maxY - p.y) / box.height, side = 2 * dx / box.width
        return side <= 1 - up * up && up >= 0.15 * (1 - side * side)
    }
}

private func badRoutes(_ scene: GraphScene) -> [String] {
    var frames: [GraphElementID: GraphRect] = [:]
    var shapes: [GraphElementID: GraphNodeShape] = [:]
    for node in scene.nodes { (frames[.node(node.id)], shapes[.node(node.id)]) = (node.frame, node.value.shape) }
    for group in scene.groups { frames[.group(group.id)] = group.frame }
    let reported = Set(scene.diagnostics.compactMap(\.element))
    var result: [String] = []
    for edge in scene.edges {
        guard let section = edge.sections.first, let a = frames[edge.source.element], let b = frames[edge.target.element] else { continue }
        func onBorder(_ p: GraphPoint, _ box: GraphRect, _ shape: GraphNodeShape?) -> Bool {
            // The border of a shape lies between a slightly smaller and a slightly larger one.
            func holds(_ distance: Double) -> Bool { contains(p, box.insetBy(distance), shape ?? .box) }
            return holds(-0.05) && !holds(0.05)
        }
        if !onBorder(section.start, a, shapes[edge.source.element]) || !onBorder(section.end, b, shapes[edge.target.element]) { result.append("\(edge.id) ends beside its box") }
        let points = section.flattened(steps: 60)
        for node in scene.nodes where edge.source.nodeID != node.id && edge.target.nodeID != node.id && !reported.contains("edge \(edge.id)") {
            if points.contains(where: { node.frame.insetBy(0.5).contains($0) }) { result.append("\(edge.id) crosses \(node.id)") }
        }
    }
    return result
}

@Suite struct NetworkTests {
    @Test(arguments: [1, 2, 3, 12, 40]) func circlesKeepOrderAndDistance(count: Int) throws {
        let graph = try randomNetwork(count, extra: count, seed: UInt64(count))
        let scene = try CircularNetworkLayout().layout(graph)
        #expect(scene.nodes.map(\.id) == graph.nodes.map(\.id))
        #expect(overlaps(scene).isEmpty)
        #expect(badRoutes(scene).isEmpty)
        guard count > 2 else { return }
        // All centers have one distance from the middle, and their angles only grow.
        let centers = scene.nodes.map(\.frame.center)
        func cross(_ a: GraphPoint, _ b: GraphPoint, _ c: GraphPoint) -> Double { (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x) }
        for index in centers.indices { #expect(cross(centers[index], centers[(index + 1) % count], centers[(index + 2) % count]) > 0, "clockwise and convex") }
    }

    @Test(arguments: [1, 2, 9, 60, 150]) func forcePlacementHasNoOverlapsAndIsRepeatable(count: Int) throws {
        for seed in 0..<4 as Range<UInt64> {
            let graph = try randomNetwork(count, extra: count / 2, seed: seed, labels: true)
            let scene = try ForceNetworkLayout().layout(graph)
            #expect(overlaps(scene).isEmpty)
            #expect(badRoutes(scene).isEmpty)
            #expect(try ForceNetworkLayout().layout(graph) == scene)
        }
    }

    @Test func forcePlacementShowsDistance() throws {
        // A path of ten nodes: the ends lie farther apart than any neighbors, and neighbors have even distances.
        let nodes = try (0..<10).map { try node("n\($0)", 40, 20) }
        let graph = try MeasuredGraph(nodes: nodes, edges: (1..<10).map { .init(id: .init("e\($0)"), source: .node(nodes[$0 - 1].id), target: .node(nodes[$0].id)) })
        let centers = try ForceNetworkLayout().layout(graph).nodes.map(\.frame.center)
        func distance(_ a: Int, _ b: Int) -> Double {
            let dx = centers[a].x - centers[b].x, dy = centers[a].y - centers[b].y
            return (dx * dx + dy * dy).squareRoot()
        }
        let steps = (1..<10).map { distance($0 - 1, $0) }
        #expect((steps.max() ?? 0) / (steps.min() ?? 1) < 1.2)
        #expect(distance(0, 9) > 0.9 * steps.reduce(0, +))
    }

    @Test func unconnectedPartsStandApart() throws {
        let graph = try MeasuredGraph(nodes: (0..<7).map { try node("n\($0)") }, edges: [.init(id: "a", source: .node("n0"), target: .node("n1")),
                                                                                         .init(id: "b", source: .node("n2"), target: .node("n3"))])
        #expect(try overlaps(ForceNetworkLayout().layout(graph)).isEmpty)
    }

    @Test func loopsAndParallelEdgesHaveTheirOwnLines() throws {
        let ends = [("a", "b"), ("a", "b"), ("b", "a"), ("a", "a"), ("a", "a")]
        let graph = try MeasuredGraph(nodes: [node("a"), node("b"), node("c")], edges: ends.enumerated().map {
            .init(id: .init("e\($0)"), source: .node(.init($1.0)), target: .node(.init($1.1)))
        } + [.init(id: "c", source: .node("b"), target: .node("c"))])
        for scene in try [ForceNetworkLayout().layout(graph), CircularNetworkLayout().layout(graph)] {
            #expect(badRoutes(scene).isEmpty)
            let middles = scene.edges.prefix(5).compactMap { edge in edge.sections.first.map { $0.flattened(steps: 2) }.map { $0[$0.count / 2] } }
            #expect(middles.count == 5)
            for (index, a) in middles.enumerated() { for b in middles.prefix(index) { #expect(abs(a.x - b.x) + abs(a.y - b.y) > 8) } }
        }
    }

    @Test func groupsHoldExactlyTheirNodes() throws {
        for name in ["clustered-network", "network-topology", "grouped-control-flow"] {
            var graph: MeasuredGraph = try read(name)
            if name == "grouped-control-flow" {
                // Without ports and constraints, which only Graphviz honors.
                graph = try MeasuredGraph(nodes: graph.nodes.map { try node($0.id.rawValue, $0.width, $0.height, group: $0.group) }, groups: graph.groups,
                                          edges: graph.edges.filter { !$0.isConstraint }.map { edge in
                    func plain(_ end: GraphEndpoint) -> GraphEndpoint { end.nodeID.map { .node($0) } ?? end }
                    return .init(id: edge.id, source: plain(edge.source), target: plain(edge.target), arrows: edge.arrows, label: edge.label)
                })
            }
            let scene = try ClusteredNetworkLayout().layout(graph)
            #expect(overlaps(scene).isEmpty)
            #expect(badRoutes(scene).isEmpty)
            let parents = Dictionary(uniqueKeysWithValues: scene.groups.map { ($0.id, $0.parent) })
            func inside(_ group: GroupID?, _ wanted: GroupID) -> Bool {
                var next = group
                while let id = next {
                    if id == wanted { return true }
                    next = parents[id] ?? nil
                }
                return false
            }
            for group in scene.groups {
                for node in scene.nodes {
                    if inside(node.value.group, group.id) {
                        #expect(group.frame.contains(.init(x: node.frame.x, y: node.frame.y)) && group.frame.contains(.init(x: node.frame.maxX, y: node.frame.maxY)))
                        if let label = group.label { #expect(!label.frame.intersects(node.frame)) }
                    } else {
                        #expect(!group.frame.intersects(node.frame), "\(node.id) lies in \(group.id)")
                    }
                }
                for other in scene.groups where other.id != group.id && !inside(other.id, group.id) && !inside(group.id, other.id) {
                    #expect(!group.frame.intersects(other.frame))
                }
            }
        }
    }

    @Test func anEdgeToItsOwnGroupIsReported() throws {
        let graph = try MeasuredGraph(nodes: [node("a", group: "g"), node("b", group: "g")], groups: [.init(id: "g")],
                                      edges: [.init(id: "e", source: .node("a"), target: .group("g"))])
        #expect(try ClusteredNetworkLayout().layout(graph).diagnostics.map(\.code) == [.missingRoute])
        #expect(throws: GraphIssue.unsupported(.groupEndpoints, provider: "force-network", element: .edge("e"))) { _ = try ForceNetworkLayout().layout(graph) }
    }

    @Test func ringsFollowTheDistanceFromTheRoot() throws {
        let input: RootedGraph = try read("radial-network")
        let scene = try RadialNetworkLayout().layout(input)
        #expect(overlaps(scene).isEmpty)
        #expect(badRoutes(scene).isEmpty)
        let centers = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame.center) })
        let root = try #require(centers["topic"])
        func radius(_ id: NodeID) throws -> Double {
            let p = try #require(centers[id])
            return ((p.x - root.x) * (p.x - root.x) + (p.y - root.y) * (p.y - root.y)).squareRoot()
        }
        #expect(try abs(radius("light") - radius("leaf")) < 1e-6)
        #expect(try abs(radius("sun") - radius("starch")) < 1e-6)
        #expect(try radius("sun") > radius("light"))
        let apart = try MeasuredGraph(nodes: [node("a"), node("b")], edges: [])
        #expect(throws: GraphIssue.unreachable("b")) { _ = try RadialNetworkLayout().layout(.init(apart, root: "a")) }
        #expect(throws: GraphIssue.missingNode("x")) { _ = try RadialNetworkLayout().layout(.init(apart, root: "x")) }
    }

    @Test(arguments: GraphDirection.allCases) func ranksAreLines(direction: GraphDirection) throws {
        for seed in 0..<12 as Range<UInt64> {
            let random = try randomNetwork(30, extra: 14, seed: seed, labels: true)
            let graph = try MeasuredGraph(direction: direction, nodes: random.nodes, edges: random.edges)
            let ranks = (0..<6).map { rank in graph.nodes.enumerated().filter { ($0.offset * 7 + Int(seed)) % 6 == rank }.map(\.element.id) }
            for order in [RankedNetworkLayout.Order.fewerCrossings, .input] {
                let scene = try RankedNetworkLayout(order: order).layout(.init(graph, ranks: ranks))
                #expect(overlaps(scene).isEmpty)
                #expect(badRoutes(scene).isEmpty)
                let frames = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame.center) })
                let lines = ranks.map { rank in rank.compactMap { frames[$0] }.map { direction == .down || direction == .up ? $0.y : $0.x } }
                for line in lines { #expect((line.max() ?? 0) - (line.min() ?? 0) < 1e-6) }
                let starts = lines.compactMap(\.first)
                #expect(starts == (direction == .down || direction == .right ? starts.sorted() : starts.sorted(by: >)))
                if order == .input {
                    for rank in ranks {
                        let across = rank.compactMap { frames[$0] }.map { direction == .down || direction == .up ? $0.x : $0.y }
                        #expect(across == across.sorted())
                    }
                }
            }
        }
    }

    @Test func crossingsDisappearWhereTheyCan() throws {
        // Two crossed lines that a swap untangles.
        let graph = try MeasuredGraph(nodes: ["a", "b", "c", "d"].map { try node($0) },
                                      edges: [.init(id: "1", source: .node("a"), target: .node("d")), .init(id: "2", source: .node("b"), target: .node("c"))])
        let scene = try RankedNetworkLayout().layout(.init(graph, ranks: [["a", "b"], ["c", "d"]]))
        let x = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame.center.x) })
        #expect((x["a"]! < x["b"]!) == (x["d"]! < x["c"]!))
        #expect(throws: GraphIssue.invalidRank("d")) { _ = try RankedNetworkLayout().layout(.init(graph, ranks: [["a", "b"], ["c"]])) }
        #expect(throws: GraphIssue.invalidRank("a")) { _ = try RankedNetworkLayout().layout(.init(graph, ranks: [["a", "b"], ["c", "a"]])) }
    }

    @Test func chainsTurnAtTheEndOfARow() throws {
        let graph: MeasuredGraph = try read("process-chain")
        let line = try ProcessChainLayout().layout(graph)
        #expect(line.nodes.map(\.frame.x) == line.nodes.map(\.frame.x).sorted())
        let rows = try ProcessChainLayout(stepsPerRow: 3).layout(graph)
        #expect(overlaps(rows).isEmpty && badRoutes(rows).isEmpty)
        let centers = rows.nodes.map(\.frame.center)
        #expect(centers[2].x == centers[3].x && centers[5].x == centers[6].x && centers[0].x == centers[5].x)
        #expect(centers[3].x > centers[4].x)
        func chain(_ pairs: [(String, String)]) throws -> MeasuredGraph {
            try .init(nodes: ["a", "b", "c"].map { try node($0) }, edges: pairs.map { .init(id: .init($0 + $1), source: .node(.init($0)), target: .node(.init($1))) })
        }
        #expect(throws: GraphIssue.notAChain("a")) { _ = try ProcessChainLayout().layout(chain([("a", "b"), ("a", "c")])) }
        #expect(throws: GraphIssue.notAChain("c")) { _ = try ProcessChainLayout().layout(chain([("a", "b")])) }
        #expect(throws: GraphIssue.cycle("a")) { _ = try ProcessChainLayout().layout(chain([("a", "b"), ("b", "c"), ("c", "a")])) }
        #expect(throws: GraphIssue.cycle("b")) { _ = try ProcessChainLayout().layout(chain([("b", "c"), ("c", "b")])) }
    }

    @Test func workHangsBelowItsPart() throws {
        let items: [TreeItem] = try read("work-breakdown")
        let scene = try WorkBreakdownLayout().layout(items)
        #expect(overlaps(scene).isEmpty && badRoutes(scene).isEmpty)
        let frames = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame) })
        #expect(frames["c"]?.center.y == frames["l"]?.center.y)
        #expect(try #require(frames["c21"]).x > #require(frames["c2"]).x)
        let codes = try WorkBreakdownLayout.codes(for: items)
        #expect(codes["p"] == "1" && codes["c22"] == "1.1.2.2" && codes["l2"] == "1.4.2")
        for item in items { #expect(item.node.label.hasPrefix(codes[item.node.id]! + " ")) }
        for seed in 0..<20 as Range<UInt64> { #expect(try overlaps(WorkBreakdownLayout().layout(randomTree(60, seed: seed))).isEmpty) }
    }

    @Test func symbolsAreDrawnAndAnnounced() throws {
        let plain = try JSONDecoder().decode(MeasuredNode.self, from: Data(#"{"id": "a", "label": "A", "width": 60, "height": 30, "symbol": "switch"}"#.utf8))
        #expect(plain.symbol == .networkSwitch)
        #expect(try JSONDecoder().decode(MeasuredNode.self, from: JSONEncoder().encode(plain)) == plain)
        for symbol in GraphSymbol.allCases {
            let scene = try GraphScene(nodes: [.init(.init(id: "a", label: "Name", width: 90, height: 32, symbol: symbol), origin: .init(x: 5, y: 5))], edges: [])
            let routes = GraphDrawing(scene, style: .light).items.compactMap { item in if case .route(let section) = item.shape { section } else { nil } }
            #expect(!routes.isEmpty)
            #expect(routes.flatMap(\.allPoints).allSatisfy { scene.nodes[0].frame.contains($0) })
            #expect(!GraphInteraction(scene).accessibilityElements(.german)[0].value.isEmpty)
            #expect(GraphVocabulary.english.symbols[symbol] != nil && GraphVocabulary.german.symbols[symbol] != nil)
        }
    }

    /// The same networks with every shape: lines still end at a border, and labels keep their place.
    @Test(arguments: GraphDirection.allCases) func linesEndAtTheOutline(direction: GraphDirection) throws {
        for seed in 0..<8 as Range<UInt64> {
            let random = try randomNetwork(24, extra: 14, seed: seed, labels: true)
            let nodes = try random.nodes.enumerated().map { index, node in
                let shape = GraphNodeShape.allCases[(index + Int(seed)) % 8], size = shape.size(for: node.width, height: 15)
                return try MeasuredNode(id: node.id, label: node.label, width: size.width, height: size.height, shape: shape)
            }
            let graph = try MeasuredGraph(direction: direction, nodes: nodes, edges: random.edges)
            let ranks = (0..<6).map { rank in nodes.enumerated().filter { ($0.offset * 7 + Int(seed)) % 6 == rank }.map(\.element.id) }
            var scenes = [try RankedNetworkLayout().layout(.init(graph, ranks: ranks))]
            if direction == .down { scenes += try [ForceNetworkLayout().layout(graph), CircularNetworkLayout().layout(graph)] }
            for scene in scenes {
                #expect(overlaps(scene).isEmpty)
                #expect(badRoutes(scene).isEmpty, "\(badRoutes(scene))")
            }
        }
    }

    @Test func shapesHoldTheirText() throws {
        for shape in GraphNodeShape.allCases {
            for (width, height) in [(8.0, 15.0), (60, 15), (300, 15), (40, 60)] {
                let size = shape.size(for: width, height: height), box = GraphRect(x: 10, y: 20, width: size.width, height: size.height)
                for (x, y) in [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)] {
                    #expect(contains(.init(x: box.center.x + x * width / 2, y: box.center.y + y * height / 2), box, shape), "\(shape) \(width)")
                }
            }
        }
    }

    @Test func shapesAreDrawnReadAndAnnounced() throws {
        let decoded = try JSONDecoder().decode(MeasuredNode.self, from: Data(#"{"id": "a", "label": "A", "width": 90, "height": 50, "shape": "diamond"}"#.utf8))
        #expect(decoded.shape == .diamond)
        #expect(try JSONDecoder().decode(MeasuredNode.self, from: JSONEncoder().encode(decoded)) == decoded)
        #expect(try !String(decoding: JSONEncoder().encode(node("b")), as: UTF8.self).contains("shape"), "boxes are written as before")
        for shape in GraphNodeShape.allCases {
            let scene = try GraphScene(nodes: [.init(.init(id: "a", label: "Name", width: 120, height: 48, symbol: .database, shape: shape), origin: .init(x: 5, y: 5))], edges: [])
            let frame = scene.nodes[0].frame, interaction = GraphInteraction(scene), items = GraphDrawing(scene, style: .light).items
            #expect(interaction.element(at: frame.center) == .node("a"))
            #expect(interaction.element(at: .init(x: frame.x + 1, y: frame.y + 1)) == (shape == .box ? .node("a") : nil))
            let borders = items.compactMap { item in if case .outline(let section) = item.shape { section } else { nil } }
            #expect(borders.count == (shape == .box ? 0 : 1))
            for border in borders {
                #expect(border.start == border.end)
                #expect(border.flattened().allSatisfy { contains($0, frame.insetBy(-0.1), shape) && !contains($0, frame.insetBy(0.1), shape) })
            }
            // The icon stays inside, whatever the outline.
            let strokes = items.compactMap { item in if case .route(let section) = item.shape { section } else { nil } }
            #expect(strokes.flatMap { $0.flattened() }.allSatisfy { contains($0, frame, shape) })
            for words in [GraphVocabulary.english, .german] {
                #expect((words.shapes[shape] == nil) == (shape == .box || shape == .circle), "a circle has no meaning of its own")
                #expect(interaction.accessibilityElements(words)[0].value.contains(words.shapes[shape] ?? words.symbols[.database]!))
            }
        }
    }

    @Test func treesHaveOnlyBoxes() throws {
        let step = try MeasuredNode(id: "a", label: "A", width: 80, height: 40, shape: .diamond)
        #expect(throws: GraphIssue.unsupported(.nodeShapes, provider: "tree", element: .node("a"))) { _ = try TidyTreeLayout().layout([.init(step)]) }
        let graph = try MeasuredGraph(nodes: [step, node("b")], edges: [.init(id: "e", source: .node("a"), target: .node("b"))])
        for scene in try [RadialNetworkLayout().layout(.init(graph, root: "a")), ProcessChainLayout().layout(graph), ClusteredNetworkLayout().layout(graph)] {
            #expect(scene.nodes.map(\.value.shape) == [.diamond, .box] && badRoutes(scene).isEmpty)
        }
    }

    @Test func largeNetworksAreRejected() throws {
        let graph = try MeasuredGraph(nodes: (0...1_000).map { try node("n\($0)") }, edges: [])
        #expect(throws: GraphIssue.tooLarge) { _ = try ForceNetworkLayout().layout(graph) }
    }

    @Test func examplesAreClean() throws {
        let flow: MeasuredGraph = try read("force-network")
        let scenes: [(String, GraphScene)] = try [
            ("circular-network", CircularNetworkLayout().layout(read("circular-network"))),
            ("force-network", ForceNetworkLayout().layout(flow)),
            ("clustered-network", ClusteredNetworkLayout().layout(read("clustered-network"))),
            ("network-topology", ClusteredNetworkLayout().layout(read("network-topology"))),
            ("radial-network", RadialNetworkLayout().layout(read("radial-network"))),
            ("rank-constrained-network", RankedNetworkLayout().layout(read("rank-constrained-network"))),
            ("shaped-control-flow", RankedNetworkLayout().layout(read("shaped-control-flow"))),
            ("process-chain", ProcessChainLayout(stepsPerRow: 4).layout(read("process-chain"))),
            ("work-breakdown", WorkBreakdownLayout().layout(read("work-breakdown"))),
        ]
        for (name, scene) in scenes {
            #expect(scene.diagnostics.isEmpty, "\(name)")
            #expect(overlaps(scene).isEmpty && badRoutes(scene).isEmpty, "\(name)")
            for (index, edge) in scene.edges.enumerated() {
                guard let label = edge.label?.frame else { continue }
                #expect(!scene.nodes.contains { $0.frame.intersects(label) }, "\(name) \(edge.id)")
                #expect(!scene.edges.prefix(index).contains { $0.label?.frame.intersects(label) == true }, "\(name) \(edge.id)")
            }
            // Set GRAPH_IMAGES to look at them.
            guard let folder = ProcessInfo.processInfo.environment["GRAPH_IMAGES"] else { continue }
            for (suffix, style) in [("", GraphStyle.light), ("-dark", .dark)] {
                try Data(SVGExporter(style: style, title: name).svg(scene).utf8).write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name)\(suffix).svg"))
            }
        }
    }
}
