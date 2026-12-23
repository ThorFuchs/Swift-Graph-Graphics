// SPDX-License-Identifier: Apache-2.0
import Foundation
import GraphGraphicsCore
import Testing

@Suite struct TreeInputTests {
    static let layouts: [any GraphLayoutProvider<[TreeItem]>] = [
        IndentedTreeLayout(), TidyTreeLayout(), RadialTreeLayout(), MindMapLayout(),
    ]

    @Test func everyLayoutRejectsWhatIsNotATree() throws {
        let a = try node("a"), b = try node("b"), r = try node("r")
        let cases: [([TreeItem], GraphIssue)] = [
            ([], .emptyTree),
            ([.init(r), .init(a, parent: "b"), .init(b, parent: "a")], .cycle("a")),
            ([.init(a, parent: "a")], .cycle("a")),
            ([.init(a), .init(b)], .multipleRoots("a", "b")),
            ([.init(a), .init(a)], .invalidID("a")),
            ([.init(r), .init(a, parent: "r"), .init(b, parent: "r"), .init(b, parent: "a")], .multipleParents("b")),
            ([.init(a, parent: "z")], .missingNode("z")),
        ]
        for layout in Self.layouts {
            for (items, issue) in cases {
                #expect(throws: issue, "\(layout.identity.name)") { _ = try layout.layout(items) }
            }
        }
    }

    @Test func deepAndWideTreesStayIterative() throws {
        let chain = try (0..<GraphLimits.nodes).map { TreeItem(try node("\($0)", 20, 10), parent: $0 == 0 ? nil : .init("\($0 - 1)")) }
        let star = try (0..<GraphLimits.nodes).map { TreeItem(try node("\($0)", 20, 10), parent: $0 == 0 ? nil : "0") }
        for layout in Self.layouts {
            for items in [chain, star] {
                let scene = try layout.layout(items)
                #expect(scene.nodes.map(\.id) == items.map(\.node.id), "\(layout.identity.name)")
                #expect(scene.edges.count == items.count - 1)
                #expect(overlaps(scene).isEmpty, "\(layout.identity.name)")
            }
        }
        #expect(throws: GraphIssue.tooLarge) { _ = try TidyTreeLayout().layout(star + [.init(try node("x"), parent: "0")]) }
    }

    /// Boxes stay apart, identities and order survive, and no connector passes another box.
    @Test(arguments: 1...12) func randomTreesStayReadable(seed: UInt64) throws {
        let items = try randomTree(140, seed: seed, reach: seed.isMultiple(of: 2) ? 12 : .max)
        for layout in Self.layouts {
            let scene = try layout.layout(items)
            let name = layout.identity.name
            #expect(overlaps(scene).isEmpty, "\(name)")
            #expect(Set(scene.nodes.map(\.id)) == Set(items.map(\.node.id)))
            #expect(scene == (try layout.layout(items)), "deterministic")
            let parents = Dictionary(uniqueKeysWithValues: items.compactMap { item in item.parent.map { (item.node.id, $0) } })
            #expect(scene.edges.count == parents.count)
            for edge in scene.edges {
                #expect(edge.source.nodeID == edge.target.nodeID.flatMap { parents[$0] })
                guard name != "indented-tree" else { continue }
                let route = edge.sections[0].flattened(steps: 24)
                for node in scene.nodes where node.id != edge.source.nodeID && node.id != edge.target.nodeID {
                    let inner = node.frame.insetBy(0.01)
                    #expect(!zip(route, route.dropFirst()).contains { inner.isCrossed($0, $1) }, "\(name): \(edge.id) crosses \(node.id)")
                }
            }
        }
    }
}

extension GraphRect {
    /// Whether a line enters the box (Liang–Barsky).
    func isCrossed(_ a: GraphPoint, _ b: GraphPoint) -> Bool {
        var low = 0.0, high = 1.0
        for (p, q) in [(a.x - b.x, a.x - x), (b.x - a.x, maxX - a.x), (a.y - b.y, a.y - y), (b.y - a.y, maxY - a.y)] {
            if p == 0 { if q < 0 { return false } } else if p < 0 { low = max(low, q / p) } else { high = min(high, q / p) }
        }
        return low < high
    }
}

