// SPDX-License-Identifier: Apache-2.0

/// One row per node in preorder, indented by depth, with the measured heights.
public struct IndentedTreeLayout: GraphLayoutProvider {
    public let indent, rowGap: Double

    public init(indent: Double = 28, rowGap: Double = 12) {
        self.indent = indent
        self.rowGap = rowGap
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "indented-tree", version: "1", options: "indent=\(indent);rowGap=\(rowGap)")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes] }

    public func layout(_ input: [TreeItem]) throws -> GraphScene {
        guard indent.isFinite, rowGap.isFinite, indent > 0, rowGap >= 0 else { throw GraphIssue.invalidGeometry }
        let tree = try OrderedTree(input)
        var nodes: [GraphScene.Node] = []
        var edges: [GraphScene.Edge] = []
        var y = 0.0
        for index in tree.nodes.indices {
            let node = tree.nodes[index]
            let x = Double(tree.depth[index]) * indent
            nodes.append(.init(node, origin: .init(x: x, y: y)))
            if tree.parent[index] >= 0 {
                let parent = nodes[tree.parent[index]].frame
                let trunk = parent.x + min(indent, parent.width) / 2
                let middle = y + node.height / 2
                let section = GraphSection(start: .init(x: trunk, y: parent.maxY), segments: [
                    .line(to: .init(x: trunk, y: middle)), .line(to: .init(x: x, y: middle)),
                ])
                edges.append(tree.edge(to: index, sections: [section]))
            }
            y += node.height + rowGap
        }
        return try GraphScene(nodes: nodes, edges: edges)
    }
}
