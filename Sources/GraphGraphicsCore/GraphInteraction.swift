// SPDX-License-Identifier: Apache-2.0

/// Maps between scene and view coordinates: `view = scene * scale + offset`.
public struct GraphViewport: Hashable, Sendable {
    public static let scales = 0.05...20.0

    public private(set) var scale: Double
    public var offset: GraphPoint

    public init(scale: Double = 1, offset: GraphPoint = .init(x: 0, y: 0)) {
        self.scale = Self.clamp(scale)
        self.offset = offset
    }

    /// Shows all of `content`, centered, at its natural size or smaller.
    public init(fitting content: GraphRect, width: Double, height: Double, maximumScale: Double = 1) {
        let fit = min(content.width > 0 ? width / content.width : .infinity, content.height > 0 ? height / content.height : .infinity)
        let scale = Self.clamp(min(fit, maximumScale))
        self.init(scale: scale, offset: .init(x: width / 2 - content.center.x * scale, y: height / 2 - content.center.y * scale))
    }

    private static func clamp(_ value: Double) -> Double {
        value.isFinite && value > 0 ? min(max(value, scales.lowerBound), scales.upperBound) : scales.lowerBound
    }

    public func view(_ point: GraphPoint) -> GraphPoint { .init(x: point.x * scale + offset.x, y: point.y * scale + offset.y) }
    public func scene(_ point: GraphPoint) -> GraphPoint { .init(x: (point.x - offset.x) / scale, y: (point.y - offset.y) / scale) }

    public func view(_ rect: GraphRect) -> GraphRect {
        let origin = view(GraphPoint(x: rect.x, y: rect.y))
        return .init(x: origin.x, y: origin.y, width: rect.width * scale, height: rect.height * scale)
    }

    /// Zooms so that the scene point under `anchor`, in view coordinates, stays there.
    public func zoomed(by factor: Double, around anchor: GraphPoint) -> GraphViewport {
        let fixed = scene(anchor), scale = Self.clamp(scale * factor)
        return .init(scale: scale, offset: .init(x: anchor.x - fixed.x * scale, y: anchor.y - fixed.y * scale))
    }

    public func panned(x: Double, y: Double) -> GraphViewport { .init(scale: scale, offset: .init(x: offset.x + x, y: offset.y + y)) }

    /// Moves the smallest distance that makes `rect`, in scene coordinates, visible.
    public func revealing(_ rect: GraphRect, width: Double, height: Double, margin: Double = 16) -> GraphViewport {
        let box = view(rect)
        func shift(_ start: Double, _ end: Double, _ length: Double) -> Double {
            if start < margin || end - start > length - 2 * margin { return margin - start }
            return min(0, length - margin - end)
        }
        return panned(x: shift(box.x, box.maxX, width), y: shift(box.y, box.maxY, height))
    }
}

/// Finds elements by position and by keyboard. Build it once per scene, it keeps the flattened routes.
public struct GraphInteraction: Sendable {
    public let scene: GraphScene
    private let routes: [(edge: Int, bounds: GraphRect, points: [GraphPoint])]
    private let nodeIndices: [NodeID: Int]
    private let groupFrames: [GroupID: GraphRect]
    /// The box around all routes of an edge.
    private let edgeBounds: [EdgeID: GraphRect]

    public init(_ scene: GraphScene) {
        self.scene = scene
        nodeIndices = Dictionary(uniqueKeysWithValues: scene.nodes.enumerated().map { ($1.id, $0) })
        routes = scene.edges.enumerated().flatMap { index, edge in
            edge.isConstraint ? [] : edge.sections.map { section in
                var points = section.flattened()
                if let tip = section.startTip { points.insert(tip, at: 0) }
                if let tip = section.endTip { points.append(tip) }
                var bounds = GraphRect(x: points[0].x, y: points[0].y, width: 0, height: 0)
                for point in points { bounds.formUnion(point) }
                return (index, bounds, points)
            }
        }
        groupFrames = Dictionary(uniqueKeysWithValues: scene.groups.map { ($0.id, $0.frame) })
        edgeBounds = Dictionary(routes.map { (scene.edges[$0.edge].id, $0.bounds) }) { first, second in
            var union = first
            union.formUnion(second)
            return union
        }
    }

