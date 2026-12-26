// SPDX-License-Identifier: Apache-2.0
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Depth on rings, ordered siblings around the root, clockwise from `startAngle`.
///
/// Each node reserves the wedge that the circle around its box covers on its ring, or the sum of
/// its children's wedges if that is larger. All rings move outward by the same distance until all
/// wedges fit a full turn, and the remaining angle is shared in proportion. Boxes therefore can't
/// overlap, also across the start angle. Labels stay horizontal.
///
/// Connectors leave radially, follow an arc between two rings and arrive radially, so they pass
/// no other box.
public struct RadialTreeLayout: GraphLayoutProvider {
    public let ringGap, nodeGap: Double
    /// Radians, 0 to the right and growing clockwise.
    public let startAngle: Double
    /// `.elbow` follows an arc between two rings, `.curve` swings from the parent to the child.
    public let connector: TreeConnector

    public init(ringGap: Double = 36, nodeGap: Double = 10, startAngle: Double = -.pi / 2, connector: TreeConnector = .elbow) {
        self.ringGap = ringGap
        self.nodeGap = nodeGap
        self.startAngle = startAngle
        self.connector = connector
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "radial-tree", version: "1", options: "ringGap=\(ringGap);nodeGap=\(nodeGap);startAngle=\(startAngle)" + (connector == .elbow ? "" : ";connector=\(connector.rawValue)"))
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes] }

    public func layout(_ input: [TreeItem]) throws -> GraphScene {
        guard ringGap.isFinite, nodeGap.isFinite, startAngle.isFinite, ringGap > 0, nodeGap >= 0 else {
            throw GraphIssue.invalidGeometry
        }
        let tree = try OrderedTree(input)
        let count = tree.nodes.count
        /// Radius of the circle around a box, with half the gap.
        let reach = tree.nodes.map { ($0.width * $0.width + $0.height * $0.height).squareRoot() / 2 + nodeGap / 2 }
        let rings = (tree.depth.max() ?? 0) + 1
        var ringReach = [Double](repeating: 0, count: rings)
        for index in 0..<count { ringReach[tree.depth[index]] = max(ringReach[tree.depth[index]], reach[index]) }
        var base = [0.0]
        for ring in 1..<max(rings, 2) where ring < rings { base.append(base[ring - 1] + ringReach[ring - 1] + ringGap + ringReach[ring]) }

        /// The wedge every subtree needs if all rings move outward by `shift`.
        func wedges(_ shift: Double) -> [Double] {
            var own = [Double](repeating: 0, count: count), below = own
            for index in stride(from: count - 1, to: 0, by: -1) {
                let radius = base[tree.depth[index]] + shift
                own[index] = max(2 * asin(min(1, reach[index] / radius)), below[index])
                below[tree.parent[index]] += own[index]
            }
            own[0] = below[0]
            return own
        }
        var shift = 0.0
        var need = wedges(shift)
        if need[0] > 2 * .pi {
            var low = 0.0
            shift = ringGap
            while wedges(shift)[0] > 2 * .pi && shift < GraphLimits.coordinate {
                low = shift
                shift *= 2
            }
            for _ in 0..<40 {
                let middle = (low + shift) / 2
                if wedges(middle)[0] > 2 * .pi { low = middle } else { shift = middle }
            }
            need = wedges(shift)
        }
        /// The root stays in the center.
        let radii = base.enumerated().map { $0 == 0 ? 0 : $1 + shift }

        var wedge = [Double](repeating: 0, count: count), angle = wedge
        wedge[0] = 2 * .pi
        angle[0] = startAngle + .pi
        for index in 0..<count {
            let children = tree.children[index]
            let total = children.reduce(0) { $0 + need[$1] }
            var start = angle[index] - wedge[index] / 2
            for child in children {
                wedge[child] = wedge[index] * need[child] / total
                angle[child] = start + wedge[child] / 2
                start += wedge[child]
            }
        }
        func polar(_ radius: Double, _ angle: Double) -> GraphPoint { .init(x: radius * cos(angle), y: radius * sin(angle)) }
        let frames = (0..<count).map { index in
            GraphRect(center: polar(radii[tree.depth[index]], angle[index]),
                      width: tree.nodes[index].width, height: tree.nodes[index].height)
        }
        var edges: [GraphScene.Edge] = []
        for index in 1..<max(count, 1) {
            let parent = tree.parent[index], ring = tree.depth[index]
            let radius = radii[ring], inner = radii[ring - 1]
            // Midway between the two rings' reserved bands.
            let middle = (inner + ringReach[ring - 1] + radius - ringReach[ring]) / 2
            let from = ring == 1 ? angle[index] : angle[parent], to = angle[index]
            let start = polar(inner + exit(tree.nodes[parent], from), from)
            let end = polar(radius - exit(tree.nodes[index], to), to)
            var segments: [GraphSegment] = []
            // A curve across more than a third of a turn would come too close to the parent.
            if connector == .curve, abs(to - from) > 1e-9, abs(to - from) < 2 * .pi / 3 {
                // It leaves toward a point below the child and arrives radially, so it bends only once.
                let center = polar(inner, from), aim = polar(middle, to)
                let way = atan2(aim.y - center.y, aim.x - center.x), out = exit(tree.nodes[parent], way)
                let leave = GraphPoint(x: center.x + out * cos(way), y: center.y + out * sin(way))
                edges.append(tree.edge(to: index, sections: [.init(start: leave, segments: [
                    .cubic(leave.interpolated(to: aim, 2.0 / 3), end.interpolated(to: aim, 2.0 / 3), to: end),
                ])]))
                continue
            }
            if abs(to - from) > 1e-9 {
                segments.append(.line(to: polar(middle, from)))
                let pieces = max(1, Int((abs(to - from) / (.pi / 4)).rounded(.up)))
                let step = (to - from) / Double(pieces), handle = 4.0 / 3 * tan(step / 4) * middle
                for piece in 0..<pieces {
                    let a = from + Double(piece) * step, b = a + step
                    let p = polar(middle, a), q = polar(middle, b)
                    segments.append(.cubic(.init(x: p.x - handle * sin(a), y: p.y + handle * cos(a)),
                                           .init(x: q.x + handle * sin(b), y: q.y - handle * cos(b)), to: q))
                }
            }
            segments.append(.line(to: end))
            edges.append(tree.edge(to: index, sections: [.init(start: start, segments: segments)]))
        }
        // The upper left of the drawing is the origin.
        let left = frames.map(\.x).min() ?? 0, top = frames.map(\.y).min() ?? 0
        return try GraphScene(
            nodes: zip(tree.nodes, frames).map { .init($0, origin: .init(x: $1.x - left, y: $1.y - top)) },
            edges: edges.map { edge in
                .init(id: edge.id, source: edge.source, target: edge.target, sections: edge.sections.map { $0.translated(x: -left, y: -top) }, line: edge.line)
            })
    }

    /// Distance from the center of a box to its border in a direction.
    private func exit(_ node: MeasuredNode, _ angle: Double) -> Double {
        let x = abs(cos(angle)), y = abs(sin(angle))
        return min(x > 1e-12 ? node.width / 2 / x : .infinity, y > 1e-12 ? node.height / 2 / y : .infinity)
    }
}
