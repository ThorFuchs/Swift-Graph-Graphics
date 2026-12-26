// SPDX-License-Identifier: Apache-2.0
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// All nodes on one circle in input order, clockwise from `startAngle`, with edges across it.
///
/// The circle is as small as the boxes allow. Large boxes get more of it than small ones. The
/// order is never changed, so the caller decides which nodes are neighbors.
public struct CircularNetworkLayout: GraphLayoutProvider {
    public let nodeGap: Double
    /// Radians, 0 to the right and growing clockwise.
    public let startAngle: Double

    public init(nodeGap: Double = 24, startAngle: Double = -.pi / 2) {
        self.nodeGap = nodeGap
        self.startAngle = startAngle
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "circular-network", version: "1", options: "nodeGap=\(nodeGap);startAngle=\(startAngle)")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .edgeLabels, .parallelEdges, .selfLoops, .cycles, .nodeShapes] }

    public func layout(_ input: MeasuredGraph) throws -> GraphScene {
        guard nodeGap.isFinite, nodeGap >= 0, startAngle.isFinite else { throw GraphIssue.invalidGeometry }
        try requireCapabilities(for: input)
        try input.requireNetworkSize()
        /// Radius of the circle around a box, with half the gap.
        let reach = input.nodes.map { ($0.width * $0.width + $0.height * $0.height).squareRoot() / 2 + nodeGap / 2 }
        let radius = Self.radius(for: reach)
        let need = radius > 0 ? Self.wedges(reach, radius) : reach.map { _ in 1 }
        let total = need.reduce(0, +)
        // The first node is centered at the start angle.
        var angle = startAngle - (need.first ?? 0) / max(total, 1e-9) * .pi
        let frames = zip(input.nodes, need).map { node, wedge in
            let share = wedge / total * 2 * .pi
            defer { angle += share }
            let middle = angle + share / 2
            return GraphRect(center: .init(x: radius * cos(middle), y: radius * sin(middle)), width: node.width, height: node.height)
        }
        return try GraphScene(network: input, frames: frames, center: .init(x: 0, y: 0))
    }

    /// The angle that a circle of each size takes on a larger one.
    static func wedges(_ reach: [Double], _ radius: Double) -> [Double] { reach.map { 2 * asin(min(1, $0 / radius)) } }

    /// The smallest radius on which circles of these sizes stand side by side, 0 for a single one.
    static func radius(for reach: [Double]) -> Double {
        guard reach.count > 1 else { return 0 }
        var low = 0.0, high = max(reach.max() ?? 1, 1)
        while wedges(reach, high).reduce(0, +) > 2 * .pi { (low, high) = (high, high * 2) }
        for _ in 0..<50 {
            let middle = (low + high) / 2
            if middle < reach.max() ?? 0 || wedges(reach, middle).reduce(0, +) > 2 * .pi { low = middle } else { high = middle }
        }
        return high
    }
}

/// A network with the node in its center.
public struct RootedGraph: Hashable, Sendable, Codable {
    public let graph: MeasuredGraph
    public let root: NodeID

    public init(_ graph: MeasuredGraph, root: NodeID) {
        self.graph = graph
        self.root = root
    }
}

/// One node in the center and every other node on the ring of its distance, counted in edges.
///
/// Distance ignores the direction of edges. A node hangs near the neighbor on the inner ring that
/// comes first in the input. A node without a way to the root is an error, because it has no distance.
public struct RadialNetworkLayout: GraphLayoutProvider {
    public let ringGap, nodeGap: Double
    /// Radians, 0 to the right and growing clockwise.
    public let startAngle: Double

    public init(ringGap: Double = 44, nodeGap: Double = 14, startAngle: Double = -.pi / 2) {
        self.ringGap = ringGap
        self.nodeGap = nodeGap
        self.startAngle = startAngle
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "radial-network", version: "1", options: "ringGap=\(ringGap);nodeGap=\(nodeGap);startAngle=\(startAngle)")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .edgeLabels, .parallelEdges, .selfLoops, .cycles, .nodeShapes] }

    public func layout(_ input: RootedGraph) throws -> GraphScene {
        let graph = input.graph
        for feature in GraphFeature.allCases where !capabilities.contains(feature) {
            if let element = graph.requiredFeatures[feature] { throw GraphIssue.unsupported(feature, provider: identity.name, element: element) }
        }
        try graph.requireNetworkSize()
        let indices = Dictionary(uniqueKeysWithValues: graph.nodes.enumerated().map { ($1.id, $0) })
        guard let root = indices[input.root] else { throw GraphIssue.missingNode(input.root) }
        let neighbors = graph.neighbors(indices)
        var parent = [Int](repeating: -2, count: graph.nodes.count), order = [root], next = 0
        parent[root] = -1
        while next < order.count {
            let index = order[next]
            next += 1
            for neighbor in neighbors[index] where parent[neighbor] == -2 {
                parent[neighbor] = index
                order.append(neighbor)
            }
        }
        if let lost = parent.firstIndex(of: -2) { throw GraphIssue.unreachable(graph.nodes[lost].id) }
        let tree = try RadialTreeLayout(ringGap: ringGap, nodeGap: nodeGap, startAngle: startAngle)
            .layout(order.map { index in
                // Only the places count here, and a tree has no other shapes.
                let node = graph.nodes[index], box = try MeasuredNode(id: node.id, label: node.label, width: node.width, height: node.height)
                return TreeItem(box, parent: parent[index] < 0 ? nil : graph.nodes[parent[index]].id)
            })
        let placed = Dictionary(uniqueKeysWithValues: tree.nodes.map { ($0.id, $0.frame) })
        return try GraphScene(network: graph, frames: graph.nodes.compactMap { placed[$0.id] }, center: placed[input.root]?.center)
    }
}

extension MeasuredGraph {
    /// The nodes at the other ends of each node's edges, in edge order and without repeats. Direction doesn't count.
    func neighbors(_ indices: [NodeID: Int]) -> [[Int]] {
        var result = [[Int]](repeating: [], count: nodes.count), seen = [Set<Int>](repeating: [], count: nodes.count)
        for edge in edges {
            guard let a = edge.source.nodeID.flatMap({ indices[$0] }), let b = edge.target.nodeID.flatMap({ indices[$0] }), a != b else { continue }
            if seen[a].insert(b).inserted { result[a].append(b) }
            if seen[b].insert(a).inserted { result[b].append(a) }
        }
        return result
    }
}
