// SPDX-License-Identifier: Apache-2.0

/// How one edge is drawn when it means something else than the others: dashed, thick or colored.
///
/// It belongs to the graph and not to the ``GraphStyle``, because it carries meaning, such as "optional" or
/// "main path". It never changes the layout. Say in a label or a caption what it stands for: a color alone
/// can't be told apart by everyone, and assistive technologies don't announce the line.
public struct GraphLine: Hashable, Sendable, Codable {
    public enum Pattern: String, Hashable, Sendable, Codable, CaseIterable { case solid, dashed, dotted }

    public let pattern: Pattern
    /// A multiple of ``GraphStyle/lineWidth``, more than 0 and at most ``maximumWidth``.
    public let width: Double
    /// Replaces ``GraphStyle/edge`` for the line and its arrowheads. The caller picks a color that shows on the background.
    public let color: GraphColor?

    public static let maximumWidth = 10.0
    public static let solid = GraphLine()
    public static let dashed = GraphLine(.dashed)
    public static let dotted = GraphLine(.dotted)
    public static let thick = GraphLine(width: 2.5)

    public init(_ pattern: Pattern = .solid, width: Double = 1, color: GraphColor? = nil) {
        self.pattern = pattern
        self.width = width
        self.color = color
    }

    private enum Key: String, CodingKey { case pattern, width, color }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        try self.init(values.decodeIfPresent(Pattern.self, forKey: .pattern) ?? .solid,
                      width: values.decodeIfPresent(Double.self, forKey: .width) ?? 1,
                      color: values.decodeIfPresent(GraphColor.self, forKey: .color))
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        if pattern != .solid { try values.encode(pattern, forKey: .pattern) }
        if width != 1 { try values.encode(width, forKey: .width) }
        try values.encodeIfPresent(color, forKey: .color)
    }

    var isValid: Bool { width.isFinite && width > 0 && width <= Self.maximumWidth }

    /// Lengths of dashes and gaps for a line of this width in points, empty for a solid line. Dots are dashes
    /// without a length and need round caps.
    package func dashes(width: Double) -> [Double] {
        switch pattern {
        case .solid: []
        case .dashed: [max(4 * width, 5), max(2.5 * width, 3.5)]
        case .dotted: [0, max(2.2 * width, 3)]
        }
    }
}
