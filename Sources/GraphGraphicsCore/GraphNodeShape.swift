// SPDX-License-Identifier: Apache-2.0

/// The role of a step in a control flow, drawn as the outline of its node.
///
/// The outlines are the usual ones of flowcharts. The role is also announced to assistive
/// technologies, so it is never carried by the outline alone.
public enum GraphNodeShape: String, Hashable, Sendable, Codable, CaseIterable {
    /// Any node or step: a rectangle.
    case box
    /// The start or the end: a rectangle with round ends.
    case terminal
    /// A question with several ways out: a rhombus.
    case decision
    /// Input or output: a parallelogram.
    case data

    /// The size of a node that holds content of this size, with padding on every side.
    public func size(fitting width: Double, _ height: Double, horizontalPadding: Double = 12, verticalPadding: Double = 7) -> (width: Double, height: Double) {
        let outer = (width: width + 2 * horizontalPadding, height: height + 2 * verticalPadding)
        return switch self {
        case .box: outer
        case .terminal: (outer.width + outer.height / 3, outer.height)
        // A rectangle fits into a rhombus if its shares of both diagonals add up to one or less.
        case .decision: ((width + horizontalPadding) / 0.6, (height + verticalPadding) / 0.4)
        case .data: (outer.width + outer.height / 2, outer.height)
        }
    }
}

/// The border of a placed node. Every outline is convex and touches all four sides of its frame.
struct NodeOutline {
    let frame: GraphRect
    var shape = GraphNodeShape.box

    /// How far the upper left corner of a parallelogram stands to the right of the lower one.
    private var slant: Double { min(frame.height / 2, frame.width / 4) }

    func contains(_ point: GraphPoint) -> Bool {
        guard frame.contains(point) else { return false }
        let center = frame.center
        switch shape {
        case .box: return true
        case .terminal:
            let radius = min(frame.width, frame.height) / 2
            let dx = max(0, abs(point.x - center.x) - (frame.width / 2 - radius)), dy = max(0, abs(point.y - center.y) - (frame.height / 2 - radius))
            return dx * dx + dy * dy <= radius * radius
        case .decision: return abs(point.x - center.x) / frame.width + abs(point.y - center.y) / frame.height <= 0.5
        case .data:
            let left = frame.x + slant * (frame.maxY - point.y) / frame.height
            return point.x >= left && point.x <= left + frame.width - slant
        }
    }

    /// Where the way from the center to a point leaves the outline.
    func exit(toward point: GraphPoint) -> GraphPoint? {
        guard let corner = frame.exit(toward: point) else { return nil }
        return shape == .box ? corner : border(from: frame.center, to: corner)
    }

    /// The point of the outline straight behind a point on a side of the frame.
    func border(behind point: GraphPoint, side: GraphSide) -> GraphPoint {
        guard shape != .box else { return point }
        let inner: GraphPoint = side == .top || side == .bottom ? .init(x: point.x, y: frame.center.y) : .init(x: frame.center.x, y: point.y)
        return contains(inner) ? border(from: inner, to: point) : point
    }

    /// Space between the left side of the frame and the outline, over this height around the middle.
    func inset(height: Double) -> Double {
        let half = min(height, frame.height) / 2
        return [-half, half].map { border(behind: .init(x: frame.x, y: frame.center.y + $0), side: .left).x - frame.x }.max() ?? 0
    }

    /// Between a point inside and one on the frame.
    private func border(from inside: GraphPoint, to outside: GraphPoint) -> GraphPoint {
        if contains(outside) { return outside }
        var low = 0.0, high = 1.0
        for _ in 0..<50 {
            let middle = (low + high) / 2
            if contains(inside.interpolated(to: outside, middle)) { low = middle } else { high = middle }
        }
        return inside.interpolated(to: outside, low)
    }

    /// The closed border, or `nil` for a box, whose corners depend on the style.
    var path: GraphSection? {
        let left = frame.x, right = frame.maxX, top = frame.y, bottom = frame.maxY, center = frame.center
        func point(_ x: Double, _ y: Double) -> GraphPoint { .init(x: x, y: y) }
        switch shape {
        case .box: return nil
        case .decision: return .init(polyline: [point(center.x, top), point(right, center.y), point(center.x, bottom), point(left, center.y), point(center.x, top)])
        case .data: return .init(polyline: [point(left + slant, top), point(right, top), point(right - slant, bottom), point(left, bottom), point(left + slant, top)])
        case .terminal:
            let r = min(frame.width, frame.height) / 2, k = r * (1 - 0.5522847498)
            return .init(start: point(left + r, top), segments: [
                .line(to: point(right - r, top)), .cubic(point(right - k, top), point(right, top + k), to: point(right, top + r)),
                .line(to: point(right, bottom - r)), .cubic(point(right, bottom - k), point(right - k, bottom), to: point(right - r, bottom)),
                .line(to: point(left + r, bottom)), .cubic(point(left + k, bottom), point(left, bottom - k), to: point(left, bottom - r)),
                .line(to: point(left, top + r)), .cubic(point(left, top + k), point(left + k, top), to: point(left + r, top)),
            ])
        }
    }
}

extension GraphScene.Node {
    var outline: NodeOutline { .init(frame: frame, shape: value.shape) }
}
