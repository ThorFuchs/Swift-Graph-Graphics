// SPDX-License-Identifier: Apache-2.0
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Draws the edges of a network between boxes that are already placed.
///
/// A line runs straight from box to box. If another box is in the way, or two edges join the same
/// boxes, it bows to one side. Parallel edges and loops never share a line. A label stands beside
/// its line, where it covers no box and the fewest lines.
struct NetworkRouter {
    /// Free space between a line and a box it passes.
    static let clearance = 5.0
    private static let parallelGap = 16.0

    private let outlines: [GraphElementID: NodeOutline]
    /// The boxes that lines go around.
    private let obstacles: [(id: GraphElementID, frame: GraphRect)]
    /// Bows turn toward this point when both sides are free.
    let center: GraphPoint

    init(nodes: [GraphScene.Node], groups: [GraphScene.Group] = [], center: GraphPoint? = nil) {
        var outlines: [GraphElementID: NodeOutline] = [:]
        for node in nodes { outlines[.node(node.id)] = node.outline }
        for group in groups { outlines[.group(group.id)] = .init(frame: group.frame) }
        self.outlines = outlines
        // A group's title is an obstacle, its box isn't.
        obstacles = nodes.map { (.node($0.id), $0.frame) } + groups.compactMap { group in group.label.map { (.group(group.id), $0.frame) } }
        if let center {
            self.center = center
        } else {
            var bounds = nodes.first?.frame ?? .init(x: 0, y: 0, width: 0, height: 0)
            for node in nodes { bounds.formUnion(node.frame) }
            self.center = bounds.center
        }
    }

    /// - Parameter prepared: Lines, by edge index, that a layout has already drawn. They only get their labels here.
    func route(_ edges: [MeasuredEdge], prepared: [Int: GraphSection] = [:]) -> (edges: [GraphScene.Edge], diagnostics: [GraphDiagnostic]) {
        struct Pair: Hashable { let a, b: GraphElementID }
        var together: [Pair: [Int]] = [:]
        for (index, edge) in edges.enumerated() where !edge.isConstraint && prepared[index] == nil {
            let a = edge.source.element, b = edge.target.element
            let pair = a.description <= b.description ? Pair(a: a, b: b) : Pair(a: b, b: a)
            together[pair, default: []].append(index)
        }
        var sections = [GraphSection?](repeating: nil, count: edges.count)
        var diagnostics: [GraphDiagnostic] = []
        for (index, section) in prepared { sections[index] = section }
        for (first, edge) in edges.enumerated() where !edge.isConstraint && prepared[first] == nil {
            let a = edge.source.element, b = edge.target.element
            let pair = a.description <= b.description ? Pair(a: a, b: b) : Pair(a: b, b: a)
            guard let members = together[pair], members.first == first, let start = outlines[pair.a], let end = outlines[pair.b] else { continue }
            if pair.a == pair.b {
                let side = freeSide(of: start, id: pair.a)
                for (position, index) in members.enumerated() { sections[index] = loop(on: start, side: side, position: position) }
                continue
            }
            var used: [Double] = []
            for (position, index) in members.enumerated() {
                let base = (Double(position) - Double(members.count - 1) / 2) * Self.parallelGap
                guard let found = curve(from: start, to: end, ids: [pair.a, pair.b], base: base, used: used) else {
                    diagnostics.append(.init(.missingRoute, element: .edge(edges[index].id), message: "One end lies inside the other"))
                    continue
                }
                used.append(found.bow)
                if found.hits > 0 {
                    diagnostics.append(.init(.approximated, element: .edge(edges[index].id), message: "The line crosses another box"))
                }
                sections[index] = edges[index].source.element == pair.a ? found.section : found.section.reversed()
            }
        }
        let labels = place(edges, sections: sections)
        return (edges.indices.map { index in
            let edge = edges[index]
            return .init(id: edge.id, source: edge.source, target: edge.target, arrows: edge.arrows, sections: sections[index].map { [$0] } ?? [],
                         label: labels[index], isConstraint: edge.isConstraint, line: edge.line)
        }, diagnostics)
    }

    // MARK: Lines

