// SPDX-License-Identifier: Apache-2.0

/// A point in scene coordinates: points, x to the right and y down.
public struct GraphPoint: Hashable, Sendable, Codable {
    public var x, y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    var isValid: Bool {
        x.isFinite && y.isFinite && abs(x) <= GraphLimits.coordinate && abs(y) <= GraphLimits.coordinate
    }

    func distance(to other: GraphPoint) -> Double {
        let dx = other.x - x, dy = other.y - y
        return (dx * dx + dy * dy).squareRoot()
    }

    func interpolated(to other: GraphPoint, _ t: Double) -> GraphPoint {
        .init(x: x + (other.x - x) * t, y: y + (other.y - y) * t)
    }
}

/// An axis-aligned box with its origin at the upper left.
public struct GraphRect: Hashable, Sendable, Codable {
    public var x, y, width, height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(center: GraphPoint, width: Double, height: Double) {
        self.init(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var center: GraphPoint { .init(x: x + width / 2, y: y + height / 2) }

    /// Finite, inside the coordinate limit and with a positive size.
    var isValid: Bool {
        width.isFinite && height.isFinite && width > 0 && height > 0
            && GraphPoint(x: x, y: y).isValid && GraphPoint(x: maxX, y: maxY).isValid
    }

    public func contains(_ point: GraphPoint) -> Bool {
        point.x >= x && point.x <= maxX && point.y >= y && point.y <= maxY
    }

    /// Whether the interiors share an area. Boxes that only touch, within `tolerance`, don't intersect.
    public func intersects(_ other: GraphRect, tolerance: Double = 1e-6) -> Bool {
        min(maxX, other.maxX) - max(x, other.x) > tolerance && min(maxY, other.maxY) - max(y, other.y) > tolerance
    }

    public func insetBy(_ distance: Double) -> GraphRect {
        .init(x: x + distance, y: y + distance, width: width - 2 * distance, height: height - 2 * distance)
    }

    mutating func formUnion(_ point: GraphPoint) {
        let right = max(maxX, point.x), bottom = max(maxY, point.y)
        x = min(x, point.x)
        y = min(y, point.y)
        width = right - x
        height = bottom - y
    }

    mutating func formUnion(_ rect: GraphRect) {
        formUnion(GraphPoint(x: rect.x, y: rect.y))
        formUnion(GraphPoint(x: rect.maxX, y: rect.maxY))
    }
}

/// One piece of a route, starting where the previous one ends.
public enum GraphSegment: Hashable, Sendable, Codable {
    case line(to: GraphPoint)
    case cubic(GraphPoint, GraphPoint, to: GraphPoint)

    public var end: GraphPoint {
        switch self {
        case .line(let end), .cubic(_, _, let end): end
        }
    }

    var points: [GraphPoint] {
        switch self {
        case .line(let end): [end]
        case .cubic(let a, let b, let end): [a, b, end]
        }
    }
}

/// A connected piece of a route. An edge may have several disjoint sections.
///
/// A tip marks where an arrowhead ends beyond the path. The arrowhead then spans from the
/// end of the path to the tip. Without a tip it ends at the end of the path.
public struct GraphSection: Hashable, Sendable, Codable {
    public let start: GraphPoint
    public let segments: [GraphSegment]
    public let startTip, endTip: GraphPoint?

    public init(start: GraphPoint, segments: [GraphSegment], startTip: GraphPoint? = nil, endTip: GraphPoint? = nil) {
        self.start = start
        self.segments = segments
        self.startTip = startTip
        self.endTip = endTip
    }

    /// A polyline, or `nil` with fewer than two points.
    public init?(polyline points: [GraphPoint]) {
        guard points.count >= 2 else { return nil }
        self.init(start: points[0], segments: points.dropFirst().map { .line(to: $0) })
    }

    public var end: GraphPoint { segments.last?.end ?? start }

    /// Start, control, end and tip points.
    public var allPoints: [GraphPoint] {
        [start] + segments.flatMap(\.points) + [startTip, endTip].compactMap { $0 }
    }

    /// The path as a polyline, with `steps` pieces for each cubic.
    public func flattened(steps: Int = 16) -> [GraphPoint] {
        var result = [start]
        for segment in segments {
            let from = result[result.count - 1]
            switch segment {
            case .line(let end): result.append(end)
            case .cubic(let a, let b, let end):
                for step in 1..<max(steps, 2) {
                    let t = Double(step) / Double(max(steps, 2)), u = 1 - t
                    let w0 = u * u * u, w1 = 3 * u * u * t, w2 = 3 * u * t * t, w3 = t * t * t
                    result.append(.init(
                        x: w0 * from.x + w1 * a.x + w2 * b.x + w3 * end.x,
                        y: w0 * from.y + w1 * a.y + w2 * b.y + w3 * end.y))
                }
                result.append(end)
            }
        }
        return result
    }
}
