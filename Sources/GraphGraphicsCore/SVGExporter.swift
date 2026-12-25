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

    public init(style: GraphStyle = .light, title: String? = nil) {
        self.style = style
        self.title = title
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
        out += "<g font-family=\"\(escape(style.font.name.map { "'\($0.replacing("'", with: ""))', " } ?? ""))system-ui, sans-serif\" "
            + "font-size=\"\(number(style.font.size))\" stroke-linejoin=\"round\">\n"
        var names: [GraphElementID: String] = [:]
        for node in scene.nodes { names[.node(node.id)] = node.value.label }
        for group in scene.groups { names[.group(group.id)] = group.label?.text }
        for edge in scene.edges { names[.edge(edge.id)] = edge.label?.text }
        for item in drawing.items {
            let kind: String, id: String
            switch item.element {
            case .node(let value): (kind, id) = ("node", value.rawValue)
            case .edge(let value): (kind, id) = ("edge", value.rawValue)
            case .group(let value): (kind, id) = ("group", value.rawValue)
            }
            if case .text(let text, let frame, let alignment) = item.shape {
                let center = alignment == .center
                let color = item.role == .node ? (item.isDetail ? style.nodeDetail ?? style.nodeLabel : style.nodeLabel)
                    : item.role == .edge ? style.edgeLabel : style.groupLabel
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
                let width = style.borderWidth(item.role)
                out += "<path d=\"\(path(section))Z\"\(paint("fill", style.nodeFill))"
                    + (width > 0 ? "\(paint("stroke", style.nodeStroke)) stroke-width=\"\(number(width))\"/>" : "/>")
            case .box(let frame):
                let fill = item.role == .group ? style.groupFill : style.nodeFill
                let stroke = item.role == .group ? style.groupStroke : style.nodeStroke
                let width = style.borderWidth(item.role)
                out += "<rect x=\"\(number(frame.x))\" y=\"\(number(frame.y))\" width=\"\(number(frame.width))\" "
                    + "height=\"\(number(frame.height))\" rx=\"\(number(min(style.cornerRadius, frame.width / 2, frame.height / 2)))\""
                    + "\(paint("fill", fill))"
                    + (width > 0 ? "\(paint("stroke", stroke)) stroke-width=\"\(number(width))\"/>" : "/>")
            case .route(let section):
                out += "<path d=\"\(path(section))\" fill=\"none\"\(paint("stroke", item.role == .node ? style.nodeLabel : style.edge)) "
                    + "stroke-width=\"\(number(item.role == .node ? min(style.lineWidth, 1.1) : style.lineWidth))\"/>"
            case .marker(let a, let b, let c):
                out += "<path d=\"M\(pair(a))L\(pair(b))L\(pair(c))Z\"\(paint("fill", style.edge))/>"
            case .text: break
            }
            out += "</g>\n"
        }
        return out + "</g>\n</svg>\n"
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
