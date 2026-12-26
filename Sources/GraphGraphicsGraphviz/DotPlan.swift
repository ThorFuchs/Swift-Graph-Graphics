// SPDX-License-Identifier: Apache-2.0
#if Graphviz
import Foundation
import GraphGraphicsCore
import GraphViz

/// The DOT source for a measured graph, and the way back from its layout.
///
/// Elements are named by their index: nodes `n0`, edges `e0`, groups `cluster_0`, placeholders for
/// empty groups `p0`. No text of the caller enters the source.
struct DotPlan {
    let graph: MeasuredGraph
    let source: String
    /// The Graphviz target of both ends of every edge; `nil` for edges Graphviz can't route.
    private var ends: [(tail: GraphvizLayoutResult.Endpoint.Target, head: GraphvizLayoutResult.Endpoint.Target)?] = []

    init(_ graph: MeasuredGraph, options: GraphvizGraphLayout) throws {
        self.graph = graph
        let isDot = options.engine == .dot
        let groupIndex = Dictionary(uniqueKeysWithValues: graph.groups.enumerated().map { ($1.id, $0) })
        let nodeIndex = Dictionary(uniqueKeysWithValues: graph.nodes.enumerated().map { ($1.id, $0) })
        let parents = graph.groups.map { $0.parent.flatMap { groupIndex[$0] } }
        var children: [Int?: [Int]] = [:], members: [Int?: [Int]] = [:]
        for (index, parent) in parents.enumerated() { children[parent, default: []].append(index) }
        for (index, node) in graph.nodes.enumerated() { members[node.group.flatMap { groupIndex[$0] }, default: []].append(index) }

        func inches(_ points: Double) -> String { Self.number(points / 72) }
        var lines = ["digraph {"]
        // compound: edges may end at a cluster (dot). Only dot reads rankdir.
        switch options.engine {
        case .dot:
            let direction = switch graph.direction { case .down: "TB"; case .up: "BT"; case .right: "LR"; case .left: "RL" }
            lines.append("graph [rankdir=\(direction), compound=true, splines=true, nodesep=\(inches(options.nodeSpacing)), ranksep=\(inches(options.layerSpacing))];")
        case .twopi:
            lines.append("graph [splines=true, overlap=false, sep=\"+\(Self.number(options.nodeSpacing / 2))\", ranksep=\(inches(max(options.layerSpacing, 2)))];")
        case .circo:
            lines.append("graph [splines=true, mindist=\(inches(options.nodeSpacing))];")
        case .neato, .fdp, .sfdp:
            // fdp can't route curves around nodes once an edge ends at a cluster.
            let hasGroupEnd = graph.edges.contains { $0.source.nodeID == nil || $0.target.nodeID == nil }
            lines.append("graph [splines=\(hasGroupEnd ? "line" : "true"), overlap=false, sep=\"+\(Self.number(options.nodeSpacing / 2))\", start=\(options.seed)];")
        }
        lines.append("node [shape=box, fixedsize=true, margin=0, label=\"\"];")

        func statement(node index: Int) throws -> String {
            let node = graph.nodes[index]
            var attributes = "width=\(inches(node.width)), height=\(inches(node.height))"
            // The other outlines aren't the same in Graphviz: it routes to the box, and the way back closes the gap.
            if node.shape == .diamond, node.ports.isEmpty { attributes += ", shape=diamond" }
            if !node.ports.isEmpty { attributes += ", label=<\(try Self.portTable(node))>" }
            return "n\(index) [\(attributes)];"
        }
        /// The groups around an endpoint, the endpoint itself included if it is a group.
        func surrounding(_ endpoint: GraphEndpoint) -> Set<Int> {
            var result = Set<Int>()
            var current: Int? = switch endpoint {
            case .group(let id): groupIndex[id]
            case .node(let id, _): graph.nodes[nodeIndex[id]!].group.flatMap { groupIndex[$0] }
            }
            while let group = current {
                result.insert(group)
                current = parents[group]
            }
            return result
        }
        // From above and below, lines enter a group where its title is. More width leaves the title a place beside them.
        var entered = Set<Int>()
        if isDot, graph.direction == .down || graph.direction == .up {
            for edge in graph.edges where !edge.isConstraint { entered.formUnion(surrounding(edge.source).symmetricDifference(surrounding(edge.target))) }
        }
        /// The first node inside, for dot's edges to clusters. An empty group gets a placeholder.
        var representatives: [Int: String] = [:]
        enum Step { case open(Int), close(Int) }
        var steps = (children[nil] ?? []).reversed().map(Step.open)
        while let step = steps.popLast() {
            switch step {
            case .open(let group):
                lines.append("subgraph cluster_\(group) {")
                let label = graph.groups[group].label.map { label in
                    "<\(Self.space(label, padding: 0, width: entered.contains(group) ? 2 * label.width + 70 : label.width))>"
                } ?? "\"\""
                lines.append("graph [margin=\(Self.number(options.groupPadding)), label=\(label)];")
                let own = members[group] ?? [], nested = children[group] ?? []
                for index in own { lines.append(try statement(node: index)) }
                if own.isEmpty, nested.isEmpty { lines.append("p\(group) [style=invis, width=0.3, height=0.3];") }
                representatives[group] = own.first.map { "n\($0)" } ?? (nested.isEmpty ? "p\(group)" : nil)
                steps.append(.close(group))
                steps.append(contentsOf: nested.reversed().map(Step.open))
            case .close(let group):
                lines.append("}")
                if representatives[group] == nil { representatives[group] = representatives[children[group]![0]] }
            }
        }
        for index in members[nil] ?? [] { lines.append(try statement(node: index)) }

        func contains(_ endpoint: GraphEndpoint, _ other: GraphEndpoint) -> Bool {
            guard case .group(let id) = endpoint else { return false }
            return surrounding(other).contains(groupIndex[id]!)
        }
        for (index, edge) in graph.edges.enumerated() {
            // Neither dot nor fdp routes between a group and something inside it.
            if contains(edge.source, edge.target) || contains(edge.target, edge.source) {
                ends.append(nil)
                continue
            }
            var attributes = ["id=e\(index)", "dir=\(edge.arrows == .backward ? "back" : edge.arrows.rawValue)"]
            func end(_ endpoint: GraphEndpoint, clip: String) -> (String, GraphvizLayoutResult.Endpoint.Target) {
                switch endpoint {
                case .node(let id, let port):
                    let index = nodeIndex[id]!
                    guard let port, let value = graph.nodes[index].ports.first(where: { $0.id == port }) else { return ("n\(index)", .node("n\(index)")) }
                    let compass = switch value.side { case .top: "n"; case .right: "e"; case .bottom: "s"; case .left: "w" }
                    return ("n\(index):\(Self.cell(value, of: graph.nodes[index])):\(compass)", .node("n\(index)"))
                case .group(let id):
                    let index = groupIndex[id]!
                    guard isDot else { return ("cluster_\(index)", .group("cluster_\(index)")) }
                    attributes.append("\(clip)=cluster_\(index)")
                    return (representatives[index]!, .node(representatives[index]!))
                }
            }
            let tail = end(edge.source, clip: "ltail"), head = end(edge.target, clip: "lhead")
            if edge.isConstraint { attributes.append("style=invis") } else if let label = edge.label { attributes.append("label=<\(Self.space(label, padding: 3))>") }
            lines.append("\(tail.0) -> \(head.0) [\(attributes.joined(separator: ", "))];")
            ends.append((tail.1, head.1))
        }
        lines.append("}")
        source = lines.joined(separator: "\n") + "\n"
    }

