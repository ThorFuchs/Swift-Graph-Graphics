// SPDX-License-Identifier: Apache-2.0

/// The drawing instructions of a scene, shared by SwiftUI, PDF and SVG.
///
/// Order, back to front: groups (parents first), connections, arrowheads, nodes, symbols, labels of
/// groups, edges and nodes, and the legend. Constraints aren't drawn.
public struct GraphDrawing: Sendable {
    public enum Role: Hashable, Sendable { case group, edge, node }

    public enum Shape: Hashable, Sendable {
        case box(GraphRect)
        /// A closed outline, filled and stroked like a box.
        case outline(GraphSection)
        /// Stroked. An edge ends where an arrowhead begins. With the role `node` it is part of a symbol.
        case route(GraphSection)
        /// A filled triangle: tip, then both corners of its base.
        case marker(GraphPoint, GraphPoint, GraphPoint)
        /// One line of text, centered or leading in the measured frame.
        case text(String, GraphRect, GraphStyle.Alignment)
    }

    public struct Item: Hashable, Sendable {
        public let element: GraphElementID
        public let role: Role
        public let shape: Shape
        /// A quiet line of a node, drawn with ``GraphStyle/nodeDetail``.
        public var isDetail = false
        /// How a route is stroked, and the color of a marker, or `nil` for the line of the style.
        public var line: GraphLine?
        /// What the caller's colors change, or `nil` for the color of the style: the fill of a box or an outline, or the color of text and symbols.
        public var color: GraphColor?
        /// The border of a box or an outline, or `nil` for the color of the style.
        public var stroke: GraphColor?
    }

    public let items: [Item]
    /// The scene's bounds with the margin of the style.
    public let canvas: GraphRect

