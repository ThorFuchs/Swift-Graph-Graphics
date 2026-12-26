// SPDX-License-Identifier: Apache-2.0

/// A risk with what can cause it, what can follow from it, and what stands in between.
public struct BowTie: Hashable, Sendable, Codable {
    /// A threat or a consequence with its barriers, in the order in which they are met on the way from left to right.
    public struct Path: Hashable, Sendable, Codable {
        public let end: MeasuredNode
        public let barriers: [MeasuredNode]

        public init(_ end: MeasuredNode, barriers: [MeasuredNode] = []) {
            self.end = end
            self.barriers = barriers
        }
    }

    /// The moment in which control is lost.
    public let event: MeasuredNode
    /// What the event belongs to, above it.
    public let hazard: MeasuredNode?
    public let threats, consequences: [Path]

    public init(event: MeasuredNode, hazard: MeasuredNode? = nil, threats: [Path], consequences: [Path]) {
        self.event = event
        self.hazard = hazard
        self.threats = threats
        self.consequences = consequences
    }
}

/// A bow-tie: threats on the left, the event in the middle, consequences on the right, and barriers on the lines.
///
/// Every path has a row of its own, so its line runs level through all barriers and bends only next to the event.
public struct BowTieLayout: GraphLayoutProvider {
    public let rowGap, columnGap: Double
    /// The width in which the lines come together at the event.
    public let fanWidth: Double

    public init(rowGap: Double = 16, columnGap: Double = 24, fanWidth: Double = 64) {
        self.rowGap = rowGap
        self.columnGap = columnGap
        self.fanWidth = fanWidth
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "bow-tie", version: "1", options: "rowGap=\(rowGap);columnGap=\(columnGap);fanWidth=\(fanWidth)")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .nodeShapes] }

    public func layout(_ input: BowTie) throws -> GraphScene {
        guard [rowGap, columnGap, fanWidth].allSatisfy({ $0.isFinite && $0 >= 0 }), fanWidth > 0 else { throw GraphIssue.invalidGeometry }
        for node in [input.event, input.hazard].compactMap(\.self) + (input.threats + input.consequences).flatMap({ [$0.end] + $0.barriers }) where node.caption != nil {
            throw GraphIssue.unsupported(.captions, provider: identity.name, element: .node(node.id))
        }
        func node(_ value: MeasuredNode, _ center: GraphPoint) -> GraphScene.Node { .init(value, origin: .init(x: center.x - value.width / 2, y: center.y - value.height / 2)) }
        let event = node(input.event, .init(x: 0, y: 0))
        var threats: [[GraphScene.Node]] = [], consequences: [[GraphScene.Node]] = []
        for (paths, side) in [(input.threats, -1.0), (input.consequences, 1.0)] {
            // Nodes from the event outward. Threats and consequences share the outermost column.
            let rows = paths.map { side < 0 ? Array($0.barriers.reversed()) : $0.barriers }, columns = rows.map(\.count).max() ?? 0
            let widths = (0..<columns).map { column in rows.compactMap { $0.indices.contains(column) ? $0[column].width : nil }.max() ?? 0 }
            let heights = zip(rows, paths).map { row, path in (row + [path.end]).map(\.height).max() ?? 0 }
            var y = -(heights.reduce(0, +) + rowGap * Double(max(0, heights.count - 1))) / 2
            for (index, row) in rows.enumerated() {
                let level = y + heights[index] / 2
                y += heights[index] + rowGap
                var x = input.event.width / 2 + fanWidth, placed: [GraphScene.Node] = []
                for column in 0..<columns {
                    if row.indices.contains(column) { placed.append(node(row[column], .init(x: side * (x + widths[column] / 2), y: level))) }
                    x += widths[column] + columnGap
                }
                let end = paths[index].end, widest = paths.map(\.end.width).max() ?? 0
                placed.append(node(end, .init(x: side * (x + widest / 2), y: level)))
                if side < 0 { threats.append(placed.reversed()) } else { consequences.append(placed) }
            }
        }
        var edges: [GraphScene.Edge] = []
        func connect(_ a: GraphScene.Node, _ b: GraphScene.Node, _ section: GraphSection) {
            edges.append(.init(id: .init("\(a.id)/\(b.id)"), source: .node(a.id), target: .node(b.id), arrows: .forward, sections: [section]))
        }
        func side(_ node: GraphScene.Node, _ side: GraphSide) -> GraphPoint { node.value.shape.anchor(on: side, offset: 0, in: node.frame) }
        for row in threats {
            for (a, b) in zip(row, row.dropFirst()) { connect(a, b, .init(start: side(a, .right), segments: [.line(to: side(b, .left))])) }
            guard let last = row.last else { continue }
            connect(last, event, fan(from: side(last, .right), to: event, on: .left))
        }
        for row in consequences {
            guard let first = row.first else { continue }
            connect(event, first, fan(from: side(first, .left), to: event, on: .right).reversed())
            for (a, b) in zip(row, row.dropFirst()) { connect(a, b, .init(start: side(a, .right), segments: [.line(to: side(b, .left))])) }
        }
        var nodes = threats.flatMap(\.self) + [event] + consequences.flatMap(\.self)
        if let hazard = input.hazard {
            // Above the event, and out of the way of the lines, which stay inside the rows.
            let placed = node(hazard, .init(x: 0, y: event.frame.y - 28 - hazard.height / 2))
            nodes.insert(placed, at: 0)
            edges.insert(.init(id: .init("\(hazard.id)/\(event.id)"), source: .node(hazard.id), target: .node(event.id),
                               sections: [.init(start: side(placed, .bottom), segments: [.line(to: side(event, .top))])]), at: 0)
        }
        return try GraphScene(nodes: nodes, edges: edges).movedToOrigin()
    }

    /// Level at a barrier and straight toward the middle of the event at the other end.
    private func fan(from start: GraphPoint, to event: GraphScene.Node, on side: GraphSide) -> GraphSection {
        let frame = event.frame, near = side == .left ? frame.x : frame.maxX
        guard abs(start.y - frame.center.y) > 1e-9 else { return .init(start: start, segments: [.line(to: event.value.shape.anchor(on: side, offset: 0, in: frame))]) }
        // Where the lines of a side meet the event: spread over its middle part.
        let offset = max(-0.3, min(0.3, start.y / 240)) * frame.height, end = event.value.shape.anchor(on: side, offset: offset, in: frame)
        let bend = near + (side == .left ? -fanWidth : fanWidth), middle = (bend + end.x) / 2
        var segments: [GraphSegment] = []
        if abs(start.x - bend) > 0.01 { segments.append(.line(to: .init(x: bend, y: start.y))) }
        segments.append(.cubic(.init(x: middle, y: start.y), .init(x: middle, y: end.y), to: end))
        return .init(start: start, segments: segments)
    }
}
