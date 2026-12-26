// SPDX-License-Identifier: Apache-2.0

/// Causes and effects with their direction, and the loops they form.
public struct CausalGraph: Hashable, Sendable, Codable {
    public enum Polarity: String, Hashable, Sendable, Codable {
        /// More of the cause leads to more of the effect, and less to less.
        case same
        /// More of the cause leads to less of the effect.
        case opposite
    }

    public enum LoopKind: String, Hashable, Sendable, Codable {
        /// A change makes itself stronger: an even number of opposite links.
        case reinforcing
        /// A change works against itself: an odd number of opposite links.
        case balancing
    }

    public struct Link: Hashable, Sendable, Codable, Identifiable {
        public let id: EdgeID
        public let source, target: NodeID
        public let polarity: Polarity
        /// The sign next to the arrowhead, usually `+` or `−`.
        public let sign: MeasuredLabel
        public let line: GraphLine?

        public init(id: EdgeID, source: NodeID, target: NodeID, polarity: Polarity, sign: MeasuredLabel, line: GraphLine? = nil) {
            self.id = id
            self.source = source
            self.target = target
            self.polarity = polarity
            self.sign = sign
            self.line = line
        }
    }

    public struct Loop: Hashable, Sendable, Codable {
        /// Stands in the middle of the loop, usually with `R` or `B` for its kind and a name as caption.
        public let mark: MeasuredNode
        /// Every node of the loop once, along its links.
        public let nodes: [NodeID]

        public init(_ mark: MeasuredNode, nodes: [NodeID]) {
            self.mark = mark
            self.nodes = nodes
        }
    }

    public let nodes: [MeasuredNode]
    public let links: [Link]
    public let loops: [Loop]

    public init(nodes: [MeasuredNode], links: [Link], loops: [Loop] = []) {
        self.nodes = nodes
        self.links = links
        self.loops = loops
    }

    /// Whether a way through these nodes and back reinforces or balances a change. Compute it to label the mark of a loop.
    ///
    /// Throws ``GraphIssue/notACycle(_:)`` for a node without a link to the next one.
    public func kind(of nodes: [NodeID]) throws -> LoopKind {
        try links(of: nodes).count { links[$0].polarity == .opposite } % 2 == 0 ? .reinforcing : .balancing
    }

    func links(of loop: [NodeID]) throws -> [Int] {
        guard let first = loop.first, Set(loop).count == loop.count else { throw GraphIssue.notACycle(loop.first ?? "") }
        return try zip(loop, loop.dropFirst() + [first]).map { a, b in
            guard let link = links.firstIndex(where: { $0.source == a && $0.target == b }) else { throw GraphIssue.notACycle(a) }
            return link
        }
    }
}

/// A causal loop diagram: names joined by arcs that bend around the middle of their loop, with a sign at every arrowhead.
///
/// Names stand as in ``ForceNetworkLayout``. A link that belongs to no loop is straight where the way is free.
public struct CausalLoopLayout: GraphLayoutProvider {
    public let linkLength, nodeGap: Double

    public init(linkLength: Double = 84, nodeGap: Double = 24) {
        self.linkLength = linkLength
        self.nodeGap = nodeGap
    }