    private func curve(from first: NodeOutline, to second: NodeOutline, ids: Set<GraphElementID>, base: Double,
                       used: [Double]) -> (section: GraphSection, bow: Double, hits: Int)? {
        let a = first.frame, b = second.frame
        let distance = a.center.distance(to: b.center)
        guard distance > 1e-6 else { return nil }
        // Positive bows go to the left of the way from a to b in a drawing with y down.
        let nx = (b.center.y - a.center.y) / distance, ny = -(b.center.x - a.center.x) / distance
        let middle = a.center.interpolated(to: b.center, 0.5)
        let inward = (center.x - middle.x) * nx + (center.y - middle.y) * ny >= 0 ? 1.0 : -1.0
        var bows = [base]
        for step in 1...8 {
            let shift = Double(step) * max(12, distance * 0.06)
            bows += [base + inward * shift, base - inward * shift]
        }
        var reach = GraphRect(x: min(a.x, b.x), y: min(a.y, b.y), width: 0, height: 0)
        reach.formUnion(a)
        reach.formUnion(b)
        let near = obstacles.filter { !ids.contains($0.id) }.map { $0.frame.insetBy(-Self.clearance) }
        var best: (section: GraphSection, bow: Double, hits: Int)?
        for bow in bows where used.allSatisfy({ abs($0 - bow) >= Self.parallelGap * 0.75 }) {
            guard let section = Self.section(from: first, to: second, bow: bow, normal: (nx, ny)) else { continue }
            let hits = Self.hits(section, near)
            if hits < best?.hits ?? .max { best = (section, bow, hits) }
            if hits == 0 { break }
        }
        return best
    }

    /// A line or a symmetric curve between two centers, cut at both outlines. `bow` is its height in the middle.
    private static func section(from a: NodeOutline, to b: NodeOutline, bow: Double, normal: (x: Double, y: Double)) -> GraphSection? {
        let p = a.frame.center, q = b.frame.center
        if abs(bow) < 0.01 {
            guard let start = a.exit(toward: q), let end = b.exit(toward: p), !a.contains(q), !b.contains(p),
                  (end.x - start.x) * (q.x - p.x) + (end.y - start.y) * (q.y - p.y) > 1e-6 else { return nil }
            return .init(start: start, segments: [.line(to: end)])
        }
        // Both controls at 4/3 of the bow put the middle of the curve at the bow.
        let height = bow * 4 / 3
        let c = p.interpolated(to: q, 0.25), d = p.interpolated(to: q, 0.75)
        let curve = Cubic(p, .init(x: c.x + normal.x * height, y: c.y + normal.y * height), .init(x: d.x + normal.x * height, y: d.y + normal.y * height), q)
        guard let from = curve.crossing(of: a, leaving: true), let to = curve.crossing(of: b, leaving: false), to - from > 1e-3 else { return nil }
        let cut = curve.part(from, to)
        return .init(start: cut.a, segments: [.cubic(cut.b, cut.c, to: cut.d)])
    }

    private static func hits(_ section: GraphSection, _ boxes: [GraphRect]) -> Int {
        let points = section.flattened(steps: 24)
        var reach = GraphRect(x: points[0].x, y: points[0].y, width: 0, height: 0)
        for point in points { reach.formUnion(point) }
        return boxes.count { box in
            box.intersects(reach, tolerance: -1e-9) && zip(points, points.dropFirst()).contains { box.crosses($0, $1) }
        }
    }

    // MARK: Loops

    private func freeSide(of outline: NodeOutline, id: GraphElementID) -> GraphSide {
        let frame = outline.frame
        let sides: [GraphSide] = frame.center.y <= center.y ? [.top, .right, .left, .bottom] : [.bottom, .right, .left, .top]
        let others = obstacles.filter { $0.id != id }.map(\.frame)
        return sides.min { a, b in
            func hits(_ side: GraphSide) -> Int { Self.hits(loop(on: outline, side: side, position: 0), others) }
            return hits(a) < hits(b)
        } ?? .top
    }

