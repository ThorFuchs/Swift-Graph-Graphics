// SPDX-License-Identifier: Apache-2.0
#if DiagramScene && canImport(DiagramKit)
import DiagramKit
import GraphGraphicsCore

extension DiagramElementID {
    /// `node`, `edge` or `group` with the ID of the graph, or `legend` with the number of the entry.
    public init(_ element: GraphElementID) {
        switch element {
        case .node(let id): self.init("node", id.rawValue)
        case .edge(let id): self.init("edge", id.rawValue)
        case .group(let id): self.init("group", id.rawValue)
        case .legend(let index): self.init("legend", String(index))
        }
    }
}

extension GraphElementID {
    /// Nil for the ID of another kind of diagram.
    public init?(_ element: DiagramElementID) {
        guard element.keys.count == 1, let key = element.keys.first else { return nil }
        switch element.kind {
        case "node": self = .node(.init(key))
        case "edge": self = .edge(.init(key))
        case "group": self = .group(.init(key))
        case "legend":
            guard let index = Int(key) else { return nil }
            self = .legend(index)
        default: return nil
        }
    }
}

extension DiagramScene {
    /// A placed graph as the shared scene, with the same drawing as ``SVGExporter`` and `GraphRenderer`.
    ///
    /// Nodes, connections, groups and entries of the legend become elements. The connections of a node are its
    /// ``DiagramKit/DiagramElement/details``. While an entry of the legend is selected, what it explains keeps its color.
    ///
    /// - Parameters:
    ///   - font: The font that measured the labels. Without it, the scene names the one of the style in regular weight.
    ///   - hints: Texts for the pointer. An element without one shows its label.
    ///   - measure: The width of a line in the font of the labels. With it, a text that is wider than its box is
    ///     shortened with an ellipsis, as `GraphRenderer` does. Without it, the scene trusts the measured boxes.
    public init(_ graph: GraphScene, style: GraphStyle = .light, font: SceneFont? = nil, title: String = "", summary: String = "",
                hints: [GraphElementID: String] = [:], words: GraphVocabulary = .english, measure: ((String) -> Double)? = nil) {
        let drawing = GraphDrawing(graph, style: style), style = style.usable
        let converter = Converter(style: style, canvas: drawing.canvas, measure: measure)
        let nodes = drawing.items.map { converter.node($0) }
        self.init(size: .init(width: drawing.canvas.width, height: drawing.canvas.height), background: style.background.map(DiagramColor.init),
                  title: title, summary: summary, nodes: nodes, elements: Self.elements(of: graph, hints: hints, words: words),
                  resources: .init(fonts: [Converter.font: font ?? .init(family: style.font.name)], tiles: converter.tiles))
    }

    private static func elements(of graph: GraphScene, hints: [GraphElementID: String], words: GraphVocabulary) -> [DiagramElement] {
        var parents: [GraphElementID: GroupID] = [:], ends: [GraphElementID: [DiagramElementID]] = [:]
        for node in graph.nodes { parents[.node(node.id)] = node.value.group }
        for group in graph.groups { parents[.group(group.id)] = group.parent }
        for edge in graph.edges { ends[.edge(edge.id)] = [.init(edge.source.element), .init(edge.target.element)] }
        let elements = GraphInteraction(graph).accessibilityElements(words).map { spoken in
            let id = DiagramElementID(spoken.id)
            return DiagramElement(id, role: id.kind, label: spoken.label, hint: hints[spoken.id], details: spoken.value.isEmpty ? nil : spoken.value,
                                  parent: parents[spoken.id].map { .init(.group($0)) }, related: ends[spoken.id] ?? [])
        }
        let legend = graph.legend.enumerated().map { index, item in
            let explained: [GraphElementID] = if let line = item.entry.line {
                graph.edges.filter { !$0.isConstraint && $0.line == line }.map { .edge($0.id) }
            } else if let color = item.entry.color {
                graph.nodes.filter { $0.value.color == color }.map { .node($0.id) } + graph.groups.filter { $0.color == color }.map { .group($0.id) }
            } else { [] }
            return DiagramElement(.init(.legend(index)), role: "legend", label: item.entry.label.text, hint: hints[.legend(index)], related: explained.map { .init($0) })
        }
        return elements + legend
    }
}

private struct Converter {
    static let font = "label"
    let style: GraphStyle
    let canvas: GraphRect
    let measure: ((String) -> Double)?
    let tiles: [String: SceneTile]

    init(style: GraphStyle, canvas: GraphRect, measure: ((String) -> Double)?) {
        self.style = style
        self.canvas = canvas
        self.measure = measure
        var tiles: [String: SceneTile] = [:]
        for (name, fill) in [("node", style.nodePattern), ("group", style.groupPattern)] {
            if case .tile(let tile) = fill { tiles[name] = Self.tile(tile) }
        }
        self.tiles = tiles
    }

