// SPDX-License-Identifier: Apache-2.0
import GraphGraphicsCore
import Testing

private func node(_ id: String, height: Double = 20) throws -> MeasuredNode {
    try MeasuredNode(id: id, label: id, width: 100, height: height)
}

@Test func stablePreorderAndMeasuredRows() throws {
    let items: [TreeItem] = try [
        .init(node("b"), parent: "root"),
        .init(node("a"), parent: "root"),
        .init(node("root", height: 32)),
        .init(node("child"), parent: "b"),
    ]
    let layout = IndentedTreeLayout(indent: 24, rowGap: 8)
    let scene = try layout.layout(items)
    #expect(scene.nodes.map(\.id) == ["root", "b", "child", "a"])
    #expect(scene.nodes.map { $0.origin.y } == [0, 40, 68, 96])
    #expect(scene.edges.map(\.source) == ["root", "b", "root"])
    #expect(scene.width == 148)
    #expect(scene.height == 116)
    let repeated = try layout.layout(items)
    #expect(scene == repeated)
}

@Test func treeRejectsInvalidInputs() throws {
    let a = try node("a")
    let b = try node("b")
    let r = try node("r")
    let layout = IndentedTreeLayout()
    #expect(throws: GraphIssue.invalidTree) {
        _ = try layout.layout([.init(r), .init(a, parent: "b"), .init(b, parent: "a")])
    }
    #expect(throws: GraphIssue.invalidTree) { _ = try layout.layout([.init(a), .init(b)]) }
    #expect(throws: GraphIssue.invalidID("a")) { _ = try layout.layout([.init(a), .init(a)]) }
    #expect(throws: GraphIssue.missingNode("z")) { _ = try layout.layout([.init(a, parent: "z")]) }
    #expect(throws: GraphIssue.invalidGeometry) { _ = try node("x", height: .nan) }
}

@Test func fixedGeometryPreservesParallelEdgesAndIsolatedNodes() throws {
    let nodes: [GraphScene.Node] = try [
        .init(node("a"), origin: .init(x: 0, y: 0)),
        .init(node("b"), origin: .init(x: 200, y: 0)),
        .init(node("c"), origin: .init(x: 0, y: 100)),
    ]
    let edges: [GraphScene.Edge] = [5.0, 15.0].map { y in
        .init(id: "e\(y)", source: "a", target: "b",
              points: [.init(x: 100, y: y), .init(x: 200, y: y)])
    }
    let scene = try GraphScene(nodes: nodes, edges: edges)
    #expect(scene.nodes.count == 3)
    #expect(scene.edges == edges)
    #expect(throws: GraphIssue.missingNode("b")) {
        _ = try GraphScene(nodes: [nodes[0]], edges: edges)
    }
    #expect(throws: GraphIssue.invalidGeometry) {
        _ = try GraphScene(nodes: [.init(node("x"), origin: .init(x: .infinity, y: 0))], edges: [])
    }
}

@Test func deepTreeUsesAnExplicitStack() throws {
    let items = try (0..<2_000).map { i in
        TreeItem(try node(String(i)), parent: i == 0 ? nil : String(i - 1))
    }
    let scene = try IndentedTreeLayout().layout(items)
    #expect(scene.nodes.count == items.count)
    #expect(scene.edges.count == items.count - 1)
}