    private func loop(on outline: NodeOutline, side: GraphSide, position: Int) -> GraphSection {
        let frame = outline.frame
        let across = side == .top || side == .bottom ? frame.width : frame.height
        let half = min(across * 0.3, 14 + Double(position) * 6), height = 34 + Double(position) * 16
        let sign = side == .top || side == .left ? -1.0 : 1.0
        func point(_ along: Double, _ out: Double) -> GraphPoint {
            switch side {
            case .top: .init(x: frame.center.x + along, y: frame.y - out)
            case .bottom: .init(x: frame.center.x + along, y: frame.maxY + out)
            case .left, .right: .init(x: (sign < 0 ? frame.x : frame.maxX) + sign * out, y: frame.center.y + along)
            }
        }
        let start = outline.border(behind: point(-half, 0), side: side), end = outline.border(behind: point(half, 0), side: side)
        return .init(start: start, segments: [.cubic(point(-half * 1.6, height), point(half * 1.6, height), to: end)])
    }

    // MARK: Labels

    private func place(_ edges: [MeasuredEdge], sections: [GraphSection?]) -> [GraphScene.Label?] {
        guard edges.contains(where: { $0.label != nil }) else { return .init(repeating: nil, count: edges.count) }
        let lines = sections.map { $0?.flattened(steps: 12) ?? [] }
        var taken: [GraphRect] = []
        return edges.indices.map { index in
            guard let label = edges[index].label, let section = sections[index] else { return nil }
            let points = section.flattened(steps: 40)
            var best: (frame: GraphRect, cost: Double)?
            for (order, t) in [0.5, 0.42, 0.58, 0.34, 0.66, 0.26, 0.74].enumerated() {
                let (point, direction) = Self.point(on: points, at: t)
                for side in [-1.0, 1.0] {
                    // The box touches the line's tangent at a distance of 4 points.
                    let nx = direction.y * side, ny = -direction.x * side
                    let distance = abs(nx) * label.width / 2 + abs(ny) * label.height / 2 + 4 + max(0, (edges[index].line?.width ?? 1) - 1)
                    let frame = GraphRect(center: .init(x: point.x + nx * distance, y: point.y + ny * distance), width: label.width, height: label.height)
                    var cost = Double(order) * 0.4 + (side > 0 ? 0.1 : 0)
                    cost += 40 * Double(obstacles.count { $0.frame.intersects(frame) })
                    cost += 40 * Double(taken.count { $0.intersects(frame) })
                    cost += 5 * Double(lines.count { line in zip(line, line.dropFirst()).contains { frame.crosses($0, $1) } })
                    if cost < best?.cost ?? .infinity { best = (frame, cost) }
                }
            }
            guard let best else { return nil }
            taken.append(best.frame)
            return .init(label.text, frame: best.frame)
        }
    }

    /// The point at a share of a polyline's length, and the unit direction there.
    private static func point(on points: [GraphPoint], at share: Double) -> (GraphPoint, GraphPoint) {
        let lengths = zip(points, points.dropFirst()).map { $0.distance(to: $1) }
        var rest = lengths.reduce(0, +) * share
        for (index, length) in lengths.enumerated() where length > 0 {
            if rest <= length || index == lengths.count - 1 {
                let a = points[index], b = points[index + 1]
                return (a.interpolated(to: b, min(1, rest / length)), .init(x: (b.x - a.x) / length, y: (b.y - a.y) / length))
            }
            rest -= length
        }
        return (points[0], .init(x: 1, y: 0))
    }
}

private struct Cubic {
    let a, b, c, d: GraphPoint

    init(_ a: GraphPoint, _ b: GraphPoint, _ c: GraphPoint, _ d: GraphPoint) { (self.a, self.b, self.c, self.d) = (a, b, c, d) }

    func split(_ t: Double) -> (Cubic, Cubic) {
        let p = a.interpolated(to: b, t), q = b.interpolated(to: c, t), r = c.interpolated(to: d, t)
        let s = p.interpolated(to: q, t), u = q.interpolated(to: r, t), m = s.interpolated(to: u, t)
        return (.init(a, p, s, m), .init(m, u, r, d))
    }

    func part(_ from: Double, _ to: Double) -> Cubic { split(to).0.split(from / to).1 }