    /// Locale-independent, without an exponent. Rounded up: a box a millionth of an inch smaller than
    /// the port table inside gets a warning.
    private static func number(_ value: Double) -> String {
        let scaled = Int((value * 1_000_000).rounded(.up))
        let fraction = String(scaled % 1_000_000 + 1_000_000).dropFirst()
        return "\(scaled / 1_000_000).\(fraction)"
    }

    private static let table = "TABLE BORDER=\"0\" CELLBORDER=\"0\" CELLSPACING=\"0\" CELLPADDING=\"0\" FIXEDSIZE=\"TRUE\""

    /// Empty space for a label. Graphviz takes whole points here. The padding keeps a route off the text.
    private static func space(_ label: MeasuredLabel, padding: Double, width: Double? = nil) -> String {
        "<\(table) WIDTH=\"\(Int(((width ?? label.width) + 2 * padding).rounded(.up)))\" HEIGHT=\"\(Int((label.height + 2 * padding).rounded(.up)))\"><TR><TD></TD></TR></TABLE>"
    }

    /// Ports are cells of one point on the border: `t12` starts 12 points from the left of the top side.
    private static func cell(_ port: GraphPort, of node: MeasuredNode) -> String {
        switch port.side {
        case .top: "t\(min(Int(port.offset), Int(node.width) - 1))"
        case .bottom: "b\(min(Int(port.offset), Int(node.width) - 1))"
        case .left: "l\(min(max(Int(port.offset), 1), Int(node.height) - 2))"
        case .right: "r\(min(max(Int(port.offset), 1), Int(node.height) - 2))"
        }
    }

