// SPDX-License-Identifier: Apache-2.0

/// A work breakdown structure: the project on top, its main parts side by side, and the work
/// below each part as an indented list.
///
/// Every part of the first level gets a column. Deeper levels add an indent and no columns, so the
/// drawing stays narrow however deep the plan is.
public struct WorkBreakdownLayout: GraphLayoutProvider {
    public let columnGap, rowGap, levelGap, indent: Double

    public init(columnGap: Double = 24, rowGap: Double = 10, levelGap: Double = 40, indent: Double = 20) {
        self.columnGap = columnGap
        self.rowGap = rowGap
        self.levelGap = levelGap
        self.indent = indent
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "work-breakdown", version: "1", options: "columnGap=\(columnGap);rowGap=\(rowGap);levelGap=\(levelGap);indent=\(indent)")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes] }

    /// The usual codes: `1` for the project, `1.2` for its second part, `1.2.3` below that.
    ///
    /// Put them into the labels before measuring. The layout itself never changes text.
    public static func codes(for items: [TreeItem]) throws -> [NodeID: String] {
        let tree = try OrderedTree(items)
        var codes = ["1"]
        for index in tree.nodes.indices.dropFirst() {
            let parent = tree.parent[index], position = tree.children[parent].firstIndex(of: index) ?? 0
            codes.append("\(codes[parent]).\(position + 1)")
        }
        return Dictionary(uniqueKeysWithValues: zip(tree.nodes.map(\.id), codes))
    }

    public func layout(_ input: [TreeItem]) throws -> GraphScene {
        guard [columnGap, rowGap, levelGap, indent].allSatisfy({ $0.isFinite && $0 >= 0 }), levelGap > 0, indent > 0 else { throw GraphIssue.invalidGeometry }
        let tree = try OrderedTree(input), root = tree.nodes[0]
        var frames = [GraphRect](repeating: .init(x: 0, y: 0, width: root.width, height: root.height), count: tree.nodes.count)
        let parts = tree.children[0], partTop = root.height + levelGap
        let partHeight = parts.map { tree.nodes[$0].height }.max() ?? 0
        var x = 0.0
        for (position, part) in parts.enumerated() {
            // In preorder, the part's own work ends where the next part begins.
            let end = position + 1 < parts.count ? parts[position + 1] : tree.nodes.count
            var y = partTop + partHeight + rowGap * 1.6, right = x + tree.nodes[part].width
            frames[part] = .init(x: x, y: partTop + (partHeight - tree.nodes[part].height) / 2, width: tree.nodes[part].width, height: tree.nodes[part].height)
            for index in (part + 1)..<max(end, part + 1) {
                let node = tree.nodes[index]
                frames[index] = .init(x: x + Double(tree.depth[index] - 1) * indent, y: y, width: node.width, height: node.height)
                y += node.height + rowGap
                right = max(right, frames[index].maxX)
            }
            x = right + columnGap
        }
        if let first = parts.first, let last = parts.last {
            frames[0].x = (frames[first].center.x + frames[last].center.x - root.width) / 2
        }
        var edges: [GraphScene.Edge] = []
        for index in tree.nodes.indices.dropFirst() {
            let parent = frames[tree.parent[index]], child = frames[index]
            var points: [GraphPoint]
            if tree.depth[index] == 1 {
                let middle = parent.maxY + (partTop - parent.maxY) / 2
                points = [.init(x: parent.center.x, y: parent.maxY), .init(x: parent.center.x, y: middle), .init(x: child.center.x, y: middle), .init(x: child.center.x, y: child.y)]
                if abs(parent.center.x - child.center.x) < 1e-9 { points = [points[0], points[3]] }
            } else {
                let stem = parent.x + indent / 2
                points = [.init(x: stem, y: parent.maxY), .init(x: stem, y: child.center.y), .init(x: child.x, y: child.center.y)]
            }
            edges.append(tree.edge(to: index, sections: GraphSection(polyline: points).map { [$0] } ?? []))
        }
        return try GraphScene(nodes: zip(tree.nodes, frames).map { .init($0, origin: .init(x: $1.x, y: $1.y)) }, edges: edges).movedToOrigin()
    }
}
