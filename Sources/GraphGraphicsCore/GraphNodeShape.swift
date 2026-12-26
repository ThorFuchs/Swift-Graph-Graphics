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
    /// A circle in a square box, an ellipse in any other: a node of a network, a chance, a basic event.
    case circle
    /// A result at the end of a branch. The tip points to the left, where the branch comes from.
    case triangle
    /// All inputs from below are needed. A fault tree uses it.
    case andGate
    /// One input from below is enough. A fault tree uses it.
    case orGate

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
        case .circle:
            let side = (width * width + height * height).squareRoot() + 2 * padding
            return (side, side)
        case .triangle: return ((width + padding) * 2, (height + padding / 2) * 4)
        case .andGate: return ((width + padding) * 1.3, (height + padding) * 2)
        case .orGate: return ((width + padding) * 2, (height + padding) * 2.5)
        }
    }

    /// The sideways shift of a parallelogram's upper side, as a share of its height.
    static let slant = 0.35

    /// The height of an AND gate's dome and of the hollow under an OR gate, as shares of the height.
    static let dome = 0.55, hollow = 0.15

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
        case .circle:
            let k = 0.5522847498, w = frame.width / 2, h = frame.height / 2
            func p(_ x: Double, _ y: Double) -> GraphPoint { .init(x: c.x + x * w, y: c.y + y * h) }
            return .init(start: p(0, -1), segments: [
                .cubic(p(k, -1), p(1, -k), to: p(1, 0)), .cubic(p(1, k), p(k, 1), to: p(0, 1)),
                .cubic(p(-k, 1), p(-1, k), to: p(-1, 0)), .cubic(p(-1, -k), p(-k, -1), to: p(0, -1)),
            ])
        case .triangle: return path([.init(x: frame.x, y: c.y), .init(x: frame.maxX, y: frame.y), .init(x: frame.maxX, y: frame.maxY)])
        case .andGate:
            let k = 0.5522847498, w = frame.width / 2, h = frame.height * Self.dome, base = frame.y + h
            func p(_ x: Double, _ y: Double) -> GraphPoint { .init(x: c.x + x * w, y: base + y * h) }
            return .init(start: .init(x: frame.x, y: frame.maxY), segments: [
                .line(to: p(-1, 0)), .cubic(p(-1, -k), p(-k, -1), to: p(0, -1)), .cubic(p(k, -1), p(1, -k), to: p(1, 0)),
                .line(to: .init(x: frame.maxX, y: frame.maxY)), .line(to: .init(x: frame.x, y: frame.maxY)),
            ])
        case .orGate:
            // Three parabolas: both sides stand upright at the bottom, and the hollow is flat in the middle.
            func parabola(_ from: GraphPoint, _ control: GraphPoint, _ to: GraphPoint) -> GraphSegment {
                .cubic(from.interpolated(to: control, 2 / 3), to.interpolated(to: control, 2 / 3), to: to)
            }
            let left = GraphPoint(x: frame.x, y: frame.maxY), right = GraphPoint(x: frame.maxX, y: frame.maxY), tip = GraphPoint(x: c.x, y: frame.y)
            return .init(start: left, segments: [
                parabola(left, .init(x: frame.x, y: c.y), tip), parabola(tip, .init(x: frame.maxX, y: c.y), right),
                parabola(right, .init(x: c.x, y: frame.maxY - 2 * Self.hollow * frame.height), left),
            ])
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
        case .circle:
            let share = o / half.across
            inset = half.along * (1 - max(0, 1 - share * share).squareRoot())
        case .triangle:
            switch side {
            case .left: inset = frame.width * abs(o) / half.across
            case .right: inset = 0
            case .top, .bottom: inset = half.along * (1 - (o + half.across) / frame.width)
            }
        case .andGate:
            let h = frame.height * Self.dome, share = upright ? max(0, h - (o + half.across)) / h : o / half.across
            switch side {
            case .bottom: inset = 0
            case .top: inset = h * (1 - max(0, 1 - share * share).squareRoot())
            case .left, .right: inset = half.along * (1 - max(0, 1 - share * share).squareRoot())
            }
        case .orGate:
            switch side {
            case .top: inset = frame.height * (1 - max(0, 1 - abs(o) / half.across).squareRoot())
            case .bottom: inset = frame.height * Self.hollow * (1 - o * o / (half.across * half.across))
            case .left, .right:
                let rest = 1 - (o + half.across) / frame.height
                inset = half.along * rest * rest
            }
        }
        // Only an OR gate and a triangle have points behind the middle.
        inset = min(inset, self == .orGate || self == .triangle ? 2 * half.along : half.along)
        switch side {
        case .left: return .init(x: frame.x + inset, y: c.y + o)
        case .right: return .init(x: frame.maxX - inset, y: c.y + o)
        case .top: return .init(x: c.x + o, y: frame.y + inset)
        case .bottom: return .init(x: c.x + o, y: frame.maxY - inset)
        }
    }
}
