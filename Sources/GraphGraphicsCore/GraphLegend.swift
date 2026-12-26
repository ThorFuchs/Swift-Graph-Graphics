// SPDX-License-Identifier: Apache-2.0

/// What a color, an outline or a line stands for.
///
/// Give a node or an edge the same color or line as its entry, and assistive technologies announce the entry with it.
public struct GraphLegendEntry: Hashable, Sendable, Codable {
    public let label: MeasuredLabel
    public let color: GraphColor?
    public let shape: GraphNodeShape
    /// Shows a line instead of an outline.
    public let line: GraphLine?

    public init(_ label: MeasuredLabel, color: GraphColor? = nil, shape: GraphNodeShape = .circle) {
        self.label = label
        self.color = color
        self.shape = shape
        line = nil
    }

    public init(_ label: MeasuredLabel, line: GraphLine) {
        self.label = label
        color = nil
        shape = .box
        self.line = line
    }
}

extension GraphScene {
    /// An entry of the legend with its place.
    public struct LegendItem: Hashable, Sendable, Codable {
        static let swatch = 12.0, stroke = 24.0, spacing = 6.0

        public let entry: GraphLegendEntry
        public let origin: GraphPoint

        public init(_ entry: GraphLegendEntry, origin: GraphPoint) {
            self.entry = entry
            self.origin = origin
        }

        private var mark: Double { entry.line == nil ? Self.swatch : Self.stroke }

        public var frame: GraphRect {
            .init(x: origin.x, y: origin.y, width: mark + Self.spacing + entry.label.width, height: max(Self.swatch, entry.label.height))
        }

        var sample: GraphRect { .init(x: origin.x, y: frame.center.y - Self.swatch / 2, width: mark, height: Self.swatch) }
        var text: GraphRect {
            .init(x: origin.x + mark + Self.spacing, y: frame.center.y - entry.label.height / 2, width: entry.label.width, height: entry.label.height)
        }
    }

    /// The scene with a legend below it, in as many rows as its width needs. A legend that is already there is replaced.
    public func withLegend(_ entries: [GraphLegendEntry], gap: Double = 20) throws -> GraphScene {
        guard gap.isFinite, gap >= 0 else { throw GraphIssue.invalidGeometry }
        let plain = try GraphScene(nodes: nodes, groups: groups, edges: edges, diagnostics: diagnostics)
        var items: [LegendItem] = [], x = plain.bounds.x, y = plain.bounds.maxY + gap, row = 0.0
        for entry in entries {
            let size = LegendItem(entry, origin: .init(x: 0, y: 0)).frame
            if x > plain.bounds.x, x + size.width > plain.bounds.maxX { (x, y, row) = (plain.bounds.x, y + row + 6, 0) }
            items.append(.init(entry, origin: .init(x: x, y: y)))
            x += size.width + 18
            row = max(row, size.height)
        }
        return try GraphScene(nodes: nodes, groups: groups, edges: edges, legend: items, diagnostics: diagnostics)
    }
}

/// Sizes and widths that stand for values.
public enum GraphValueScale {
    /// The side of a circle or a square whose area is proportional to a value, so that twice the value looks twice as large.
    ///
    /// Values are not negative, and `largest` belongs to `maximum`. Tiny values get at least `smallest`, so that they can be seen and clicked.
    public static func side(_ value: Double, maximum: Double, largest: Double = 64, smallest: Double = 8) -> Double {
        max(smallest, largest * share(value, maximum).squareRoot())
    }

    /// A line width for ``GraphLine/width``, proportional to a value.
    public static func width(_ value: Double, maximum: Double, largest: Double = 8, smallest: Double = 0.6) -> Double {
        min(GraphLine.maximumWidth, max(smallest, largest * share(value, maximum)))
    }

    private static func share(_ value: Double, _ maximum: Double) -> Double {
        guard value.isFinite, maximum.isFinite, maximum > 0 else { return 0 }
        return min(max(value / maximum, 0), 1)
    }
}