    /// Where the curve last leaves the box around its start, or first enters the box around its end.
    func crossing(of box: NodeOutline, leaving: Bool) -> Double? {
        let steps = 64
        func inside(_ t: Double) -> Bool { box.contains(split(t).0.d) }
        let order = leaving ? Array(stride(from: steps - 1, through: 1, by: -1)) : Array(1..<steps)
        // Searched from the far end, so a curve that touches the box twice is cut where the free part begins.
        guard let step = order.first(where: { inside(Double($0) / Double(steps)) }) ?? (leaving ? 0 : steps) as Int?,
              leaving ? step < steps - 1 : step > 1 else { return nil }
        var inner = Double(step) / Double(steps), outer = Double(step + (leaving ? 1 : -1)) / Double(steps)
        for _ in 0..<40 {
            let middle = (inner + outer) / 2
            if inside(middle) { inner = middle } else { outer = middle }
        }
        return outer
    }
}

extension GraphRect {
    /// Where the way from the center to a point leaves the box.
    func exit(toward point: GraphPoint) -> GraphPoint? {
        let dx = point.x - center.x, dy = point.y - center.y
        guard abs(dx) + abs(dy) > 1e-9 else { return nil }
        let t = min(abs(dx) > 1e-12 ? width / 2 / abs(dx) : .infinity, abs(dy) > 1e-12 ? height / 2 / abs(dy) : .infinity)
        return .init(x: center.x + dx * t, y: center.y + dy * t)
    }

    /// Whether a straight line touches the inside of the box.
    package func crosses(_ a: GraphPoint, _ b: GraphPoint) -> Bool {
        var low = 0.0, high = 1.0
        for (start, delta, minimum, maximum) in [(a.x, b.x - a.x, x, maxX), (a.y, b.y - a.y, y, maxY)] {
            if abs(delta) < 1e-12 {
                if start <= minimum || start >= maximum { return false }
                continue
            }
            let t1 = (minimum - start) / delta, t2 = (maximum - start) / delta
            low = max(low, min(t1, t2))
            high = min(high, max(t1, t2))
        }
        return high - low > 1e-9
    }

    func translated(x dx: Double, y dy: Double) -> GraphRect { .init(x: x + dx, y: y + dy, width: width, height: height) }
}

extension GraphScene {
    /// Places boxes, routes the edges and moves the upper left of the drawing to the origin.
    init(network graph: MeasuredGraph, frames: [GraphRect], groups: [GraphScene.Group] = [], center: GraphPoint? = nil,
         diagnostics: [GraphDiagnostic] = []) throws {
        let nodes = zip(graph.nodes, frames).map { GraphScene.Node($0, origin: .init(x: $1.x, y: $1.y)) }
        let routed = NetworkRouter(nodes: nodes, groups: groups, center: center).route(graph.edges)
        try self.init(nodes: nodes, groups: groups, edges: routed.edges, diagnostics: diagnostics + routed.diagnostics)
        self = try movedToOrigin()
    }

    func movedToOrigin() throws -> GraphScene {
        let dx = -bounds.x, dy = -bounds.y
        func moved(_ label: Label?) -> Label? { label.map { .init($0.text, frame: $0.frame.translated(x: dx, y: dy)) } }
        return try GraphScene(
            nodes: nodes.map { .init($0.value, origin: .init(x: $0.origin.x + dx, y: $0.origin.y + dy)) },
            groups: groups.map { .init(id: $0.id, parent: $0.parent, frame: $0.frame.translated(x: dx, y: dy), label: moved($0.label)) },
            edges: edges.map {
                .init(id: $0.id, source: $0.source, target: $0.target, arrows: $0.arrows, sections: $0.sections.map { $0.translated(x: dx, y: dy) },
                      label: moved($0.label), isConstraint: $0.isConstraint, line: $0.line)
            }, diagnostics: diagnostics)
    }
}

extension MeasuredGraph {
    /// The largest graph the network layouts accept. Their work grows with the square of the node count.
    static let networkNodes = 1_000

    func requireNetworkSize() throws {
        guard nodes.count <= Self.networkNodes else { throw GraphIssue.tooLarge }
    }
}