    /// The topmost element at a scene point: a node, its caption, an edge label, the nearest route within
    /// `tolerance`, then the innermost group. Divide a tolerance in view points by the viewport's scale.
    public func element(at point: GraphPoint, tolerance: Double = 6) -> GraphElementID? {
        if let node = scene.nodes.last(where: { $0.outline.contains(point) }) { return .node(node.id) }
        if let node = scene.nodes.last(where: { $0.caption?.frame.contains(point) == true }) { return .node(node.id) }
        if let edge = scene.edges.last(where: { !$0.isConstraint && $0.label?.frame.contains(point) == true }) { return .edge(edge.id) }
        var best: (edge: Int, distance: Double)?
        for route in routes where route.bounds.insetBy(-tolerance).contains(point) {
            for (a, b) in zip(route.points, route.points.dropFirst()) {
                let distance = point.distance(toSegment: a, b)
                if distance <= tolerance, distance < best?.distance ?? .infinity { best = (route.edge, distance) }
            }
        }
        if let best { return .edge(scene.edges[best.edge].id) }
        return scene.groups.last { $0.contains(point) }.map { .group($0.id) }
    }

    /// The box to reveal or to outline for an element.
    public func frame(of element: GraphElementID) -> GraphRect? {
        switch element {
        case .node(let id): nodeIndices[id].map { scene.nodes[$0].frame }
        case .group(let id): groupFrames[id]
        case .edge(let id): edgeBounds[id]
        case .legend(let index): scene.legend.indices.contains(index) ? scene.legend[index].frame : nil
        }
    }

    /// The element after or before another one in reading order, without wrapping. Starts at the first or last.
    public func element(following element: GraphElementID?, backward: Bool = false) -> GraphElementID? {
        let order = readingOrder
        guard let element, let index = order.firstIndex(of: element) else { return backward ? order.last : order.first }
        let next = index + (backward ? -1 : 1)
        return order.indices.contains(next) ? order[next] : nil
    }

    /// Nodes in scene order, then drawn edges, then groups.
    public var readingOrder: [GraphElementID] {
        scene.nodes.map { .node($0.id) } + scene.edges.filter { !$0.isConstraint }.map { .edge($0.id) } + scene.groups.map { .group($0.id) }
    }

    /// The closest node on that side of a node, preferring nodes straight ahead.
    public func node(from id: NodeID, towards direction: GraphDirection) -> NodeID? {
        guard let index = nodeIndices[id] else { return scene.nodes.first?.id }
        let origin = scene.nodes[index].frame.center
        var best: (id: NodeID, cost: Double)?
        for node in scene.nodes where node.id != id {
            let dx = node.frame.center.x - origin.x, dy = node.frame.center.y - origin.y
            let (ahead, aside) = switch direction {
            case .right: (dx, dy)
            case .left: (-dx, dy)
            case .down: (dy, dx)
            case .up: (-dy, dx)
            }
            guard ahead > 0.5, abs(aside) <= 2 * ahead + 1e-9 else { continue }
            let cost = ahead + 2 * abs(aside)
            if cost < best?.cost ?? .infinity { best = (node.id, cost) }
        }
        return best?.id
    }
}

extension GraphPoint {
    func distance(toSegment a: GraphPoint, _ b: GraphPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y, length = dx * dx + dy * dy
        let t = length > 0 ? min(max(((x - a.x) * dx + (y - a.y) * dy) / length, 0), 1) : 0
        return distance(to: a.interpolated(to: b, t))
    }
}

/// What assistive technologies announce, in reading order.
public struct GraphAccessibilityElement: Hashable, Sendable, Identifiable {
    public let id: GraphElementID
    public let label: String
    public let value: String
    public let frame: GraphRect
}

/// Words for ``GraphInteraction/accessibilityElements(_:)`` and the actions of the view.
public struct GraphVocabulary: Hashable, Sendable {
    public var connectsTo, inGroup, group, to, noRoute: String
    /// The actions that select and activate an element.
    public var select, open: String
    /// Names of the icons. A kind without a name is announced by its identifier.
    public var symbols: [GraphSymbol: String]
    /// Names of the outlines. An outline without a name isn't announced.
    public var shapes: [GraphNodeShape: String]
    /// Names of the marks at the ends of relations.
    public var ends: [GraphEnd: String]

    public init(connectsTo: String, inGroup: String, group: String, to: String, noRoute: String, select: String = "Select", open: String = "Open",
                symbols: [GraphSymbol: String] = [:], shapes: [GraphNodeShape: String] = [:],
                ends: [GraphEnd: String] = [:]) {
        self.connectsTo = connectsTo
        self.inGroup = inGroup
        self.group = group
        self.to = to
        self.noRoute = noRoute
        self.select = select
        self.open = open
        self.symbols = symbols
        self.shapes = shapes
        self.ends = ends
    }

