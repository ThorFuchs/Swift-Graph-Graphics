// SPDX-License-Identifier: Apache-2.0
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Steps that start over after the last one, on a circle with arcs between them.
///
/// The edges give the order and have to form one circle through all nodes. The first node of the input stands at
/// `startAngle`. All steps are the same angle apart, and the circle is as small as boxes, arcs and labels allow.
public struct ProcessCycleLayout: GraphLayoutProvider {
    public let clockwise: Bool
    /// The shortest arc between two boxes, in points.
    public let stepGap: Double
    /// Radians, 0 to the right and growing clockwise.
    public let startAngle: Double

    public init(clockwise: Bool = true, stepGap: Double = 36, startAngle: Double = -.pi / 2) {
        self.clockwise = clockwise
        self.stepGap = stepGap
        self.startAngle = startAngle
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "process-cycle", version: "1", options: "clockwise=\(clockwise);stepGap=\(stepGap);startAngle=\(startAngle)")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .edgeLabels, .cycles, .nodeShapes] }

    public func layout(_ input: MeasuredGraph) throws -> GraphScene {
        guard stepGap.isFinite, stepGap >= 0, startAngle.isFinite else { throw GraphIssue.invalidGeometry }
        try requireCapabilities(for: input)
        try input.requireNetworkSize()
        guard !input.nodes.isEmpty else { return try GraphScene(nodes: [], edges: []) }
        let links = try Self.cycle(input)
        let count = links.count, step = 2 * Double.pi / Double(count) * (clockwise ? 1 : -1)
        var radius = 24.0
        while true {
            if let scene = try scene(input, links, radius: radius, step: step) { return try scene.movedToOrigin() }
            radius *= 1.04
            guard radius < GraphLimits.coordinate / 2 else { throw GraphIssue.tooLarge }
        }
    }

    /// The drawing with this radius, or `nil` if something has too little space.
    private func scene(_ input: MeasuredGraph, _ links: [(node: Int, edge: Int)], radius: Double, step: Double) throws -> GraphScene? {
        let count = links.count
        func point(_ angle: Double) -> GraphPoint { .init(x: radius * cos(angle), y: radius * sin(angle)) }
        let angles = links.indices.map { startAngle + Double($0) * step }
        var placed = [GraphScene.Node?](repeating: nil, count: count)
        for (position, link) in links.enumerated() {
            let node = input.nodes[link.node], frame = GraphRect(center: point(angles[position]), width: node.width, height: node.height)
            placed[link.node] = .init(node, origin: .init(x: frame.x, y: frame.y))
        }
        let nodes = placed.compactMap { $0 }
        // Neighbors on the circle are the closest boxes, but a wide box can also reach across a small circle.
        for a in nodes.indices { for b in nodes.indices.dropFirst(a + 1) where nodes[a].frame.insetBy(-4).intersects(nodes[b].frame.insetBy(-4)) { return nil } }

        var edges = [GraphScene.Edge?](repeating: nil, count: count), labels: [GraphRect] = []
        for (position, link) in links.enumerated() {
            let edge = input.edges[link.edge], from = nodes[link.node].outline, to = nodes[links[(position + 1) % count].node].outline
            /// Where the arc crosses an outline. `t` runs from 0 at the first center to 1 at the second.
            func border(_ outline: NodeOutline, leaving: Bool) -> Double? {
                var inside = leaving ? 0.0 : 1.0, outside = 0.5
                guard !outline.contains(point(angles[position] + outside * step)) else { return nil }
                for _ in 0..<40 {
                    let middle = (inside + outside) / 2
                    if outline.contains(point(angles[position] + middle * step)) { inside = middle } else { outside = middle }
                }
                return outside
            }
            guard let start = border(from, leaving: true), let end = border(to, leaving: false), (end - start) * abs(step) * radius >= stepGap else { return nil }
            let a = angles[position] + start * step, sweep = (end - start) * step
            let pieces = max(1, Int((abs(sweep) / (.pi / 4)).rounded(.up))), part = sweep / Double(pieces), arm = 4.0 / 3 * tan(part / 4)
            let segments = (0..<pieces).map { piece -> GraphSegment in
                let p = a + Double(piece) * part, q = p + part, u = point(p), v = point(q)
                return .cubic(.init(x: u.x - arm * u.y, y: u.y + arm * u.x), .init(x: v.x + arm * v.y, y: v.y - arm * v.x), to: v)
            }
            var label: GraphScene.Label?
            if let text = edge.label {
                // Outside the circle, at the middle of the arc.
                let middle = a + sweep / 2, x = cos(middle), y = sin(middle)
                let away = radius + abs(x) * text.width / 2 + abs(y) * text.height / 2 + 6
                let frame = GraphRect(center: .init(x: x * away, y: y * away), width: text.width, height: text.height)
                guard !labels.contains(where: { $0.insetBy(-4).intersects(frame) }), !nodes.contains(where: { $0.frame.insetBy(-4).intersects(frame) }) else { return nil }
                labels.append(frame)
                label = .init(text.text, frame: frame)
            }
            edges[link.edge] = .init(id: edge.id, source: edge.source, target: edge.target, arrows: edge.arrows,
                                     sections: [.init(start: point(a), segments: segments)], label: label, line: edge.line)
        }
        return try GraphScene(nodes: nodes, edges: edges.compactMap { $0 })
    }

    /// The nodes in their order from the first one, each with the edge that leaves it.
    private static func cycle(_ input: MeasuredGraph) throws -> [(node: Int, edge: Int)] {
        let indices = Dictionary(uniqueKeysWithValues: input.nodes.enumerated().map { ($1.id, $0) })
        var next = [(node: Int, edge: Int)?](repeating: nil, count: input.nodes.count)
        for (index, edge) in input.edges.enumerated() {
            guard let a = edge.source.nodeID.flatMap({ indices[$0] }), let b = edge.target.nodeID.flatMap({ indices[$0] }) else { continue }
            guard a != b, next[a] == nil else { throw GraphIssue.notACycle(input.nodes[a].id) }
            next[a] = (b, index)
        }
        var result: [(node: Int, edge: Int)] = [], current = 0, seen = Set<Int>()
        repeat {
            guard seen.insert(current).inserted, let link = next[current] else { throw GraphIssue.notACycle(input.nodes[current].id) }
            result.append((current, link.edge))
            current = link.node
        } while current != 0
        if seen.count < input.nodes.count, let lost = Set(input.nodes.indices).subtracting(seen).min() { throw GraphIssue.notACycle(input.nodes[lost].id) }
        return result
    }
}