    /// How far a cell's border may be from the exact port: rounding on both axes plus the corner.
    static let portTolerance = 2.5
    /// How far from the border of its node or group a route may end, half the diagonal of a rounded point plus the pen.
    static let borderTolerance = 3.0

    private static func portTable(_ node: MeasuredNode) throws -> String {
        let width = Int(node.width), height = Int(node.height)
        guard width >= 3, height >= 3 else { throw GraphIssue.invalidPort(node.ports[0].id, node: node.id) }
        let names = Set(node.ports.map { cell($0, of: node) })
        /// One strip along a side, from `start` to `end`, split at the ports.
        func strip(_ prefix: Character, _ start: Int, _ end: Int, vertical: Bool) -> String {
            let offsets = names.filter { $0.first == prefix }.compactMap { Int($0.dropFirst()) }.sorted()
            var cells: [String] = [], position = start
            func add(_ length: Int, port: String?) {
                guard length > 0 else { return }
                let size = vertical ? "WIDTH=\"1\" HEIGHT=\"\(length)\"" : "WIDTH=\"\(length)\" HEIGHT=\"1\""
                cells.append("<TD FIXEDSIZE=\"TRUE\" \(size)\(port.map { " PORT=\"\($0)\"" } ?? "")></TD>")
            }
            for offset in offsets {
                add(offset - position, port: nil)
                add(1, port: "\(prefix)\(offset)")
                position = offset + 1
            }
            add(end - position, port: nil)
            let rows = vertical ? cells.map { "<TR>\($0)</TR>" }.joined() : "<TR>\(cells.joined())</TR>"
            let size = vertical ? "WIDTH=\"1\" HEIGHT=\"\(end - start)\"" : "WIDTH=\"\(end - start)\" HEIGHT=\"1\""
            return "<TD FIXEDSIZE=\"TRUE\" \(size)\(vertical ? "" : " COLSPAN=\"3\"")><\(table) \(size)>\(rows)</TABLE></TD>"
        }
        return "<\(table) WIDTH=\"\(width)\" HEIGHT=\"\(height)\">"
            + "<TR>\(strip("t", 0, width, vertical: false))</TR>"
            + "<TR>\(strip("l", 1, height - 1, vertical: true))<TD FIXEDSIZE=\"TRUE\" WIDTH=\"\(width - 2)\" HEIGHT=\"\(height - 2)\"></TD>\(strip("r", 1, height - 1, vertical: true))</TR>"
            + "<TR>\(strip("b", 0, width, vertical: false))</TR></TABLE>"
    }
}

// MARK: - Back to the scene