@Suite struct IndentedTreeTests {
    @Test func stablePreorderAndMeasuredRows() throws {
        let items: [TreeItem] = try [
            .init(node("b"), parent: "root"), .init(node("a"), parent: "root"), .init(node("root", 100, 32)), .init(node("child"), parent: "b"),
        ]
        let scene = try IndentedTreeLayout(indent: 24, rowGap: 8).layout(items)
        #expect(scene.nodes.map(\.id) == ["root", "b", "child", "a"])
        #expect(scene.nodes.map { $0.origin.y } == [0, 40, 68, 96])
        #expect(scene.edges.map(\.source) == [.node("root"), .node("b"), .node("root")])
        #expect(scene.width == 148)
        #expect(scene.height == 116)
    }
}

@Suite struct TidyTreeTests {
    private func centers(_ scene: GraphScene) -> [NodeID: Double] {
        Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame.center.x) })
    }

    @Test func smallShapes() throws {
        let layout = TidyTreeLayout(siblingGap: 10, subtreeGap: 20, levelGap: 30)
        let single = try layout.layout([.init(node("r"))])
        #expect(single.bounds == .init(x: 0, y: 0, width: 100, height: 20))
        let star = try layout.layout([.init(node("r", 40, 50)), .init(node("a", 100, 20), parent: "r"), .init(node("b", 60, 30), parent: "r")])
        #expect(star.nodes.map(\.origin) == [.init(x: 75, y: 0), .init(x: 0, y: 80), .init(x: 110, y: 80)])
        let chain = try layout.layout([.init(node("r", 40)), .init(node("a", 200), parent: "r"), .init(node("b", 10), parent: "a")])
        #expect(Set(chain.nodes.map(\.frame.center.x)) == [100])
    }

    @Test(arguments: GraphDirection.allCases) func directionsKeepOrderAndGaps(direction: GraphDirection) throws {
        let items = try randomTree(80, seed: 5, reach: 9)
        let layout = TidyTreeLayout(direction: direction)
        let scene = try layout.layout(items)
        #expect(overlaps(scene).isEmpty)
        let frames = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame) })
        var children: [NodeID: [NodeID]] = [:]
        for item in items { if let parent = item.parent { children[parent, default: []].append(item.node.id) } }
        for (parent, list) in children {
            let boxes = list.map { frames[$0]! }, box = frames[parent]!
            for (a, b) in zip(boxes, boxes.dropFirst()) {
                let gap = direction == .down || direction == .up ? b.x - a.maxX : b.y - a.maxY
                #expect(gap >= layout.siblingGap - 1e-6, "sibling order below \(parent)")
            }
            let first = boxes.first!.center, last = boxes.last!.center
            switch direction {
            case .down, .up: #expect(abs(box.center.x - (first.x + last.x) / 2) < 1e-6)
            case .right, .left: #expect(abs(box.center.y - (first.y + last.y) / 2) < 1e-6)
            }
            switch direction {
            case .down: #expect(first.y > box.maxY)
            case .up: #expect(first.y < box.y)
            case .right: #expect(first.x > box.maxX)
            case .left: #expect(first.x < box.x)
            }
        }
    }

    @Test(arguments: 1...8) func reversedSiblingsGiveTheMirrorImage(seed: UInt64) throws {
        let items = try randomTree(120, seed: seed, reach: 20)
        // Item order defines sibling order, so reversing the items reverses every list of siblings.
        let scene = try TidyTreeLayout().layout(items), mirror = try TidyTreeLayout().layout(items.reversed())
        let a = centers(scene), b = centers(mirror)
        let width = scene.nodes.map(\.frame.maxX).max()!
        #expect(a.allSatisfy { abs(width - $0.value - b[$0.key]!) < 1e-6 })
    }

    @Test func multilingualLabelsKeepTheirMeasuredSize() throws {
        let labels = ["Donaudampfschifffahrtsgesellschaft", "日本語テキスト", "نص عربي", "👩‍👩‍👧‍👦 emoji", "a\u{301}"]
        var items = [TreeItem(try node("root"))]
        for (index, label) in labels.enumerated() {
            items.append(.init(try .init(id: .init("\(index)"), label: label, width: Double(label.utf8.count) * 7 + 12, height: 24), parent: "root"))
        }
        let scene = try TidyTreeLayout().layout(items)
        #expect(scene.nodes.dropFirst().map(\.value.label) == labels)
        #expect(scene.nodes.map(\.value) == items.map(\.node))
        #expect(overlaps(scene).isEmpty)
    }
}

