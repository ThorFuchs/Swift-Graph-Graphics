// SPDX-License-Identifier: Apache-2.0

/// The border of a placed node or group, for lines that come from any direction, clicks and icons.
/// Every outline is convex, except for the hollow under an OR gate.
package struct NodeOutline {
    let frame: GraphRect
    var shape = GraphNodeShape.box

    package func contains(_ point: GraphPoint) -> Bool {
        guard frame.contains(point) else { return false }
        guard shape != .box else { return true }
        if shape == .orGate, point.y > border(behind: point, side: .bottom).y { return false }
        return point.x >= border(behind: point, side: .left).x && point.x <= border(behind: point, side: .right).x
    }

    /// Where the way from the center to a point leaves the outline.
    package func exit(toward point: GraphPoint) -> GraphPoint? {
        guard let corner = frame.exit(toward: point) else { return nil }
        if contains(corner) { return corner }
        var low = 0.0, high = 1.0
        for _ in 0..<50 {
            let middle = (low + high) / 2
            if contains(frame.center.interpolated(to: corner, middle)) { low = middle } else { high = middle }
        }
        return frame.center.interpolated(to: corner, low)
    }

    /// The point of the outline straight behind a point beside the frame.
    func border(behind point: GraphPoint, side: GraphSide) -> GraphPoint {
        let upright = side == .left || side == .right
        return shape.anchor(on: side, offset: upright ? point.y - frame.center.y : point.x - frame.center.x, in: frame)
    }

    /// Space between the left side of the frame and the outline, over this height around the middle.
    func inset(height: Double) -> Double {
        let half = min(height, frame.height) / 2
        return [-half, half].map { border(behind: .init(x: frame.x, y: frame.center.y + $0), side: .left).x - frame.x }.max() ?? 0
    }
}

extension GraphScene.Node {
    package var outline: NodeOutline { .init(frame: frame, shape: value.shape) }
}