    public static let english = GraphVocabulary(connectsTo: "Connects to", inGroup: "In group", group: "Group", to: "to", noRoute: "Not drawn", symbols: [
        .cloud: "Cloud", .router: "Router", .networkSwitch: "Switch", .firewall: "Firewall", .accessPoint: "Access point", .loadBalancer: "Load balancer",
        .server: "Server", .database: "Database", .storage: "Storage", .computer: "Computer", .phone: "Phone", .printer: "Printer", .trophy: "Winner",
    ], shapes: [.capsule: "Start or end", .diamond: "Decision", .parallelogram: "Data", .triangle: "Result", .andGate: "And", .orGate: "Or"],
       ends: [.one: "one", .many: "many", .zeroOrOne: "zero or one", .oneOrMany: "one or many", .zeroOrMany: "zero or many"])
    public static let german = GraphVocabulary(connectsTo: "Verbunden mit", inGroup: "In Gruppe", group: "Gruppe", to: "nach", noRoute: "Nicht gezeichnet",
                                               select: "Auswählen", open: "Öffnen", symbols: [
        .cloud: "Cloud", .router: "Router", .networkSwitch: "Switch", .firewall: "Firewall", .accessPoint: "Access Point", .loadBalancer: "Lastverteiler",
        .server: "Server", .database: "Datenbank", .storage: "Speicher", .computer: "Computer", .phone: "Telefon", .printer: "Drucker", .trophy: "Sieger",
    ], shapes: [.capsule: "Start oder Ende", .diamond: "Entscheidung", .parallelogram: "Daten", .triangle: "Ergebnis", .andGate: "Und", .orGate: "Oder"],
       ends: [.one: "eins", .many: "viele", .zeroOrOne: "null oder eins", .oneOrMany: "eins oder viele", .zeroOrMany: "null oder viele"])
}

extension GraphInteraction {
    /// Every node, edge and group with its connections in words. An element without a label uses its ID.
    public func accessibilityElements(_ words: GraphVocabulary = .english) -> [GraphAccessibilityElement] {
        let groupNames = Dictionary(uniqueKeysWithValues: scene.groups.map { ($0.id, $0.label?.text ?? $0.id.rawValue) })
        func name(_ endpoint: GraphEndpoint) -> String {
            switch endpoint {
            case .node(let id, _):
                let label = nodeIndices[id].map { scene.nodes[$0].value.name } ?? ""
                return label.isEmpty ? id.rawValue : label
            case .group(let id): return groupNames[id] ?? id.rawValue
            }
        }
        var targets: [GraphElementID: [String]] = [:]
        for edge in scene.edges where !edge.isConstraint { targets[edge.source.element, default: []].append(name(edge.target)) }
        func connections(_ id: GraphElementID) -> [String] {
            targets[id].map { ["\(words.connectsTo) \($0.joined(separator: ", "))"] } ?? []
        }
        // A color is announced with the words that the legend gives it.
        var colors: [GraphColor: String] = [:], lines: [GraphLine: String] = [:]
        // Where two entries look the same, the first one counts.
        for item in scene.legend.reversed() {
            if let line = item.entry.line { lines[line] = item.entry.label.text } else if let color = item.entry.color { colors[color] = item.entry.label.text }
        }
        let nodes = scene.nodes.map { node in
            let group = node.value.group.map { ["\(words.inGroup) \(groupNames[$0] ?? $0.rawValue)"] } ?? []
            let symbol = node.value.symbol.map { [words.symbols[$0] ?? $0.rawValue] } ?? []
            let shape = words.shapes[node.value.shape].map { [$0] } ?? []
            // Not twice, when the group has the same name.
            let kind = node.value.color.flatMap { colors[$0] }.map { name in node.value.group.map { groupNames[$0] } == name ? [] : [name] } ?? []
            return GraphAccessibilityElement(id: .node(node.id), label: name(.node(node.id)),
                                             value: (symbol + shape + kind + group + connections(.node(node.id))).joined(separator: ". "), frame: node.frame)
        }
        let edges = scene.edges.filter { !$0.isConstraint }.map { edge in
            func end(_ endpoint: GraphEndpoint, _ mark: GraphEnd?) -> String { name(endpoint) + (mark.flatMap { words.ends[$0] }.map { " (\($0))" } ?? "") }
            let ends = "\(end(edge.source, edge.sourceEnd)) \(words.to) \(end(edge.target, edge.targetEnd))"
            let label = edge.label?.text ?? ""
            return GraphAccessibilityElement(
                id: .edge(edge.id), label: label.isEmpty ? ends : label,
                value: ([label.isEmpty ? "" : ends, edge.line.flatMap { lines[$0] } ?? "", edge.sections.isEmpty ? words.noRoute : ""].filter { !$0.isEmpty }).joined(separator: ". "),
                frame: frame(of: .edge(edge.id)) ?? .init(x: 0, y: 0, width: 0, height: 0))
        }
        let groups = scene.groups.map { group in
            GraphAccessibilityElement(id: .group(group.id), label: "\(words.group) \(groupNames[group.id] ?? "")",
                                      value: connections(.group(group.id)).joined(), frame: group.frame)
        }
        return nodes + edges + groups
    }
}
