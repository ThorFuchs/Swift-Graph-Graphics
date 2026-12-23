// SPDX-License-Identifier: Apache-2.0

public struct TreeItem: Equatable, Sendable {
    public let node: MeasuredNode
    public let parent: String?

    public init(_ node: MeasuredNode, parent: String? = nil) {
        self.node = node
        self.parent = parent
    }
}

/// Iterative preorder. Input order defines sibling order, even when children
/// precede their parents. One row per node using the measured height.
public struct IndentedTreeLayout: GraphLayoutProvider {
    public let indent, rowGap: Double

    public init(indent: Double = 28, rowGap: Double = 12) {
        self.indent = indent
        self.rowGap = rowGap
    }

    public func layout(_ input: [TreeItem]) throws -> GraphScene {
        guard indent.isFinite, rowGap.isFinite, indent > 0, rowGap >= 0 else {
            throw GraphIssue.invalidGeometry
        }
        guard input.count <= 5_000 else { throw GraphIssue.tooLarge }
        var root: MeasuredNode?
        var children: [String: [MeasuredNode]] = [:]
        var ids = Set<String>()
        for item in input {
            guard ids.insert(item.node.id).inserted else { throw GraphIssue.invalidID(item.node.id) }
            if let parent = item.parent {
                children[parent, default: []].append(item.node)
            } else {
                guard root == nil else { throw GraphIssue.invalidTree }
                root = item.node
            }
        }
        for item in input {
            if let parent = item.parent, !ids.contains(parent) { throw GraphIssue.missingNode(parent) }
        }
        guard let root else { throw GraphIssue.invalidTree }
        var pending: [(MeasuredNode, GraphScene.Node?, Int)] = [(root, nil, 0)]
        var nodes: [GraphScene.Node] = []
        var edges: [GraphScene.Edge] = []
        var y = 0.0
        while let (node, parent, depth) = pending.popLast() {
            let x = Double(depth) * indent
            let placed = GraphScene.Node(node, origin: .init(x: x, y: y))
            nodes.append(placed)
            if let parent {
                let trunk = parent.origin.x + min(indent, parent.value.width) / 2
                let mid = y + node.height / 2
                edges.append(.init(id: "parent/" + node.id, source: parent.id, target: node.id, points: [
                    .init(x: trunk, y: parent.origin.y + parent.value.height),
                    .init(x: trunk, y: mid),
                    .init(x: x, y: mid),
                ]))
            }
            y += node.height + rowGap
            for child in (children[node.id] ?? []).reversed() {
                pending.append((child, placed, depth + 1))
            }
        }
        // Unique IDs and at most one parent make a disconnected cycle unreachable.
        guard nodes.count == input.count else { throw GraphIssue.invalidTree }
        return try GraphScene(nodes: nodes, edges: edges)
    }
}