    public var identity: GraphLayoutIdentity { .init(name: "causal-loop", version: "1", options: "linkLength=\(linkLength);nodeGap=\(nodeGap)") }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .edgeLabels, .parallelEdges, .cycles, .nodeShapes] }

    public func layout(_ input: CausalGraph) throws -> GraphScene {
        guard linkLength.isFinite, nodeGap.isFinite, linkLength > 0, nodeGap >= 0 else { throw GraphIssue.invalidGeometry }
        let graph = try MeasuredGraph(nodes: input.nodes, edges: input.links.map {
            .init(id: $0.id, source: .node($0.source), target: .node($0.target), label: $0.sign, line: $0.line)
        })
        for feature in GraphFeature.allCases where !capabilities.contains(feature) {
            if let element = graph.requiredFeatures[feature] { throw GraphIssue.unsupported(feature, provider: identity.name, element: element) }
        }
        try graph.requireNetworkSize()
        let indices = Dictionary(uniqueKeysWithValues: input.nodes.enumerated().map { ($1.id, $0) })
        let loops = try input.loops.map { try input.links(of: $0.nodes) }
        let neighbors = graph.neighbors(indices)
        let centers = StressPlacement(sizes: input.nodes.map { ($0.width, $0.height) }, links: neighbors.enumerated().flatMap { a, others in others.filter { a < $0 }.map { (a, $0, 0) } },
                                      linkGap: linkLength, nodeGap: nodeGap).centers()
        let nodes = zip(input.nodes, centers).map { GraphScene.Node($0, origin: .init(x: $1.x - $0.width / 2, y: $1.y - $0.height / 2)) }

        let middles = input.loops.map { loop in
            let members = loop.nodes.compactMap { indices[$0] }.map { centers[$0] }, count = Double(max(1, members.count))
            return GraphPoint(x: members.reduce(0) { $0 + $1.x } / count, y: members.reduce(0) { $0 + $1.y } / count)
        }
        var bends = [Double](repeating: 0, count: input.links.count), bent = Set<Int>()
        for (loop, middle) in zip(loops, middles) {
            for link in loop where bent.insert(link).inserted {
                guard let a = indices[input.links[link].source], let b = indices[input.links[link].target] else { continue }
                let p = centers[a], q = centers[b], length = max(p.distance(to: q), 1e-9), center = p.interpolated(to: q, 0.5)
                // Away from the middle of the loop. In a loop of two both arcs bend to the left of their way, which keeps them apart.
                let outward = (center.x - middle.x) * (q.y - p.y) / length - (center.y - middle.y) * (q.x - p.x) / length
                bends[link] = (outward < -1 ? -1 : 1) * (loop.count == 2 ? 0.3 : 0.2) * length
            }
        }
        let router = NetworkRouter(nodes: nodes)
        var sections: [Int: GraphSection] = [:], diagnostics: [GraphDiagnostic] = []
        for (index, link) in input.links.enumerated() {
            // Two links between the same names in the same direction, or a link back that no loop bends.
            if bends[index] == 0, input.links.enumerated().contains(where: { $0 != index && Set([$1.source, $1.target]) == Set([link.source, link.target]) }) { bends[index] = 18 + 6 * Double(index % 3) }
            guard link.source != link.target else { throw GraphIssue.unsupported(.selfLoops, provider: identity.name, element: .edge(link.id)) }
            guard let found = router.arc(from: link.source, to: link.target, bow: bends[index]) else {
                diagnostics.append(.init(.missingRoute, element: .edge(link.id), message: "One end lies inside the other"))
                continue
            }
            if found.hits > 0 { diagnostics.append(.init(.approximated, element: .edge(link.id), message: "The line crosses another box")) }
            sections[index] = found.section
        }
        let lines = sections.mapValues { $0.flattened(steps: 40) }

        // A mark stands in the middle of its loop, or as near as it finds room.
        var taken = nodes.map(\.frame), marks: [GraphScene.Node] = []
        for (loop, middle) in zip(input.loops, middles) {
            let size = loop.mark.footprint
            func place(_ step: Int) -> GraphRect {
                // A spiral in whole eighths of a turn.
                let (x, y) = [(1.0, 0.0), (0.7071, 0.7071), (0, 1), (-0.7071, 0.7071), (-1, 0), (-0.7071, -0.7071), (0, -1), (0.7071, -0.7071)][step % 8], distance = Double(step) * 0.75
                return .init(center: .init(x: middle.x + x * distance, y: middle.y + y * distance), width: size.width, height: size.height)
            }
            func covers(_ frame: GraphRect, lines count: Bool) -> Bool {
                taken.contains { $0.insetBy(-4).intersects(frame) } || count && lines.values.contains { line in zip(line, line.dropFirst()).contains { frame.insetBy(-3).crosses($0, $1) } }
            }
            // Close to the middle also free of lines. Farther away it would no longer belong to the loop.
            var step = (0..<80).first { !covers(place($0), lines: true) } ?? 0
            while covers(place(step), lines: false) { step += 1 }
            let frame = place(step)
            taken.append(frame)
            marks.append(.init(loop.mark, origin: .init(x: frame.center.x - loop.mark.width / 2, y: frame.y)))
        }
        let edges = input.links.enumerated().map { index, link in
            GraphScene.Edge(id: link.id, source: .node(link.source), target: .node(link.target), arrows: .forward, sections: sections[index].map { [$0] } ?? [],
                            label: lines[index].map { sign(link.sign, beside: $0, others: lines.filter { $0.key != index }.map(\.value), taken: &taken) }, line: link.line)
        }
        return try GraphScene(nodes: nodes + marks, edges: edges, diagnostics: diagnostics).movedToOrigin()
    }

    /// The place next to the arrowhead that covers the least.
    private func sign(_ label: MeasuredLabel, beside line: [GraphPoint], others: [[GraphPoint]], taken: inout [GraphRect]) -> GraphScene.Label {
        var best: (frame: GraphRect, cost: Double)?
        let end = line[line.count - 1]
        for (order, distance) in [15.0, 21, 27].enumerated() {
            guard let index = line.lastIndex(where: { $0.distance(to: end) >= distance }), index + 1 < line.count else { continue }
            // A straight line has no points on the way.
            let b = line[index + 1], from = line[index], length = max(from.distance(to: b), 1e-9), a = b.interpolated(to: from, min(1, max(0, distance - b.distance(to: end)) / length))
            for side in [-1.0, 1.0] {
                let nx = (b.y - from.y) / length * side, ny = -(b.x - from.x) / length * side
                let away = abs(nx) * label.width / 2 + abs(ny) * label.height / 2 + 4
                let frame = GraphRect(center: .init(x: a.x + nx * away, y: a.y + ny * away), width: label.width, height: label.height)
                var cost = Double(order) + 40 * Double(taken.count { $0.intersects(frame) }) + 8 * Double(others.count { line in zip(line, line.dropFirst()).contains { frame.crosses($0, $1) } })
                cost += side > 0 ? 0.1 : 0
                if cost < best?.cost ?? .infinity { best = (frame, cost) }
            }
        }
        let frame = best?.frame ?? .init(center: line[line.count / 2], width: label.width, height: label.height)
        taken.append(frame)
        return .init(label.text, frame: frame)
    }
}
