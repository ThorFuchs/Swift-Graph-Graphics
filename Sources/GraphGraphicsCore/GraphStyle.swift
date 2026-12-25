// SPDX-License-Identifier: Apache-2.0

/// An sRGB color with components from 0 to 1.
public struct GraphColor: Hashable, Sendable, Codable {
    public var red, green, blue, alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        func clamp(_ value: Double) -> Double { value.isFinite ? min(max(value, 0), 1) : 0 }
        self.red = clamp(red)
        self.green = clamp(green)
        self.blue = clamp(blue)
        self.alpha = clamp(alpha)
    }

    /// `0xRRGGBB`.
    public init(hex: UInt32, alpha: Double = 1) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, alpha: alpha)
    }

    public func opacity(_ value: Double) -> GraphColor { .init(red: red, green: green, blue: blue, alpha: alpha * value) }

    var hex: String {
        "#" + [red, green, blue].map { component in
            let digits = String(component.isFinite ? Int((min(max(component, 0), 1) * 255).rounded()) : 0, radix: 16)
            return digits.count == 1 ? "0" + digits : digits
        }.joined()
    }
}

/// Paint and type for a scene. Changing it never needs a layout, except for the font:
/// measure the labels with the same font that draws them.
public struct GraphStyle: Hashable, Sendable, Codable {
    public struct Font: Hashable, Sendable, Codable {
        /// A PostScript or family name, or `nil` for the system font.
        public var name: String?
        public var size: Double

        public init(name: String? = nil, size: Double = 12) {
            self.name = name
            self.size = size
        }
    }

    public enum Alignment: String, Hashable, Sendable, Codable { case leading, center }

    /// `nil` leaves the background transparent.
    public var background: GraphColor?
    public var nodeFill, nodeStroke, nodeLabel: GraphColor
    public var groupFill, groupStroke, groupLabel: GraphColor
    public var edge, edgeLabel, selection: GraphColor
    /// A gradient or pattern in place of ``nodeFill``. The plain color stays where a word on the fill would have less
    /// contrast than 4.5 to 1 and less than on the plain color.
    public var nodePattern: GraphFill?
    /// A gradient or pattern in place of ``groupFill``, for groups, lanes and bands. The rule of ``nodePattern``
    /// applies to all words, because nodes and connections lie on a group.
    public var groupPattern: GraphFill?
    public var lineWidth = 1.25
    /// The border of node boxes, or `nil` for ``lineWidth``. With 0 only a selected node has a border.
    public var nodeBorderWidth: Double?
    /// The border of groups, lanes and bands, or `nil` for ``lineWidth``. With 0 only their fill shows.
    public var groupBorderWidth: Double?
    /// The color of the quiet lines of a label, see ``MeasuredNode/detailLines``, or `nil` for ``nodeLabel``.
    public var nodeDetail: GraphColor?
    public var cornerRadius = 6.0
    /// Rounds the corners of connections, or `nil` for sharp ones.
    public var lineRadius: Double?
    /// Used where the provider gave no arrow tip.
    public var markerLength = 9.0
    public var markerWidth = 7.0
    public var font = Font()
    public var nodeAlignment = Alignment.center
    /// Space inside a node box before a leading label.
    public var nodePadding = 8.0
    /// Space around the scene in exports.
    public var margin = 8.0

    /// The style with usable metrics: a value that isn't finite becomes the default, others are limited to 0...1,000.
    package var usable: GraphStyle {
        var result = self
        func limit(_ path: WritableKeyPath<GraphStyle, Double>, default value: Double, from minimum: Double = 0) {
            let metric = result[keyPath: path]
            result[keyPath: path] = metric.isFinite ? min(max(metric, minimum), 1_000) : value
        }
        limit(\.lineWidth, default: 1.25)
        if let width = nodeBorderWidth { result.nodeBorderWidth = width.isFinite ? min(max(width, 0), 1_000) : nil }
        if let width = groupBorderWidth { result.groupBorderWidth = width.isFinite ? min(max(width, 0), 1_000) : nil }
        if let radius = lineRadius { result.lineRadius = radius.isFinite ? min(max(radius, 0), 1_000) : nil }
        limit(\.cornerRadius, default: 6)
        limit(\.markerLength, default: 9)
        limit(\.markerWidth, default: 7)
        limit(\.font.size, default: 12, from: 1)
        limit(\.nodePadding, default: 8)
        limit(\.margin, default: 8)
        result.nodePattern = readable(nodePattern, plain: nodeFill, words: [nodeLabel, nodeDetail].compactMap(\.self))
        result.groupPattern = readable(groupPattern, plain: groupFill, words: [groupLabel, edgeLabel, nodeLabel, nodeDetail].compactMap(\.self))
        return result
    }

    /// The width of a box border in a usable style. A selected box always has a visible border.
    package func borderWidth(_ role: GraphDrawing.Role, selected: Bool = false) -> Double {
        let width = role == .node ? nodeBorderWidth ?? lineWidth : role == .group ? groupBorderWidth ?? lineWidth : lineWidth
        return selected ? 2 * max(width, lineWidth) : width
    }

    /// Every other color follows from these four.
    public init(ink: GraphColor, paper: GraphColor?, rule: GraphColor, accent: GraphColor) {
        background = paper
        nodeFill = accent.opacity(0.12)
        nodeStroke = accent
        nodeLabel = ink
        groupFill = rule.opacity(0.08)
        groupStroke = rule
        groupLabel = ink
        edge = rule
        edgeLabel = ink
        selection = accent
    }

    public static let light = GraphStyle(ink: .init(hex: 0x1C1C1E), paper: nil, rule: .init(hex: 0x6C6C70), accent: .init(hex: 0x0A5CC2))
    public static let dark = GraphStyle(ink: .init(hex: 0xF2F2F7), paper: nil, rule: .init(hex: 0xA1A1A6), accent: .init(hex: 0x6CB2FF))

    /// Reads the roles of a resolved token theme, such as `diagram-v1` of Swift-Styles, without depending on it.
    ///
    /// `color` receives the paths `component.canvas.fill`, `component.nodeLabel.color`,
    /// `component.edgeLabel.color`, `component.edge.color` and `component.area.fill`.
    /// Throws with the first path it can't resolve. Nothing falls back to another color.
    public init(tokens color: (String) -> GraphColor?) throws {
        func value(_ path: String) throws -> GraphColor {
            guard let value = color(path) else { throw GraphIssue.provider("tokens", message: "Unresolved color \(path)") }
            return value
        }
        try self.init(ink: value("component.nodeLabel.color"), paper: value("component.canvas.fill"),
                      rule: value("component.edge.color"), accent: value("component.area.fill"))
        edgeLabel = try value("component.edgeLabel.color")
    }
}
