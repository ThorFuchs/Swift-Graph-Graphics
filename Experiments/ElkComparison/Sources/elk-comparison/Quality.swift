// SPDX-License-Identifier: Apache-2.0
import Foundation
import GraphGraphicsCore

/// What can be counted in a scene, independent of the provider.
struct Quality {
    /// Ends of visible edges farther than 2 points from their port, or from the border of their node or group.
    var looseEnds = 0
    var missingRoutes = 0
    var nodeOverlaps = 0
    /// Edges that run through a node they aren't attached to.
    var edgesThroughNodes = 0
    /// Label boxes that cover a node or another label.
    var labelOverlaps = 0
    /// Points where the routes of two edges cross.
    var crossings = 0
    /// All turns of all routes in units of 90°. Comparable between curves and corners.
    var turns = 0.0
    /// Total route length in points.
    var length = 0.0
    var width = 0.0, height = 0.0

    init(_ scene: GraphScene) {
        width = scene.width
        height = scene.height
        let frames = Dictionary(uniqueKeysWithValues: scene.nodes.map { (GraphElementID.node($0.id), $0.frame) } + scene.groups.map { (.group($0.id), $0.frame) })
        struct Piece { let a, b: GraphPoint; let edge: Int }
        var pieces: [Piece] = []
        let nodes = scene.nodes
        let byID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        for (index, edge) in scene.edges.enumerated() where !edge.isConstraint {
            guard let first = edge.sections.first, let last = edge.sections.last else {
                missingRoutes += 1
                continue
            }
            for (endpoint, point) in [(edge.source, first.startTip ?? first.start), (edge.target, last.endTip ?? last.end)] {
                var distance = border(point, frames[endpoint.element]!)
                if case .node(let id, let port?) = endpoint, let node = byID[id], let anchor = node.value.ports.first(where: { $0.id == port })?.anchor(in: node.frame) {
                    distance = hypot(point.x - anchor.x, point.y - anchor.y)
                }
                if distance > 2 { looseEnds += 1 }
            }
            var through = Set<NodeID>()
            for section in edge.sections {
                let points = section.flattened(steps: 8)
                for (a, b) in zip(points, points.dropFirst()) where a != b {
                    length += hypot(b.x - a.x, b.y - a.y)
                    pieces.append(.init(a: a, b: b, edge: index))
                    for node in nodes where !through.contains(node.id) && node.id != edge.source.nodeID && node.id != edge.target.nodeID {
                        if Self.hits(a, b, node.frame.insetBy(1)) { through.insert(node.id) }
                    }
                }
                let directions = zip(points, points.dropFirst()).filter { $0 != $1 }.map { atan2($1.y - $0.y, $1.x - $0.x) }
                for (a, b) in zip(directions, directions.dropFirst()) { turns += abs(remainder(b - a, 2 * .pi)) / (.pi / 2) }
            }
            edgesThroughNodes += through.count
        }
        for (index, node) in nodes.enumerated() {
            for other in nodes[(index + 1)...] where node.frame.intersects(other.frame, tolerance: 0.1) { nodeOverlaps += 1 }
        }
        let labels = scene.edges.compactMap(\.label?.frame)
        for (index, label) in labels.enumerated() {
            labelOverlaps += nodes.count { $0.frame.intersects(label, tolerance: 1) }
            labelOverlaps += labels[(index + 1)...].count { $0.intersects(label, tolerance: 1) }
        }
        // A sweep over x keeps 500 nodes fast.
        pieces.sort { min($0.a.x, $0.b.x) < min($1.a.x, $1.b.x) }
        var active: [Piece] = []
        for piece in pieces {
            let left = min(piece.a.x, piece.b.x)
            active.removeAll { max($0.a.x, $0.b.x) < left }
            crossings += active.count { $0.edge != piece.edge && Self.cross($0.a, $0.b, piece.a, piece.b) }
            active.append(piece)
        }
        func border(_ point: GraphPoint, _ frame: GraphRect) -> Double {
            let dx = max(frame.x - point.x, point.x - frame.maxX), dy = max(frame.y - point.y, point.y - frame.maxY)
            return dx <= 0 && dy <= 0 ? min(-dx, -dy) : hypot(max(dx, 0), max(dy, 0))
        }
    }

    /// A proper crossing: both pieces have points on both sides of the other. Touching ends don't count.
    static func cross(_ a: GraphPoint, _ b: GraphPoint, _ c: GraphPoint, _ d: GraphPoint) -> Bool {
        func side(_ p: GraphPoint, _ q: GraphPoint, _ r: GraphPoint) -> Double { (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) }
        let e = 1e-6
        let one = side(a, b, c), two = side(a, b, d), three = side(c, d, a), four = side(c, d, b)
        return ((one > e && two < -e) || (one < -e && two > e)) && ((three > e && four < -e) || (three < -e && four > e))
    }

    /// Whether a piece has a point inside the box (Liang–Barsky).
    static func hits(_ a: GraphPoint, _ b: GraphPoint, _ box: GraphRect) -> Bool {
        var from = 0.0, to = 1.0
        for (start, delta, low, high) in [(a.x, b.x - a.x, box.x, box.maxX), (a.y, b.y - a.y, box.y, box.maxY)] {
            if delta == 0 {
                if start <= low || start >= high { return false }
            } else {
                let one = (low - start) / delta, two = (high - start) / delta
                from = max(from, min(one, two))
                to = min(to, max(one, two))
            }
        }
        return from < to
    }
}

/// How far the common nodes move, in points, after the best common shift: median and maximum.
func displacement(_ before: GraphScene, _ after: GraphScene) -> (median: Double, maximum: Double) {
    let old = Dictionary(uniqueKeysWithValues: before.nodes.map { ($0.id, $0.frame.center) })
    let moves = after.nodes.compactMap { node in old[node.id].map { (node.frame.center.x - $0.x, node.frame.center.y - $0.y) } }
    let xs = moves.map(\.0).sorted(), ys = moves.map(\.1).sorted()
    let dx = xs[xs.count / 2], dy = ys[ys.count / 2]
    let distances = moves.map { hypot($0.0 - dx, $0.1 - dy) }.sorted()
    return (distances[distances.count / 2], distances[distances.count - 1])
}
