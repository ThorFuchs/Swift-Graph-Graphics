// SPDX-License-Identifier: Apache-2.0
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Many relations between the members of groups, bundled along the way through the groups.
///
/// Hierarchical edge bundling after Holten, "Hierarchical Edge Bundles: Visualization of Adjacency Relations in
/// Hierarchical Data" (2006). Nodes stand on a circle, group by group and in input order. A line follows the groups from
/// its source up to the common group and down to its target, so that lines with the same way come together.
///
/// Bundles show where many relations run. A single line can't always be followed inside of them: select it, or color it.
public struct BundledNetworkLayout: GraphLayoutProvider {
    /// Free space between two nodes and between two groups, along the circle.
    public let nodeGap, groupGap: Double
    /// From 0 for straight lines to 1 for the strongest bundles.
    public let strength: Double
    /// The circle grows from here until all names have room. A larger one shows the lines better.
    public let minimumRadius: Double

    public init(nodeGap: Double = 4, groupGap: Double = 14, strength: Double = 0.85, minimumRadius: Double = 150) {
        self.minimumRadius = minimumRadius
        self.nodeGap = nodeGap
        self.groupGap = groupGap
        self.strength = strength
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "bundled-network", version: "1", options: "nodeGap=\(nodeGap);groupGap=\(groupGap);strength=\(strength);minimumRadius=\(minimumRadius)")
    }

    public var capabilities: Set<GraphFeature> {
        [.measuredSizes, .groups, .nestedGroups, .groupLabels, .parallelEdges, .cycles, .nodeShapes, .captions]
    }

    /// The band of a group on the circle.
    private struct Band {
        var first = Double.infinity, last = -Double.infinity
        var middle: Double { (first + last) / 2 }
    }

    public func layout(_ input: MeasuredGraph) throws -> GraphScene {
        guard nodeGap.isFinite, groupGap.isFinite, nodeGap >= 0, groupGap >= 0, strength >= 0, strength <= 1, minimumRadius > 0, minimumRadius <= 10_000 else { throw GraphIssue.invalidGeometry }
        try requireCapabilities(for: input)
        try input.requireNetworkSize()
        guard !input.nodes.isEmpty else { return try GraphScene(nodes: [], edges: []) }
        let numbers = Dictionary(uniqueKeysWithValues: input.groups.enumerated().map { ($1.id, $0) }), parents = input.groups.map { $0.parent.flatMap { numbers[$0] } }
        /// The groups of a node from the outermost to the innermost.
        let paths = input.nodes.map { node -> [Int] in
            var result: [Int] = [], next = node.group.flatMap { numbers[$0] }
            while let group = next { (next, _) = (parents[group], result.append(group)) }
            return result.reversed()
        }
        // Members of a group stand together, in the order in which the groups and the free nodes first appear.
        let order = Self.order(paths, groups: input.groups.count), depth = paths.map(\.count).max() ?? 0
        let gaps = order.indices.map { position in
            let a = paths[order[position]], b = paths[order[(position + 1) % order.count]]
            return a == b ? 0 : groupGap
        }
        let (radius, angles) = circle(order.map { input.nodes[$0] }, gaps)
        var angle = [Double](repeating: 0, count: input.nodes.count)
        for (position, index) in order.enumerated() { angle[index] = angles[position] }

        let nodes = input.nodes.enumerated().map { index, node in
            let frame = Self.frame(node, radius, angle[index])
            return GraphScene.Node(node, origin: .init(x: frame.mark.x, y: frame.mark.y), captionCenter: frame.caption?.center)
        }
        // Bands lie inside the circle, the innermost groups next to the nodes.
        let inner = radius - (nodes.map { max($0.frame.width, $0.frame.height) / 2 }.max() ?? 0) - 4, thickness = 7.0
        var bands = [Band](repeating: .init(), count: input.groups.count), levels = [Int](repeating: 0, count: input.groups.count)
        for index in input.nodes.indices {
            for (level, group) in paths[index].enumerated() {
                bands[group].first = min(bands[group].first, angle[index])
                bands[group].last = max(bands[group].last, angle[index])
                levels[group] = level
            }
        }
        for (index, band) in bands.enumerated() where band.first > band.last {
            throw GraphIssue.unsupported(.groups, provider: identity.name + " without nodes", element: .group(input.groups[index].id))
        }
        let rim = inner - Double(depth) * (thickness + 2)
        let overhang = min(0.45 * groupGap, 8) / max(radius, 1)
        var taken = nodes.flatMap { [$0.frame, $0.caption?.frame].compactMap(\.self) }, groups: [GraphScene.Group] = []
        for (index, group) in input.groups.enumerated() {
            let outer = inner - Double(depth - 1 - levels[index]) * (thickness + 2)
            let outline = Self.band(from: bands[index].first - overhang, to: bands[index].last + overhang, inner: outer - thickness, outer: outer)
            var bounds = GraphRect(x: outline.start.x, y: outline.start.y, width: 0, height: 0)
            for point in outline.flattened() { bounds.formUnion(point) }
            var label: GraphScene.Label?
            if let text = group.label {
                // Outside of all captions of the group, so that it doesn't look like one of them.
                let middle = bands[index].middle
                var distance = 4 + input.nodes.indices.filter { paths[$0].contains(index) }.map { member in
                    let box = nodes[member].caption?.frame ?? nodes[member].frame
                    return box.center.x * cos(middle) + box.center.y * sin(middle) + abs(cos(middle)) * box.width / 2 + abs(sin(middle)) * box.height / 2
                }.reduce(radius, max)
                func place() -> GraphRect { Self.beside(.init(x: distance * cos(middle), y: distance * sin(middle)), middle, text.width, text.height) }
                while taken.contains(where: { $0.insetBy(-3).intersects(place()) }) { distance += 3 }
                taken.append(place())
                label = .init(text.text, frame: place())
            }
            groups.append(.init(id: group.id, parent: group.parent, frame: bounds, label: label, outline: outline, color: group.color))
        }

        var edges: [GraphScene.Edge] = [], diagnostics: [GraphDiagnostic] = []
        let indices = Dictionary(uniqueKeysWithValues: input.nodes.enumerated().map { ($1.id, $0) })
        let places = placesBeside(input.edges.map { ($0.source, $0.target) })
        for (edge, place) in zip(input.edges, places) {
            guard let a = edge.source.nodeID.flatMap({ indices[$0] }), let b = edge.target.nodeID.flatMap({ indices[$0] }) else { continue }
            // The way up to the common group and down again. The common group itself only counts where nothing else bends the line.
            let shared = zip(paths[a], paths[b]).prefix { $0 == $1 }.count
            func stop(_ group: Int) -> GraphPoint {
                let distance = rim * Double(levels[group] + 1) / Double(depth + 1)
                return .init(x: distance * cos(bands[group].middle), y: distance * sin(bands[group].middle))
            }
            let up = paths[a].dropFirst(shared).reversed().map(stop), down = paths[b].dropFirst(shared).map(stop)
            var way = up + down
            if way.isEmpty { way = [shared > 0 ? stop(paths[a][shared - 1]) : .init(x: 0, y: 0)] }
            // Edges between the same nodes start side by side, so that each has a part of its own outside of the bundle.
            let room = min(input.nodes[a].width, input.nodes[a].height, input.nodes[b].width, input.nodes[b].height)
            let shift = place.count > 1 ? place.position * min(5, room * 0.8 / Double(place.count - 1)) / rim : 0
            func onRim(_ index: Int) -> GraphPoint {
                let own = angle[index] + (index == min(a, b) ? shift : -shift)
                return .init(x: rim * cos(own), y: rim * sin(own))
            }
            edges.append(.init(id: edge.id, source: edge.source, target: edge.target, arrows: edge.arrows,
                               sections: [spline([onRim(a)] + way + [onRim(b)])], isConstraint: edge.isConstraint, line: edge.line))
        }
        if input.groups.isEmpty { diagnostics.append(.init(.approximated, message: "Without groups there is nothing to bundle lines by")) }
        return try GraphScene(nodes: nodes, groups: groups, edges: edges, diagnostics: diagnostics).movedToOrigin()
    }

    private static func order(_ paths: [[Int]], groups: Int) -> [Int] {
        // The place of each group is that of its first node.
        var first = [Int](repeating: .max, count: groups)
        for (index, path) in paths.enumerated() { for group in path { first[group] = min(first[group], index) } }
        let keys = paths.enumerated().map { index, path in path.map { first[$0] } + [index] }
        return paths.indices.sorted { a, b in keys[a].lexicographicallyPrecedes(keys[b]) }
    }

    /// The frame of a text or a box that touches the outside of a circle at a point.
    private static func beside(_ point: GraphPoint, _ angle: Double, _ width: Double, _ height: Double) -> GraphRect {
        let reach = abs(cos(angle)) * width / 2 + abs(sin(angle)) * height / 2
        return .init(center: .init(x: point.x + cos(angle) * reach, y: point.y + sin(angle) * reach), width: width, height: height)
    }

    private static func frame(_ node: MeasuredNode, _ radius: Double, _ angle: Double) -> (mark: GraphRect, caption: GraphRect?) {
        // Large boxes grow outward, small marks stand on the circle.
        let mark = beside(.init(x: radius * cos(angle), y: radius * sin(angle)), angle, node.width, node.height)
        let half = abs(cos(angle)) * node.width / 2 + abs(sin(angle)) * node.height / 2, end = radius + 2 * half + 4
        return (mark, node.caption.map { beside(.init(x: end * cos(angle), y: end * sin(angle)), angle, $0.width, $0.height) })
    }

    /// The smallest circle on which no two nodes or captions touch. Names at the top and bottom need more of it than those at the sides.
    private func circle(_ nodes: [MeasuredNode], _ gaps: [Double]) -> (radius: Double, angles: [Double]) {
        guard nodes.count > 1 else { return (minimumRadius, [-.pi / 2]) }
        func clash(_ a: (mark: GraphRect, caption: GraphRect?), _ b: (mark: GraphRect, caption: GraphRect?), _ gap: Double) -> Bool {
            [a.mark, a.caption].compactMap(\.self).contains { first in [b.mark, b.caption].compactMap(\.self).contains { first.insetBy(-gap).intersects($0) } }
        }
        /// Every node as close to the last one as it gets, plus `extra` points of the circle, or `nil` if they don't fit.
        func march(_ radius: Double, extra: Double) -> [Double]? {
            let step = 1 / radius, end = 1.5 * Double.pi
            var angles = [-Double.pi / 2], frames = [Self.frame(nodes[0], radius, -.pi / 2)]
            for index in nodes.indices.dropFirst() {
                var angle = angles[index - 1] + step + (gaps[index - 1] + extra) / radius, next = Self.frame(nodes[index], radius, angle)
                while angle < end, frames.suffix(6).contains(where: { clash($0, next, nodeGap) }) {
                    angle += step
                    next = Self.frame(nodes[index], radius, angle)
                }
                guard angle < end else { return nil }
                angles.append(angle)
                frames.append(next)
            }
            // The last nodes meet the first ones again.
            guard angles[angles.count - 1] + (gaps[gaps.count - 1] + extra) / radius <= end else { return nil }
            let near = min(6, nodes.count / 2)
            return frames.suffix(near).allSatisfy { last in frames.prefix(near).allSatisfy { !clash(last, $0, nodeGap) } } ? angles : nil
        }
        var radius = max(minimumRadius, nodes.map { min($0.width, $0.height) }.reduce(0, +) / (2 * .pi))
        while true {
            if var best = march(radius, extra: 0) {
                // The rest of the circle goes to all gaps in equal parts.
                var low = 0.0, high = 2 * .pi * radius / Double(nodes.count)
                for _ in 0..<12 {
                    let middle = (low + high) / 2
                    if let wider = march(radius, extra: middle) { (low, best) = (middle, wider) } else { high = middle }
                }
                return (radius, best)
            }
            radius *= 1.04
        }
    }

    /// A piece of a ring as a closed path.
    private static func band(from first: Double, to last: Double, inner: Double, outer: Double) -> GraphSection {
        func p(_ radius: Double, _ angle: Double) -> GraphPoint { .init(x: radius * cos(angle), y: radius * sin(angle)) }
        func arc(_ radius: Double, _ from: Double, _ to: Double) -> [GraphSegment] {
            let count = max(1, Int((abs(to - from) / (.pi / 4)).rounded(.up))), step = (to - from) / Double(count), k = 4.0 / 3 * tan(step / 4) * radius
            return (0..<count).map { index in
                let a = from + Double(index) * step, b = a + step, start = p(radius, a), end = p(radius, b)
                return .cubic(.init(x: start.x - k * sin(a), y: start.y + k * cos(a)), .init(x: end.x + k * sin(b), y: end.y - k * cos(b)), to: end)
            }
        }
        return .init(start: p(outer, first), segments: arc(outer, first, last) + [.line(to: p(inner, last))] + arc(inner, last, first) + [.line(to: p(outer, first))])
    }

    /// A cubic B-spline that starts at the first and ends at the last point, straightened by what is missing to the full strength.
    private func spline(_ stops: [GraphPoint]) -> GraphSection {
        let a = stops[0], b = stops[stops.count - 1]
        let points = stops.enumerated().map { a.interpolated(to: b, Double($0) / Double(stops.count - 1)).interpolated(to: $1, strength) }
        // Repeated ends make the curve reach them.
        let all = [a, a] + points + [b, b]
        func mix(_ p: GraphPoint, _ q: GraphPoint, _ t: Double) -> GraphPoint { p.interpolated(to: q, t) }
        func knot(_ index: Int) -> GraphPoint { mix(mix(all[index - 1], all[index], 2 / 3), mix(all[index], all[index + 1], 1 / 3), 0.5) }
        return .init(start: a, segments: (1..<(all.count - 2)).map { index in
            .cubic(mix(all[index], all[index + 1], 1 / 3), mix(all[index], all[index + 1], 2 / 3), to: index == all.count - 3 ? b : knot(index + 1))
        })
    }
}