extension DotPlan {
    /// Checks the result against the graph and gives everything its own identity back.
    func scene(from result: GraphvizLayoutResult, provider: String) throws -> GraphScene {
        func broken(_ message: String) -> GraphIssue { .provider(provider, message: message) }
        var diagnostics: [GraphDiagnostic] = []

        var frames: [String: CGRect] = [:]
        for node in result.nodes { frames[node.name] = node.frame }
        let nodes = try graph.nodes.enumerated().map { index, node in
            guard let frame = frames.removeValue(forKey: "n\(index)") else { throw broken("node \(node.id) is missing") }
            // Graphviz prints inches with five digits.
            guard abs(frame.width - node.width) <= 0.01 + node.width * 1e-4, abs(frame.height - node.height) <= 0.01 + node.height * 1e-4 else {
                throw broken("node \(node.id) changed its size")
            }
            return GraphScene.Node(node, origin: .init(x: frame.midX - node.width / 2, y: frame.midY - node.height / 2))
        }
        guard frames.keys.allSatisfy({ $0.first == "p" }) else { throw broken("unknown nodes \(frames.keys.sorted())") }

        var boxes: [String: GraphvizLayoutResult.Group] = [:]
        for group in result.groups { boxes[group.name] = group }
        let groups = try graph.groups.enumerated().map { index, group in
            guard let box = boxes.removeValue(forKey: "cluster_\(index)"), let frame = box.frame else { throw broken("group \(group.id) is missing") }
            var label: GraphScene.Label?
            if let text = group.label {
                guard let center = box.label?.center else { throw broken("the label of group \(group.id) is missing") }
                label = .init(text, center: .init(center))
            }
            return GraphScene.Group(id: group.id, parent: group.parent, frame: .init(frame), label: label)
        }
        guard boxes.isEmpty else { throw broken("unknown groups \(boxes.keys.sorted())") }

        var routes: [String: GraphvizLayoutResult.Edge] = [:]
        for edge in result.edges {
            guard let id = edge.id, routes.updateValue(edge, forKey: id) == nil else { throw broken("unknown edge \(edge.tail) -> \(edge.head)") }
        }
        let placed = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        let placedFrames = Dictionary(uniqueKeysWithValues: nodes.map { (GraphElementID.node($0.id), $0.frame) } + groups.map { (.group($0.id), $0.frame) })
        var edges: [GraphScene.Edge] = []
        for (index, edge) in graph.edges.enumerated() {
            var sections: [GraphSection] = [], label: GraphScene.Label?
            if let ends = ends[index] {
                guard let route = routes.removeValue(forKey: "e\(index)"), route.tail.target == ends.tail, route.head.target == ends.head,
                      route.isInvisible == edge.isConstraint else { throw broken("edge \(edge.id) changed") }
                if !edge.isConstraint {
                    sections = route.sections.map(GraphSection.init)
                    for (endpoint, atStart) in [(edge.source, true), (edge.target, false)] {
                        guard case .node(let id, nil) = endpoint, let node = placed[id], node.value.shape != .box else { continue }
                        sections.reach(node, atStart: atStart)
                    }
                    // circo leaves routes in the air when it can't separate two nodes.
                    for (endpoint, atStart) in [(edge.source, true), (edge.target, false)] {
                        guard let point = sections.tip(atStart: atStart), let frame = placedFrames[endpoint.element],
                              endpoint.nodeID.flatMap({ placed[$0] })?.value.shape ?? .box == .box, frame.distanceToBorder(from: point) > Self.borderTolerance else { continue }
                        diagnostics.append(.init(.approximated, element: .edge(edge.id), message: "The route misses the border of \(endpoint.element)"))
                    }
                    for (endpoint, atStart) in [(edge.source, true), (edge.target, false)] {
                        guard !sections.isEmpty, case .node(let id, let port?) = endpoint, let node = placed[id],
                              let anchor = node.value.ports.first(where: { $0.id == port })?.anchor(in: node.frame) else { continue }
                        if !sections.attach(to: anchor, atStart: atStart, tolerance: Self.portTolerance) {
                            diagnostics.append(.init(.approximated, element: .edge(edge.id), message: "The route misses port \(port) of node \(id)"))
                        }
                    }
                    if let text = edge.label {
                        if let center = route.label?.center { label = .init(text, center: .init(center)) }
                        else { diagnostics.append(.init(.approximated, element: .edge(edge.id), message: "The label has no place")) }
                    }
                }
            }
            if sections.isEmpty, !edge.isConstraint {
                diagnostics.append(.init(.missingRoute, element: .edge(edge.id), message: ends[index] == nil
                    ? "Graphviz can't route between a group and its own content" : "Graphviz found no route"))
            }
            edges.append(.init(id: edge.id, source: edge.source, target: edge.target, arrows: edge.arrows,
                               sections: sections, label: label, isConstraint: edge.isConstraint, line: edge.line))
        }
        guard routes.isEmpty else { throw broken("unknown edges \(routes.keys.sorted())") }

        diagnostics += Self.overlaps(nodes)
        // Missing routes are reported above, with the caller's identifiers.
        diagnostics += result.warnings.filter { !$0.contains("has no route in the layout") }.map { .init(.providerWarning, message: named($0)) }
        return try GraphScene(nodes: nodes, groups: Self.freeTitles(groups, edges), edges: edges, diagnostics: diagnostics)
    }