    func node(_ item: GraphDrawing.Item) -> SceneNode {
        let element = DiagramElementID(item.element), isGroup = item.role == .group
        func shape(_ outline: SceneOutline, fill: ScenePaint? = nil, stroke: SceneStroke? = nil) -> SceneNode { .shape(.init(outline, fill: fill, stroke: stroke, element: element)) }
        func area(_ outline: SceneOutline, box: SceneRect) -> SceneNode {
            let width = style.borderWidth(item.role)
            let fill = item.color.map { ScenePaint.color(.init($0)) }
                ?? paint(isGroup ? style.groupPattern : style.nodePattern, tile: isGroup ? "group" : "node", plain: isGroup ? style.groupFill : style.nodeFill, box: box)
            return shape(outline, fill: fill, stroke: width > 0 ? .init(.init(item.stroke ?? (isGroup ? style.groupStroke : style.nodeStroke)), width: width) : nil)
        }
        switch item.shape {
        case .box(let frame): return area(.rect(rect(frame), corners: .init(style.cornerRadius)), box: rect(frame))
        case .outline(let section):
            let points = section.flattened().map(point)
            let left = points.map(\.x).min() ?? 0, top = points.map(\.y).min() ?? 0
            return area(.path(path(section) + [.close]), box: .init(x: left, y: top, width: (points.map(\.x).max() ?? left) - left, height: (points.map(\.y).max() ?? top) - top))
        case .route(let section):
            let isSymbol = item.role == .node, width = isSymbol ? min(style.lineWidth, 1.1) : style.lineWidth * (item.line?.width ?? 1)
            let dashes = item.line?.dashes(width: width) ?? []
            return shape(.path(path(section)), stroke: .init(.init(isSymbol ? item.color ?? style.nodeLabel : item.line?.color ?? style.edge), width: width,
                                                             dash: dashes, cap: dashes.first == 0 ? .round : .butt))
        case .marker(let a, let b, let c):
            return shape(.path([.move(point(a)), .line(point(b)), .line(point(c)), .close]), fill: .color(.init(item.line?.color ?? style.edge)))
        case .text(let string, let frame, let alignment):
            let color = item.color ?? (item.role == .node ? (item.isDetail ? style.nodeDetail ?? style.nodeLabel : style.nodeLabel)
                : item.role == .edge ? style.edgeLabel : style.groupLabel)
            let frame = rect(frame), string = shortened(string, to: frame.width), size = style.font.size
            // The optical middle of Latin text lies about a third of the size above its baseline.
            return .text(.init(string, at: .init(x: alignment == .center ? frame.center.x : frame.x, y: frame.center.y + size * 0.35),
                               anchor: alignment == .center ? .center : .left, font: Self.font, size: size, width: measure?(string) ?? frame.width,
                               color: .init(color), element: element))
        }
    }

    /// The measured boxes are rounded up, so half a point can't cut a label that was measured with this font.
    private func shortened(_ text: String, to width: Double) -> String {
        guard let measure, measure(text) > width + 0.5 else { return text }
        var kept = text
        while !kept.isEmpty {
            kept.removeLast()
            let short = String(kept.reversed().drop(while: \.isWhitespace).reversed()) + "…"
            if measure(short) <= width { return short }
        }
        return "…"
    }

    private func paint(_ fill: GraphFill?, tile: String, plain: GraphColor, box: SceneRect) -> ScenePaint {
        switch fill {
        case nil: return .color(.init(plain))
        case .tile: return .pattern(tile)
        case .gradient(let angle, let stops):
            let (a, b) = GraphFill.ends(angle: angle)
            func inBox(_ p: GraphPoint) -> ScenePoint { .init(x: box.x + p.x * box.width, y: box.y + p.y * box.height) }
            return .linear(from: inBox(a), to: inBox(b), stops: stops.map { .init(offset: $0.offset, color: .init($0.color)) })
        }
    }

    private static func tile(_ tile: GraphTile) -> SceneTile {
        let ground = SceneShape(.rect(.init(x: 0, y: 0, width: tile.width, height: tile.height)), fill: .color(.init(tile.background)))
        return .init(size: .init(width: tile.width, height: tile.height), shapes: [ground] + tile.shapes.map { shape in
            let outline: SceneOutline = switch shape.outline {
            case .rectangle(let x, let y, let width, let height): .rect(.init(x: x, y: y, width: width, height: height))
            case .ellipse(let x, let y, let rx, let ry): .ellipse(.init(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry))
            case .polygon(let v):
                .path(stride(from: 0, to: v.count - 1, by: 2).map { $0 == 0 ? .move(.init(x: v[0], y: v[1])) : .line(.init(x: v[$0], y: v[$0 + 1])) } + [.close])
            }
            var result = SceneShape(outline, fill: .color(.init(shape.color)))
            result.isEvenOdd = true
            return result
        })
    }

    private func point(_ p: GraphPoint) -> ScenePoint { .init(x: p.x - canvas.x, y: p.y - canvas.y) }
    private func rect(_ r: GraphRect) -> SceneRect { .init(x: r.x - canvas.x, y: r.y - canvas.y, width: r.width, height: r.height) }

    private func path(_ section: GraphSection) -> [SceneOutline.Command] {
        [.move(point(section.start))] + section.segments.map {
            switch $0 {
            case .line(let end): .line(point(end))
            case .cubic(let a, let b, let end): .curve(point(a), point(b), to: point(end))
            }
        }
    }
}

extension DiagramColor {
    init(_ color: GraphColor) {
        func byte(_ value: Double) -> UInt8 { UInt8((min(max(value, 0), 1) * 255).rounded()) }
        self.init(red: byte(color.red), green: byte(color.green), blue: byte(color.blue), alpha: byte(color.alpha))
    }
}
#endif
