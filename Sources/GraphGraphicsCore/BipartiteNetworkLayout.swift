// SPDX-License-Identifier: Apache-2.0

/// A network of two kinds of nodes, such as people and projects, with edges only between the kinds.
public struct BipartiteGraph: Hashable, Sendable, Codable {
    public let graph: MeasuredGraph
    /// Together every node exactly once. The order inside a column is a wish, see ``BipartiteNetworkLayout/order``.
    public let left, right: [NodeID]

    public init(_ graph: MeasuredGraph, left: [NodeID], right: [NodeID]) {
        self.graph = graph
        self.left = left
        self.right = right
    }
}

/// Two columns with all edges between them.
public struct BipartiteNetworkLayout: GraphLayoutProvider {
    public let columnGap, nodeGap: Double
    public let order: RankedNetworkLayout.Order

    public init(columnGap: Double = 140, nodeGap: Double = 14, order: RankedNetworkLayout.Order = .fewerCrossings) {
        self.columnGap = columnGap
        self.nodeGap = nodeGap
        self.order = order
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "bipartite-network", version: "1", options: "columnGap=\(columnGap);nodeGap=\(nodeGap);order=\(order.rawValue)")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .edgeLabels, .parallelEdges, .cycles, .nodeShapes] }

    /// Throws ``GraphIssue/sameSide(_:)`` for an edge inside a column.
    public func layout(_ input: BipartiteGraph) throws -> GraphScene {
        let graph = input.graph, left = Set(input.left)
        for edge in graph.edges {
            guard let a = edge.source.nodeID, let b = edge.target.nodeID else { continue }
            if left.contains(a) == left.contains(b) { throw GraphIssue.sameSide(edge.id) }
        }
        return try RankedNetworkLayout(rankGap: columnGap, nodeGap: nodeGap, order: order)
            .layout(.init(.init(name: graph.name, direction: .right, nodes: graph.nodes, groups: graph.groups, edges: graph.edges), ranks: [input.left, input.right]))
    }
}