    /// Graphviz routes lines through the titles of groups. A title that is hit moves to the side, as little as possible.
    /// It stays where it is if there is no free place on its height.
    private static func freeTitles(_ groups: [GraphScene.Group], _ edges: [GraphScene.Edge]) -> [GraphScene.Group] {
        let lines = edges.flatMap { edge in
            edge.sections.map { section in [section.startTip].compactMap { $0 } + section.flattened() + [section.endTip].compactMap { $0 } }
        }
        let labels = edges.compactMap(\.label?.frame)
        return groups.map { group in
            guard let label = group.label else { return group }
            let box = label.frame, room = (group.frame.width - box.width) / 2 - 6
            func isFree(_ frame: GraphRect) -> Bool {
                let wide = frame.insetBy(-2)
                return !labels.contains { $0.intersects(wide) } && !lines.contains { line in zip(line, line.dropFirst()).contains { wide.crosses($0, $1) } }
            }
            let center = group.frame.center.x
            for step in stride(from: 0, through: Swift.max(room, 0), by: 4) {
                for shift in step == 0 ? [box.center.x - center] : [-step, step] {
                    let frame = GraphRect(center: .init(x: center + shift, y: box.center.y), width: box.width, height: box.height)
                    if isFree(frame) { return .init(id: group.id, parent: group.parent, frame: group.frame, label: .init(label.text, frame: frame)) }
                }
            }
            return group
        }
    }

    /// Replaces the generated names in a message of Graphviz by the caller's identifiers.
    func named(_ message: String) -> String {
        message.replacing(#/\b(n|e|cluster_)(\d+)\b/#) { match -> String in
            guard let index = Int(match.2) else { return String(match.0) }
            switch match.1 {
            case "n" where graph.nodes.indices.contains(index): return graph.nodes[index].id.rawValue
            case "e" where graph.edges.indices.contains(index): return graph.edges[index].id.rawValue
            case "cluster_" where graph.groups.indices.contains(index): return graph.groups[index].id.rawValue
            default: return String(match.0)
            }
        }
    }

    /// Overlapping nodes, found with a sweep from left to right.
    private static func overlaps(_ nodes: [GraphScene.Node]) -> [GraphDiagnostic] {
        var active: [GraphScene.Node] = [], result: [GraphDiagnostic] = []
        for node in nodes.sorted(by: { ($0.frame.x, $0.id) < ($1.frame.x, $1.id) }) {
            active.removeAll { $0.frame.maxX <= node.frame.x }
            for other in active where other.frame.intersects(node.frame, tolerance: 0.1) {
                result.append(.init(.overlap, element: .node(node.id), message: "Overlaps node \(other.id)"))
            }
            active.append(node)
        }
        return result
    }
}

extension GraphPoint {
    init(_ point: CGPoint) { self.init(x: point.x, y: point.y) }
}

extension GraphRect {
    init(_ rect: CGRect) { self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height) }
}

extension GraphSection {
    init(_ section: GraphvizLayoutResult.Section) {
        self.init(start: .init(section.start),
                  segments: section.curves.map { .cubic(.init($0.control1), .init($0.control2), to: .init($0.end)) },
                  startTip: section.startTip.map(GraphPoint.init), endTip: section.endTip.map(GraphPoint.init))
    }
}

