// SPDX-License-Identifier: Apache-2.0

/// Writes a scene as a standalone SVG without scripts, links or external resources.
///
/// Labels stay `text` elements, so they can be searched and selected. The SVG names the font but
/// doesn't embed it. A viewer without that font draws other glyph widths inside the measured
/// boxes. Use the PDF where the exact glyphs matter.
///
/// Every element is a `g` with its kind as `class`, its semantic ID as `data-id` and its label as `title`.
public struct SVGExporter: Sendable {
    public var style: GraphStyle
    public var title: String?
    /// What the ids of gradients and patterns start with, so that several drawings can share one page. Nothing else has an id.
    public var idPrefix: String

    public init(style: GraphStyle = .light, title: String? = nil, idPrefix: String = "") {
        self.style = style
        self.title = title
        self.idPrefix = idPrefix
    }

    public func svg(_ scene: GraphScene) -> String {
        let style = style.usable
        let drawing = GraphDrawing(scene, style: style)
        let canvas = drawing.canvas
        var out = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(number(canvas.width))\" height=\"\(number(canvas.height))\" "
            + "viewBox=\"\(number(canvas.x)) \(number(canvas.y)) \(number(canvas.width)) \(number(canvas.height))\" role=\"img\">\n"
        if let title { out += "<title>\(escape(title))</title>\n" }
        if let background = style.background {
            out += "<rect x=\"\(number(canvas.x))\" y=\"\(number(canvas.y))\" width=\"\(number(canvas.width))\" "
                + "height=\"\(number(canvas.height))\"\(paint("fill", background))/>\n"
        }
        let nodeFill = style.nodePattern.map { _ in " fill=\"url(#\(escape(idPrefix))node-fill)\"" } ?? paint("fill", style.nodeFill)
        let groupFill = style.groupPattern.map { _ in " fill=\"url(#\(escape(idPrefix))group-fill)\"" } ?? paint("fill", style.groupFill)
        if style.nodePattern != nil || style.groupPattern != nil {
            out += "<defs>" + (style.nodePattern.map { definition($0, id: "node-fill") } ?? "") + (style.groupPattern.map { definition($0, id: "group-fill") } ?? "") + "</defs>\n"
        }
        out += "<g font-family=\"\(escape(style.font.name.map { "'\($0.replacing("'", with: ""))', " } ?? ""))system-ui, sans-serif\" "
            + "font-size=\"\(number(style.font.size))\" stroke-linejoin=\"round\">\n"
        var names: [GraphElementID: String] = [:]
        for node in scene.nodes { names[.node(node.id)] = node.value.name }
        for group in scene.groups { names[.group(group.id)] = group.label?.text }
        for edge in scene.edges { names[.edge(edge.id)] = edge.label?.text }
        for item in drawing.items {
            let kind: String, id: String
            switch item.element {
            case .node(let value): (kind, id) = ("node", value.rawValue)
            case .edge(let value): (kind, id) = ("edge", value.rawValue)
            case .group(let value): (kind, id) = ("group", value.rawValue)
            case .legend(let index): (kind, id) = ("legend", String(index))
            }
            if case .text(let text, let frame, let alignment) = item.shape {
                let center = alignment == .center
                let color = item.color ?? (item.role == .node ? (item.isDetail ? style.nodeDetail ?? style.nodeLabel : style.nodeLabel)
                    : item.role == .edge ? style.edgeLabel : style.groupLabel)
                out += "<text class=\"\(kind)-label\" data-id=\"\(escape(id))\" x=\"\(number(center ? frame.center.x : frame.x))\" "
                    // The optical middle of Latin text lies about a third of the size above its baseline.
                    + "y=\"\(number(frame.center.y + style.font.size * 0.35))\" text-anchor=\"\(center ? "middle" : "start")\""
                    + "\(paint("fill", color))>\(escape(text))</text>\n"
                continue
            }
            var part = kind
            if item.role == .node, case .route = item.shape { part = "symbol" }
            out += "<g class=\"\(part)\" data-id=\"\(escape(id))\">"
            if let name = names[item.element], !name.isEmpty, !isMarker(item.shape), part != "symbol" { out += "<title>\(escape(name))</title>" }
            switch item.shape {
            case .outline(let section):
                let width = style.borderWidth(item.role), group = item.role == .group
                out += "<path d=\"\(path(section))Z\"\(item.color.map { paint("fill", $0) } ?? (group ? groupFill : nodeFill))"
                    + (width > 0 ? "\(paint("stroke", item.stroke ?? (group ? style.groupStroke : style.nodeStroke))) stroke-width=\"\(number(width))\"/>" : "/>")
            case .box(let frame):
                let fill = item.color.map { paint("fill", $0) } ?? (item.role == .group ? groupFill : nodeFill)
                let stroke = item.stroke ?? (item.role == .group ? style.groupStroke : style.nodeStroke)
                let width = style.borderWidth(item.role)
                out += "<rect x=\"\(number(frame.x))\" y=\"\(number(frame.y))\" width=\"\(number(frame.width))\" "
                    + "height=\"\(number(frame.height))\" rx=\"\(number(min(style.cornerRadius, frame.width / 2, frame.height / 2)))\""
                    + fill
                    + (width > 0 ? "\(paint("stroke", stroke)) stroke-width=\"\(number(width))\"/>" : "/>")
            case .route(let section):
                let width = item.role == .node ? min(style.lineWidth, 1.1) : style.lineWidth * (item.line?.width ?? 1)
                let dashes = item.line?.dashes(width: width) ?? []
                out += "<path d=\"\(path(section))\" fill=\"none\"\(paint("stroke", item.role == .node ? item.color ?? style.nodeLabel : item.line?.color ?? style.edge)) "
                    + "stroke-width=\"\(number(width))\""
                    + (dashes.isEmpty ? "" : " stroke-dasharray=\"\(dashes.map(number).joined(separator: " "))\"")
                    + (dashes.first == 0 ? " stroke-linecap=\"round\"/>" : "/>")
            case .marker(let a, let b, let c):
                out += "<path d=\"M\(pair(a))L\(pair(b))L\(pair(c))Z\"\(paint("fill", item.line?.color ?? style.edge))/>"
            case .text: break
            }
            out += "</g>\n"
        }
        return out + "</g>\n</svg>\n"
    }

    private func definition(_ fill: GraphFill, id: String) -> String {
        let id = escape(idPrefix + id)
        switch fill {
        case .gradient(let angle, let stops):
            let (a, b) = GraphFill.ends(angle: angle)
            return "<linearGradient id=\"\(id)\" x1=\"\(number(a.x))\" y1=\"\(number(a.y))\" x2=\"\(number(b.x))\" y2=\"\(number(b.y))\">"
                + stops.map { "<stop offset=\"\(number($0.offset))\" stop-color=\"\($0.color.hex)\"" + ($0.color.alpha < 1 ? " stop-opacity=\"\(number($0.color.alpha))\"/>" : "/>") }.joined()
                + "</linearGradient>"
        case .tile(let tile):
            let size = "width=\"\(number(tile.width))\" height=\"\(number(tile.height))\""
            return "<pattern id=\"\(id)\" patternUnits=\"userSpaceOnUse\" \(size)><rect \(size)\(paint("fill", tile.background))/>"
                + tile.shapes.map { shape in
                    switch shape.outline {
                    case .rectangle(let x, let y, let width, let height):
                        "<rect x=\"\(number(x))\" y=\"\(number(y))\" width=\"\(number(width))\" height=\"\(number(height))\"\(paint("fill", shape.color))/>"
                    case .ellipse(let x, let y, let rx, let ry):
                        "<ellipse cx=\"\(number(x))\" cy=\"\(number(y))\" rx=\"\(number(rx))\" ry=\"\(number(ry))\"\(paint("fill", shape.color))/>"
                    case .polygon(let v):
                        "<polygon points=\"\(stride(from: 0, to: v.count - 1, by: 2).map { "\(number(v[$0])),\(number(v[$0 + 1]))" }.joined(separator: " "))\" fill-rule=\"evenodd\"\(paint("fill", shape.color))/>"
                    }
                }.joined() + "</pattern>"
        }
    }

    private func isMarker(_ shape: GraphDrawing.Shape) -> Bool {
        if case .marker = shape { true } else { false }
    }

    private func path(_ section: GraphSection) -> String {
        "M\(pair(section.start))" + section.segments.map {
            switch $0 {
            case .line(let end): "L\(pair(end))"
            case .cubic(let a, let b, let end): "C\(pair(a)) \(pair(b)) \(pair(end))"
            }
        }.joined()
    }

    private func pair(_ point: GraphPoint) -> String { "\(number(point.x)),\(number(point.y))" }

    /// At most three decimals, never an exponent.
    private func number(_ value: Double) -> String {
        let scaled = Int((value * 1000).rounded())
        let whole = abs(scaled) / 1000, fraction = abs(scaled) % 1000
        let sign = scaled < 0 ? "-" : ""
        guard fraction > 0 else { return "\(sign)\(whole)" }
        var digits = String(1000 + fraction).dropFirst()
        while digits.last == "0" { digits.removeLast() }
        return "\(sign)\(whole).\(digits)"
    }

    private func paint(_ attribute: String, _ color: GraphColor) -> String {
        " \(attribute)=\"\(color.hex)\"" + (color.alpha < 1 ? " \(attribute)-opacity=\"\(number(color.alpha.isFinite ? min(max(color.alpha, 0), 1) : 0))\"" : "")
    }

    /// Escapes markup and drops characters XML 1.0 can't contain.
    private func escape(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "\t", "\n", "\r": result += "&#\(scalar.value);"
            case _ where scalar.value < 0x20 || scalar.value == 0xFFFE || scalar.value == 0xFFFF: break
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}
