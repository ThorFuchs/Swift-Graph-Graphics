// SPDX-License-Identifier: Apache-2.0

/// The outline of a node, as flowcharts use it for the role of a step.
///
/// The outline fills the measured box. ``size(for:height:padding:)`` gives the box that content needs.
public enum GraphNodeShape: String, Hashable, Sendable, Codable, CaseIterable {
    /// A step: a box with the corner radius of the style.
    case box
    /// A start or an end: a box with round ends.
    case capsule
    /// A decision.
    case diamond
    /// Data that goes in or out: a parallelogram.
    case parallelogram

    /// The box around content of this size, so that the content stays inside the outline.
    public func size(for width: Double, height: Double, padding: Double = 8) -> (width: Double, height: Double) {
        switch self {
        case .box: return (width + 2 * padding, height + 2 * padding)
        case .capsule: return (width + 2 * padding + height, height + 2 * padding)
        case .diamond:
            // A box inside a diamond uses up the same share of width and height that the two halves leave.
            let inner = (width: width + padding, height: height + padding / 2)
            return (inner.width * 1.5, inner.height * 3)
        case .parallelogram:
            let box = height + 2 * padding
            return (width + 2 * padding + 2 * box * Self.slant, box)
        }
    }

    /// The sideways shift of a parallelogram's upper side, as a share of its height.
    static let slant = 0.35

    private func shift(_ frame: GraphRect) -> Double { min(frame.height * Self.slant, frame.width / 3) }

    /// The outline as one closed path. A plain box has none: its corners depend on the style.
    package func outline(in frame: GraphRect) -> GraphSection? {
        func path(_ points: [GraphPoint]) -> GraphSection? { GraphSection(polyline: points + points.prefix(1)) }
        let c = frame.center
        switch self {
        case .box: return nil
        case .capsule:
            let r = min(frame.width, frame.height) / 2, k = r * 0.5522847498
            func p(_ x: Double, _ y: Double) -> GraphPoint { .init(x: x, y: y) }
            let (l, t, e, b) = (frame.x, frame.y, frame.maxX, frame.maxY)
            return .init(start: p(l + r, t), segments: [
                .line(to: p(e - r, t)), .cubic(p(e - r + k, t), p(e, t + r - k), to: p(e, t + r)),
                .line(to: p(e, b - r)), .cubic(p(e, b - r + k), p(e - r + k, b), to: p(e - r, b)),
                .line(to: p(l + r, b)), .cubic(p(l + r - k, b), p(l, b - r + k), to: p(l, b - r)),
                .line(to: p(l, t + r)), .cubic(p(l, t + r - k), p(l + r - k, t), to: p(l + r, t)),
            ])
        case .diamond:
            return path([.init(x: c.x, y: frame.y), .init(x: frame.maxX, y: c.y), .init(x: c.x, y: frame.maxY), .init(x: frame.x, y: c.y)])
        case .parallelogram:
            let s = shift(frame)
            return path([.init(x: frame.x + s, y: frame.y), .init(x: frame.maxX, y: frame.y), .init(x: frame.maxX - s, y: frame.maxY), .init(x: frame.x, y: frame.maxY)])
        }
    }

    /// The point of the outline that a line meets which comes straight at `side`, `offset` points right of or below the center.
    func anchor(on side: GraphSide, offset: Double, in frame: GraphRect) -> GraphPoint {
        let c = frame.center, upright = side == .left || side == .right
        let half = (along: upright ? frame.width / 2 : frame.height / 2, across: upright ? frame.height / 2 : frame.width / 2)
        let o = min(max(offset, -half.across), half.across)
        var inset: Double
        switch self {
        case .box: inset = 0
        case .diamond: inset = half.along * abs(o) / half.across
        case .capsule:
            let r = min(half.along, half.across), past = max(0, abs(o) - (half.across - r))
            inset = r - max(0, r * r - past * past).squareRoot()
        case .parallelogram:
            let s = shift(frame)
            if upright {
                // The left side moves in toward the top, the right side toward the bottom.
                inset = s / 2 + (side == .left ? -1 : 1) * s * o / frame.height
            } else {
                // Beyond the upper or lower side the line meets the slanted one.
                let missing = side == .top ? (frame.x + s) - (c.x + o) : (c.x + o) - (frame.maxX - s)
                inset = max(0, missing) / s * frame.height
            }
        }
        inset = min(inset, half.along)
        switch side {
        case .left: return .init(x: frame.x + inset, y: c.y + o)
        case .right: return .init(x: frame.maxX - inset, y: c.y + o)
        case .top: return .init(x: c.x + o, y: frame.y + inset)
        case .bottom: return .init(x: c.x + o, y: frame.maxY - inset)
        }
    }
}
