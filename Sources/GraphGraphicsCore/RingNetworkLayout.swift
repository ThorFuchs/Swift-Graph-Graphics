// SPDX-License-Identifier: Apache-2.0
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// A network whose nodes stand on rings by importance, the innermost ring first.
public struct RingNetwork: Hashable, Sendable, Codable {
    public struct Ring: Hashable, Sendable, Codable, Identifiable {
        public let id: GroupID
        /// What the ring stands for, such as `more than 100 links`.
        public let label: MeasuredLabel?
        public let nodes: [NodeID]

        public init(id: GroupID, label: MeasuredLabel? = nil, nodes: [NodeID]) {
            self.id = id
            self.label = label
            self.nodes = nodes
        }
    }

    public let graph: MeasuredGraph
    /// Every node exactly once.
    public let rings: [Ring]

    public init(_ graph: MeasuredGraph, rings: [Ring]) {
        self.graph = graph
        self.rings = rings
    }
}

/// Rings by a value that the caller sorted the nodes by, the most important ones in the middle.
///
/// The ring carries the meaning, the angle doesn't: a node stands near its neighbors on the rings inside. Every ring
/// is a group with the line of its outer border, so its name is drawn and announced.
public struct RingNetworkLayout: GraphLayoutProvider {
    public let ringGap, nodeGap: Double

    public init(ringGap: Double = 36, nodeGap: Double = 16) {
        self.ringGap = ringGap
        self.nodeGap = nodeGap
    }