extension GraphRect {
    /// Zero on the border, positive on both sides of it.
    func distanceToBorder(from point: GraphPoint) -> Double {
        let dx = max(x - point.x, point.x - maxX), dy = max(y - point.y, point.y - maxY)
        guard dx > 0 || dy > 0 else { return min(-dx, -dy) }
        return (max(dx, 0) * max(dx, 0) + max(dy, 0) * max(dy, 0)).squareRoot()
    }
}

private extension GraphSegment {
    var firstPoint: GraphPoint {
        switch self { case .line(let end): end; case .cubic(let a, _, _): a }
    }

    var lastControl: GraphPoint? {
        switch self { case .line: nil; case .cubic(_, let b, _): b }
    }
}

extension [GraphSection] {
    /// Where the route visibly starts or ends.
    func tip(atStart: Bool) -> GraphPoint? {
        atStart ? first.map { $0.startTip ?? $0.start } : last.map { $0.endTip ?? $0.end }
    }

    /// Goes straight on to the outline of a node whose frame the route ends at.
    mutating func reach(_ node: GraphScene.Node, atStart: Bool) {
        guard let tip = tip(atStart: atStart), !node.outline.contains(tip) else { return }
        let index = atStart ? 0 : count - 1, section = self[index]
        let inner: GraphPoint = if atStart { section.startTip == nil ? section.segments[0].firstPoint : section.start }
            else { section.endTip == nil ? section.segments[section.segments.count - 1].lastControl ?? section.start : section.end }
        let frame = node.frame, length = hypot(tip.x - inner.x, tip.y - inner.y)
        /// The first point inside on a way of at most the size of the node, or `nil` if it passes by.
        func hit(_ dx: Double, _ dy: Double) -> GraphPoint? {
            let steps = Int((frame.width + frame.height) * 2)
            return (1...Swift.max(steps, 1)).lazy.map { GraphPoint(x: tip.x + dx * Double($0) / 2, y: tip.y + dy * Double($0) / 2) }.first { node.outline.contains($0) }
        }
        let away = hypot(frame.center.x - tip.x, frame.center.y - tip.y)
        guard away > 0, let end = (length > 1e-6 ? hit((tip.x - inner.x) / length, (tip.y - inner.y) / length) : nil)
            ?? hit((frame.center.x - tip.x) / away, (frame.center.y - tip.y) / away) else { return }
        let dx = end.x - tip.x, dy = end.y - tip.y
        func moved(_ point: GraphPoint) -> GraphPoint { .init(x: point.x + dx, y: point.y + dy) }
        if atStart {
            self[index] = .init(start: moved(section.start), segments: [.line(to: section.start)] + section.segments, startTip: section.startTip.map(moved), endTip: section.endTip)
        } else {
            self[index] = .init(start: section.start, segments: section.segments + [.line(to: moved(section.end))], startTip: section.startTip, endTip: section.endTip.map(moved))
        }
    }

    /// Moves the first or last visible point onto `anchor` if it is closer than `tolerance`.
    mutating func attach(to anchor: GraphPoint, atStart: Bool, tolerance: Double) -> Bool {
        let index = atStart ? 0 : count - 1, section = self[index]
        let point = atStart ? section.startTip ?? section.start : section.endTip ?? section.end
        let dx = anchor.x - point.x, dy = anchor.y - point.y
        guard dx * dx + dy * dy <= tolerance * tolerance else { return false }
        func moved(_ point: GraphPoint) -> GraphPoint { .init(x: point.x + dx, y: point.y + dy) }
        // The neighboring control point moves along, which keeps the direction of the end.
        var segments = section.segments
        if atStart {
            if case .cubic(let a, let b, let end) = segments[0] { segments[0] = .cubic(moved(a), b, to: end) }
            self[index] = .init(start: moved(section.start), segments: segments, startTip: section.startTip.map(moved), endTip: section.endTip)
        } else {
            switch segments[segments.count - 1] {
            case .cubic(let a, let b, let end): segments[segments.count - 1] = .cubic(a, moved(b), to: moved(end))
            case .line(let end): segments[segments.count - 1] = .line(to: moved(end))
            }
            self[index] = .init(start: section.start, segments: segments, startTip: section.startTip, endTip: section.endTip.map(moved))
        }
        return true
    }
}
#endif
