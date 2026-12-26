// SPDX-License-Identifier: Apache-2.0

/// Rows on top of each other in one box, with an optional title. The box is a group of the scene and every row a node.
///
/// All rows get the width of the widest one, so that their borders meet.
struct RowCard {
    static let titleGap = 4.0

    let id: GroupID
    let title: MeasuredLabel?
    let rows: [MeasuredNode]
    let padding: Double

    init(id: GroupID, title: MeasuredLabel? = nil, rows: [MeasuredNode], padding: Double, minimumWidth: Double = 0) throws {
        self.id = id
        self.title = title
        self.padding = padding
        let width = max(rows.map(\.width).max() ?? 0, minimumWidth - 2 * padding)
        self.rows = try rows.map {
            if $0.shape != .box { throw GraphIssue.unsupported(.nodeShapes, provider: "card", element: .node($0.id)) }
            if $0.caption != nil { throw GraphIssue.unsupported(.captions, provider: "card", element: .node($0.id)) }
            return try $0.placed(in: id, width: width)
        }
    }

    var width: Double { max(rows.first?.width ?? 0, title?.width ?? 0) + 2 * padding }
    var height: Double { rows.reduce(2 * padding) { $0 + $1.height } + (title.map { $0.height + Self.titleGap } ?? 0) }

    func placed(in frame: GraphRect) -> (group: GraphScene.Group, rows: [GraphScene.Node]) {
        var y = frame.y + padding, label: GraphScene.Label?
        if let title {
            label = .init(title, center: .init(x: frame.center.x, y: y + title.height / 2))
            y += title.height + Self.titleGap
        }
        let nodes = rows.map { row in
            defer { y += row.height }
            return GraphScene.Node(row, origin: .init(x: frame.center.x - row.width / 2, y: y))
        }
        return (.init(id: id, frame: frame, label: label), nodes)
    }
}

/// The way across the gap between two levels: straight on, one S-curve or two right angles.
func crossing(from start: GraphPoint, to end: GraphPoint, bendingFrom gapStart: Double, to gapEnd: Double, connector: TreeConnector) -> GraphSection {
    guard abs(start.y - end.y) > 1e-9 else { return .init(start: start, segments: [.line(to: end)]) }
    let middle = (gapStart + gapEnd) / 2
    var segments: [GraphSegment] = []
    if connector == .elbow {
        segments = [.line(to: .init(x: middle, y: start.y)), .line(to: .init(x: middle, y: end.y)), .line(to: end)]
    } else {
        if abs(gapStart - start.x) > 1e-9 { segments.append(.line(to: .init(x: gapStart, y: start.y))) }
        segments.append(.cubic(.init(x: middle, y: start.y), .init(x: middle, y: end.y), to: .init(x: gapEnd, y: end.y)))
        if abs(end.x - gapEnd) > 1e-9 { segments.append(.line(to: end)) }
    }
    return .init(start: start, segments: segments)
}