    public init(_ scene: GraphScene, style: GraphStyle) {
        let style = style.usable
        var routes: [Item] = [], markers: [Item] = [], labels: [Item] = [], widest = style.markerWidth / 2
        for group in scene.groups {
            if let label = group.label { labels.append(.init(element: .group(group.id), role: .group, shape: .text(label.text, label.frame, .center))) }
        }
        let paper = style.paper
        for edge in scene.edges where !edge.isConstraint {
            let id = GraphElementID.edge(edge.id)
            // An arrowhead stays clearly wider than its line.
            let scale = style.markerWidth > 0 ? edge.line.map { max(1, style.lineWidth * $0.width * 2.8 / style.markerWidth) } ?? 1 : 1
            let width = style.markerWidth * scale, length = style.markerLength * scale
            widest = max(widest, width / 2)
            for section in edge.sections.withTips(edge.arrows, length: length) {
                routes.append(.init(element: id, role: .edge, shape: .route(section.rounded(style.lineRadius ?? 0)), line: edge.line))
                for (tip, base) in [(section.startTip, section.start), (section.endTip, section.end)] {
                    guard let tip, let marker = Shape.arrowhead(tip: tip, base: base, width: width) else { continue }
                    markers.append(.init(element: id, role: .edge, shape: marker, line: edge.line))
                }
            }
            // Marks stand at the outer ends of the route.
            if let mark = edge.sourceEnd, let section = edge.sections.first {
                routes += mark.strokes(at: section.start, from: section.flattened()[1]).map { .init(element: id, role: .edge, shape: .route($0), line: edge.line?.color.map { .init(color: $0) }) }
            }
            if let mark = edge.targetEnd, let section = edge.sections.last {
                routes += mark.strokes(at: section.end, from: section.flattened().dropLast().last ?? section.start).map { .init(element: id, role: .edge, shape: .route($0), line: edge.line?.color.map { .init(color: $0) }) }
            }
            if let label = edge.label { labels.append(.init(element: id, role: .edge, shape: .text(label.text, label.frame, .center))) }
        }
        let boxes = scene.nodes.map {
            Item(element: .node($0.id), role: .node, shape: $0.value.shape.outline(in: $0.frame).map { .outline($0) } ?? .box($0.frame), color: $0.value.color, stroke: $0.value.color)
        }
        var symbols: [Item] = []
        for node in scene.nodes {
            let ink = node.value.color.map { style.ink(on: $0, paper: paper) }
            // Lines of text start at the side of a box. Other shapes have no straight side to start at.
            var frame = node.frame, alignment = node.value.shape == .box ? style.nodeAlignment : .center
            if let symbol = node.value.symbol {
                // Icon and label share the padding, and the label starts right after the icon.
                let size = min(GraphSymbol.size, frame.height, frame.width)
                let inset = node.value.label.isEmpty ? (frame.width - size) / 2 : min(style.nodePadding + node.outline.inset(height: size), max(0, frame.width - size) / 2)
                let origin = GraphPoint(x: frame.x + inset, y: frame.center.y - size / 2)
                symbols += symbol.strokes.map { .init(element: .node(node.id), role: .node, shape: .route($0.scaled(by: size, origin: origin)), color: ink) }
                let used = inset + size + GraphSymbol.spacing
                frame = .init(x: frame.x + used, y: frame.y, width: max(0, frame.width - used - inset), height: frame.height)
                alignment = .leading
            } else if alignment == .leading {
                frame = .init(x: frame.x + style.nodePadding, y: frame.y, width: max(0, frame.width - 2 * style.nodePadding), height: frame.height)
            }
            // One text per line of the label, in equal parts of the height inside the padding.
            let lines = node.value.label.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            let spare = max(0, frame.height - Double(lines.count) * style.font.size * 1.25) / 2
            // In a circle the lines stay together, because it gets narrow at the top.
            let padding = lines.count > 1 ? node.value.shape == .circle ? spare : min(style.nodePadding, frame.height / 4, spare) : 0, height = (frame.height - 2 * padding) / Double(max(1, lines.count))
            for (index, line) in lines.enumerated() where !line.isEmpty {
                let part = GraphRect(x: frame.x, y: frame.y + padding + Double(index) * height, width: frame.width, height: height)
                labels.append(.init(element: .node(node.id), role: .node, shape: .text(line, part, alignment), isDetail: index >= lines.count - node.value.detailLines, color: ink))
            }
            if let caption = node.caption { labels += Self.lines(of: caption, element: .node(node.id), role: .node) }
        }
        let groups = scene.groups.map { Item(element: .group($0.id), role: .group, shape: $0.outline.map { .outline($0) } ?? .box($0.frame), color: $0.color?.opacity(0.13), stroke: $0.color) }
        var legend: [Item] = []
        for (index, item) in scene.legend.enumerated() {
            let id = GraphElementID.legend(index), frame = item.sample
            if let line = item.entry.line {
                let y = frame.center.y
                legend.append(.init(element: id, role: .edge, shape: .route(.init(start: .init(x: frame.x, y: y), segments: [.line(to: .init(x: frame.maxX, y: y))])), line: line))
            } else {
                legend.append(.init(element: id, role: .node, shape: item.entry.shape.outline(in: frame).map { .outline($0) } ?? .box(frame), color: item.entry.color, stroke: item.entry.color))
            }
            legend.append(.init(element: id, role: .edge, shape: .text(item.entry.label.text, item.text, .leading)))
        }
        items = groups + routes + markers + boxes + symbols + labels + legend
        canvas = scene.bounds.insetBy(-max(style.margin, style.lineWidth, style.borderWidth(.node), widest))
    }
}

private extension GraphDrawing {
    /// A label outside of a box, with one text per line.
    static func lines(of label: GraphScene.Label, element: GraphElementID, role: Role) -> [Item] {
        let lines = label.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init), height = label.frame.height / Double(max(1, lines.count))
        return lines.enumerated().filter { !$1.isEmpty }.map { index, line in
            let part = GraphRect(x: label.frame.x, y: label.frame.y + Double(index) * height, width: label.frame.width, height: height)
            // It stands on the page like the label of an edge.
            return .init(element: element, role: role, shape: .text(line, part, .center), isDetail: index > 0)
        }
    }
}

extension GraphStyle {
    /// The background, or what it probably is: dark words stand on a light page.
    var paper: GraphColor {
        let white = GraphColor(hex: 0xFFFFFF), black = GraphColor(hex: 0)
        return background.map { $0.over(white) } ?? (nodeLabel.contrast(with: white) > nodeLabel.contrast(with: black) ? white : black)
    }

    /// The color of words on a node that the caller has colored.
    func ink(on color: GraphColor, paper: GraphColor) -> GraphColor {
        let ground = color.over(paper)
        guard nodeLabel.contrast(with: ground) < 4.5 else { return nodeLabel }
        let white = GraphColor(hex: 0xFFFFFF), black = GraphColor(hex: 0)
        return white.contrast(with: ground) >= black.contrast(with: ground) ? white : black
    }
}