@Suite struct RadialTreeTests {
    @Test func ringsFollowDepthAndAnglesFollowOrder() throws {
        let items = try randomTree(90, seed: 3, reach: 14)
        let scene = try RadialTreeLayout().layout(items)
        let center = scene.nodes[0].frame.center
        var depth: [NodeID: Int] = [:]
        for item in items { depth[item.node.id] = item.parent.map { depth[$0]! + 1 } ?? 0 }
        var radii: [Int: Set<Int>] = [:]
        var angles: [Int: [Double]] = [:]
        for node in scene.nodes.dropFirst() {
            let p = node.frame.center, dx = p.x - center.x, dy = p.y - center.y
            radii[depth[node.id]!, default: []].insert(Int((dx * dx + dy * dy).squareRoot().rounded()))
            // Clockwise from the top.
            var angle = atan2(dx, -dy)
            if angle < 0 { angle += 2 * .pi }
            angles[depth[node.id]!, default: []].append(angle)
        }
        #expect(radii.values.allSatisfy { $0.count == 1 })
        let ordered = radii.sorted { $0.key < $1.key }.map { $0.value.first! }
        #expect(ordered == ordered.sorted())
        // Scene nodes are in preorder, so each ring lists its nodes clockwise.
        #expect(angles.values.allSatisfy { $0 == $0.sorted() })
    }

    @Test func singletonChainAndRotations() throws {
        #expect(try RadialTreeLayout().layout([.init(node("r"))]).nodes.count == 1)
        let chain = try RadialTreeLayout(startAngle: 0).layout([.init(node("r")), .init(node("a"), parent: "r"), .init(node("b"), parent: "a")])
        #expect(chain.edges.allSatisfy { $0.sections[0].segments.count == 1 }, "a chain is a straight line")
        #expect(Set(chain.nodes.map { $0.frame.center.y.rounded() }).count == 1)
        let items = try randomTree(60, seed: 8)
        for step in 0..<24 {
            let scene = try RadialTreeLayout(startAngle: Double(step) * .pi / 12).layout(items)
            #expect(overlaps(scene).isEmpty)
            #expect(scene.nodes.allSatisfy { $0.value.width == $0.frame.width }, "labels stay horizontal")
            for edge in scene.edges { for point in edge.sections[0].allPoints { #expect(scene.bounds.insetBy(-1e-6).contains(point)) } }
        }
    }
}

@Suite struct MindMapTests {
    private func side(_ scene: GraphScene) -> [NodeID: Bool] {
        let middle = scene.nodes[0].frame.center.x
        return Dictionary(uniqueKeysWithValues: scene.nodes.dropFirst().map { ($0.id, $0.frame.center.x > middle) })
    }

    @Test func splitIsBalancedOrderedAndOverridable() throws {
        var items = [TreeItem(try node("root", 120, 40))]
        for branch in ["a", "b", "c", "d"] { items.append(.init(try node(branch), parent: "root")) }
        for leaf in 0..<3 { items.append(.init(try node("a\(leaf)"), parent: "a")) }
        // a needs three rows, b, c and d one each.
        let scene = try MindMapLayout().layout(items)
        var sides = side(scene)
        #expect(sides["a"] == true && sides["a2"] == true && sides["b"] == false && sides["c"] == false && sides["d"] == false)
        let y = Dictionary(uniqueKeysWithValues: scene.nodes.map { ($0.id, $0.frame.center.y) })
        #expect(y["b"]! < y["c"]! && y["c"]! < y["d"]!)
        #expect(scene.nodes.map(\.id) == ["root", "a", "a0", "a1", "a2", "b", "c", "d"])
        #expect(overlaps(scene).isEmpty)

        sides = side(try MindMapLayout(sides: ["a": .left, "d": .right]).layout(items))
        #expect(sides["a"] == false && sides["a1"] == false && sides["d"] == true && sides["b"] == true && sides["c"] == true)
        #expect(throws: GraphIssue.notABranch("a1")) { _ = try MindMapLayout(sides: ["a1": .left]).layout(items) }
        #expect(try MindMapLayout().layout([items[0], items[1]]).nodes.last!.frame.x > 120, "a single branch goes to the right")
    }

    @Test func bothSidesLeaveTheMiddleOfTheRoot() throws {
        let scene = try MindMapLayout().layout(randomTree(50, seed: 2))
        let root = scene.nodes[0].frame
        for edge in scene.edges where edge.source == .node("n0") {
            let start = edge.sections[0].start
            #expect(abs(start.y - root.center.y) < 1e-6)
            #expect(abs(start.x - root.x) < 1e-6 || abs(start.x - root.maxX) < 1e-6)
        }
    }
}