    public var identity: GraphLayoutIdentity { .init(name: "ring-network", version: "1", options: "ringGap=\(ringGap);nodeGap=\(nodeGap)") }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .edgeLabels, .parallelEdges, .selfLoops, .cycles, .nodeShapes, .captions] }

    public func layout(_ input: RingNetwork) throws -> GraphScene {
        let graph = input.graph
        guard ringGap.isFinite, nodeGap.isFinite, ringGap >= 0, nodeGap >= 0 else { throw GraphIssue.invalidGeometry }
        try requireCapabilities(for: graph)
        try graph.requireNetworkSize()
        let indices = Dictionary(uniqueKeysWithValues: graph.nodes.enumerated().map { ($1.id, $0) })
        var owner = [GroupID?](repeating: nil, count: graph.nodes.count)
        let rings = try input.rings.map { ring in
            guard !ring.nodes.isEmpty, ring.label?.isValid ?? true else { throw GraphIssue.invalidGeometry }
            return try ring.nodes.map { id in
                guard let index = indices[id] else { throw GraphIssue.missingNode(id) }
                guard owner[index] == nil else { throw GraphIssue.invalidRank(id) }
                owner[index] = ring.id
                return index
            }
        }
        if let lost = owner.firstIndex(of: nil) { throw GraphIssue.invalidRank(graph.nodes[lost].id) }
        let neighbors = graph.neighbors(indices), prints = graph.nodes.map(\.footprint)
        /// The distance from the middle of a node with its caption to the corners.
        let reach = prints.map { ($0.width * $0.width + $0.height * $0.height).squareRoot() / 2 }
        var angle = [Double?](repeating: nil, count: graph.nodes.count), places = [GraphPoint](repeating: .init(x: 0, y: 0), count: graph.nodes.count)
        var border = 0.0, borders: [Double] = []
        for (position, ring) in rings.enumerated() {
            let half = ring.map { reach[$0] }.max() ?? 0, needed = CircularNetworkLayout.radius(for: ring.map { reach[$0] + nodeGap / 2 })
            let radius = position == 0 && ring.count == 1 ? 0 : max(needed, position == 0 ? 0 : border + half + ringGap / 2)
            let circle = arrange(ring, angle, neighbors, reach, radius)
            for (index, value) in circle {
                // The only node in the middle has no direction.
                angle[index] = radius > 0 ? value : nil
                places[index] = .init(x: radius * cos(value), y: radius * sin(value))
            }
            border = radius + half + max(ringGap / 2, input.rings[position].label.map { $0.height + 8 } ?? 0)
            borders.append(border)
        }
        // Outer rings first: each one holds the next.
        func groups(_ nodes: [GraphScene.Node], _ edges: [GraphScene.Edge]) -> [GraphScene.Group] { input.rings.indices.map { position in
            let ring = input.rings[position], r = borders[position], frame = GraphRect(x: -r, y: -r, width: 2 * r, height: 2 * r)
            return GraphScene.Group(id: ring.id, parent: position + 1 < input.rings.count ? input.rings[position + 1].id : nil, frame: frame, label: ring.label.map { label in
                // Inside of the border, from the upper or lower end to the sides.
                let w = label.width / 2, h = label.height / 2, places = (0...18).flatMap { step -> [GraphRect] in
                    let angle = Double(step) * .pi / 36, x = sin(angle), y = cos(angle)
                    // So far out that the outer corner of the text still keeps its distance from the border.
                    let along = x * w + y * h, room = along * along - w * w - h * h + (r - 4) * (r - 4)
                    let distance = max(0, room > 0 ? room.squareRoot() - along : 0)
                    return [(-x, -y), (x, -y), (-x, y), (x, y)].map { GraphRect(center: .init(x: $0 * distance, y: $1 * distance), width: label.width, height: label.height) }
                }
                return .init(label.text, frame: GraphScene.clearest(places, boxes: nodes.map(\.frame) + nodes.compactMap { $0.caption?.frame } + edges.compactMap { $0.label?.frame }, edges: edges) ?? places[0])
            }, outline: GraphNodeShape.circle.outline(in: frame))
        } }
        let placed = try MeasuredGraph(name: graph.name, nodes: zip(graph.nodes, owner).map { try $0.placed(in: $1) },
                                       groups: input.rings.map { .init(id: $0.id) }, edges: graph.edges)
        return try GraphScene(network: placed, frames: graph.nodes.indices.map { index in
            let node = graph.nodes[index], place = places[index]
            return .init(x: place.x - node.width / 2, y: place.y - prints[index].height / 2, width: node.width, height: node.height)
        }, center: .init(x: 0, y: 0)) { (groups($0, $1), []) }
    }

    private func requireCapabilities(for graph: MeasuredGraph) throws {
        for feature in GraphFeature.allCases where !capabilities.contains(feature) {
            if let element = graph.requiredFeatures[feature] { throw GraphIssue.unsupported(feature, provider: identity.name, element: element) }
        }
    }

    /// The nodes of a ring with their angles, ordered by the middle direction of their neighbors inside.
    private func arrange(_ ring: [Int], _ angle: [Double?], _ neighbors: [[Int]], _ reach: [Double], _ radius: Double) -> [(Int, Double)] {
        let wishes = ring.map { index -> Double? in
            let known = neighbors[index].compactMap { angle[$0] }
            let x = known.reduce(0) { $0 + cos($1) }, y = known.reduce(0) { $0 + sin($1) }
            return x * x + y * y > 1e-9 ? atan2(y, x) : nil
        }
        // Nodes without a neighbor inside keep their place in the input.
        let sorted = ring.indices.sorted { a, b in
            let p = wishes[a] ?? -.pi + 2 * .pi * Double(a) / Double(ring.count), q = wishes[b] ?? -.pi + 2 * .pi * Double(b) / Double(ring.count)
            return (p, a) < (q, b)
        }
        let need = radius > 0 ? CircularNetworkLayout.wedges(sorted.map { reach[ring[$0]] + nodeGap / 2 }, radius) : sorted.map { _ in 1 }
        let total = max(need.reduce(0, +), 1e-9)
        var next = -Double.pi / 2 - need[0] / total * .pi, angles: [Double] = []
        for wedge in need {
            let share = wedge / total * 2 * .pi
            angles.append(next + share / 2)
            next += share
        }
        // The whole ring turns to where its nodes are closest to their wishes.
        var x = 0.0, y = 0.0
        for (position, index) in sorted.enumerated() {
            guard let wish = wishes[index] else { continue }
            x += cos(wish - angles[position])
            y += sin(wish - angles[position])
        }
        let turn = x * x + y * y > 1e-9 ? atan2(y, x) : 0
        return zip(sorted, angles).map { (ring[$0], $1 + turn) }
    }
}