private extension GraphDrawing.Shape {
    static func arrowhead(tip: GraphPoint, base: GraphPoint, width: Double) -> Self? {
        let length = base.distance(to: tip)
        guard length > 1e-6 else { return nil }
        let dx = (tip.x - base.x) / length * width / 2, dy = (tip.y - base.y) / length * width / 2
        return .marker(tip, .init(x: base.x - dy, y: base.y + dx), .init(x: base.x + dy, y: base.y - dx))
    }
}

extension [GraphSection] {
    /// Tips from the provider are kept. For an arrow without one, the outer end of the route
    /// becomes the tip and the path is shortened by the length of the arrowhead.
    func withTips(_ arrows: GraphArrows, length: Double) -> [GraphSection] {
        guard !isEmpty else { return [] }
        var result = self
        if arrows.atEnd, !contains(where: { $0.endTip != nil }) {
            result[count - 1] = result[count - 1].shortened(by: length)
        }
        if arrows.atStart, !contains(where: { $0.startTip != nil }) {
            result[0] = result[0].reversed().shortened(by: length).reversed()
        }
        return result
    }
}

extension GraphSection {
    /// Points from a unit square, moved to a square with this side and origin.
    func scaled(by size: Double, origin: GraphPoint) -> GraphSection {
        func moved(_ p: GraphPoint) -> GraphPoint { .init(x: origin.x + p.x * size, y: origin.y + p.y * size) }
        return .init(start: moved(start), segments: segments.map {
            switch $0 {
            case .line(let end): .line(to: moved(end))
            case .cubic(let a, let b, let end): .cubic(moved(a), moved(b), to: moved(end))
            }
        })
    }

    /// Corners between straight pieces become arcs. A corner takes at most half of each piece.
    func rounded(_ radius: Double) -> GraphSection {
        guard radius > 0, segments.count > 1 else { return self }
        var result: [GraphSegment] = [], from = start
        for (index, segment) in segments.enumerated() {
            guard case .line(let corner) = segment, index + 1 < segments.count, case .line(let next) = segments[index + 1] else {
                result.append(segment)
                from = segment.end
                continue
            }
            let before = from.distance(to: corner), after = corner.distance(to: next), size = min(radius, before / 2, after / 2)
            from = corner
            guard size > 0.1 else { result.append(segment); continue }
            let a = corner.interpolated(to: index == 0 ? start : segments[index - 1].end, size / before), b = corner.interpolated(to: next, size / after)
            // The usual share for a quarter of a circle.
            result += [.line(to: a), .cubic(a.interpolated(to: corner, 0.5523), b.interpolated(to: corner, 0.5523), to: b)]
        }
        return .init(start: start, segments: result, startTip: startTip, endTip: endTip)
    }

    func reversed() -> GraphSection {
        var from = start
        var result: [GraphSegment] = []
        for segment in segments {
            switch segment {
            case .line: result.append(.line(to: from))
            case .cubic(let a, let b, _): result.append(.cubic(b, a, to: from))
            }
            from = segment.end
        }
        return .init(start: end, segments: result.reversed(), startTip: endTip, endTip: startTip)
    }

    /// Ends the path `length` before its end, but never before its last segment, and makes the old end the tip.
    func shortened(by length: Double) -> GraphSection {
        guard let last = segments.last else { return self }
        let from = segments.count > 1 ? segments[segments.count - 2].end : start
        let tip = last.end
        let cut: GraphSegment
        switch last {
        case .line:
            let full = from.distance(to: tip)
            // Keeps a bit of the line, so the arrowhead has a direction.
            cut = .line(to: from.interpolated(to: tip, full > 0 ? max(0.05, 1 - length / full) : 0))
        case .cubic(let a, let b, _):
            func split(_ t: Double) -> (GraphPoint, GraphPoint, GraphPoint) {
                let p = from.interpolated(to: a, t), q = a.interpolated(to: b, t), r = b.interpolated(to: tip, t)
                let s = p.interpolated(to: q, t)
                return (p, s, s.interpolated(to: q.interpolated(to: r, t), t))
            }
            // The last point of the curve at that distance from the tip.
            var low = 0.05, high = 1.0
            for step in stride(from: 15, through: 1, by: -1) where split(Double(step) / 16).2.distance(to: tip) >= length {
                low = Double(step) / 16
                break
            }
            for _ in 0..<24 {
                let middle = (low + high) / 2
                if split(middle).2.distance(to: tip) >= length { low = middle } else { high = middle }
            }
            let (p, s, end) = split(low)
            cut = .cubic(p, s, to: end)
        }
        return .init(start: start, segments: segments.dropLast() + [cut], startTip: startTip, endTip: tip)
    }
}
