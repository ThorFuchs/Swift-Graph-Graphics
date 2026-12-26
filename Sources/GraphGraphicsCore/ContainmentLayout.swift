// SPDX-License-Identifier: Apache-2.0

/// Boxes in boxes: what is part of what, without lines.
///
/// A node with children becomes a group with its label as the title, and the others stay nodes. Children fill
/// rows in their order, and all of a row's groups are as tall as the tallest one. The size of a box follows from its
/// content and means nothing. Several nodes may have no parent.
public struct ContainmentLayout: GraphLayoutProvider {
    public let gap, padding: Double
    /// The width of the drawing over its height that the rows aim for.
    public let aspect: Double

    public init(gap: Double = 10, padding: Double = 10, aspect: Double = 1.6) {
        self.gap = gap
        self.padding = padding
        self.aspect = aspect
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "containment", version: "1", options: "gap=\(gap);padding=\(padding);aspect=\(aspect)")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .groups, .nestedGroups, .groupLabels] }

    private struct Box {
        var width = 0.0, height = 0.0
        /// The children by row, and the height of each row.
        var rows: [(children: [Int], height: Double)] = []
    }

    public func layout(_ input: [TreeItem]) throws -> GraphScene {
        guard [gap, padding, aspect].allSatisfy({ $0.isFinite && $0 >= 0 }), aspect > 0 else { throw GraphIssue.invalidGeometry }
        guard !input.isEmpty else { throw GraphIssue.emptyTree }
        // One more root holds all others and isn't drawn.
        var name = "all"
        let taken = Set(input.map(\.node.id.rawValue))
        while taken.contains(name) { name += "+" }
        let all = NodeID(name)
        let tree = try OrderedTree([TreeItem(try .init(id: all, label: "", width: 1, height: 1))] + input.map { TreeItem($0.node, parent: $0.parent ?? all) })
        guard tree.children.count(where: { !$0.isEmpty }) <= GraphLimits.groups + 1 else { throw GraphIssue.tooLarge }

        var boxes = [Box](repeating: .init(), count: tree.nodes.count)
        for index in tree.nodes.indices.reversed() {
            let node = tree.nodes[index], children = tree.children[index]
            guard !children.isEmpty else {
                boxes[index] = .init(width: node.width, height: node.height)
                continue
            }
            boxes[index] = rows(of: children, boxes)
            guard index > 0 else { continue }
            boxes[index].width = max(boxes[index].width, node.width) + 2 * padding
            boxes[index].height += node.height + 2 * padding + gap / 2
        }

        var nodes: [GraphScene.Node] = [], groups: [GraphScene.Group] = []
        var frames = [GraphRect](repeating: .init(x: 0, y: 0, width: boxes[0].width, height: boxes[0].height), count: tree.nodes.count)
        for index in tree.nodes.indices {
            let node = tree.nodes[index], frame = frames[index], parent = tree.parent[index]
            let group = parent > 0 ? GroupID(tree.nodes[parent].id.rawValue) : nil
            var origin = GraphPoint(x: frame.x, y: frame.y)
            if index > 0 {
                guard !tree.children[index].isEmpty else {
                    nodes.append(.init(try .init(id: node.id, label: node.label, width: node.width, height: node.height, ports: node.ports, group: group,
                                                 symbol: node.symbol, detailLines: node.detailLines), origin: origin))
                    continue
                }
                let title = GraphRect(x: frame.x + (frame.width - node.width) / 2, y: frame.y + padding, width: node.width, height: node.height)
                groups.append(.init(id: .init(node.id.rawValue), parent: group, frame: frame, label: node.label.isEmpty ? nil : .init(node.label, frame: title)))
                origin = .init(x: frame.x + padding, y: title.maxY + gap / 2)
            }
            // Space that a wide title or a tall row leaves over stays around the content.
            let inner = frame.width - (index > 0 ? 2 * padding : 0)
            for row in boxes[index].rows {
                let width = row.children.reduce(-gap) { $0 + boxes[$1].width + gap }
                var x = origin.x + (index > 0 ? (inner - width) / 2 : 0)
                for child in row.children {
                    let isGroup = !tree.children[child].isEmpty
                    frames[child] = .init(x: x, y: origin.y, width: boxes[child].width, height: isGroup ? row.height : boxes[child].height)
                    x += boxes[child].width + gap
                }
                origin.y += row.height + gap
            }
        }
        return try GraphScene(nodes: nodes, groups: groups, edges: []).movedToOrigin()
    }

    /// Rows in the given order, broken at the width that comes closest to the wanted shape with little waste.
    private func rows(of children: [Int], _ boxes: [Box]) -> Box {
        let widest = children.map { boxes[$0].width }.max() ?? 0, total = children.reduce(-gap) { $0 + boxes[$1].width + gap }
        var best: (box: Box, cost: Double)?
        let steps = min(children.count, 24)
        for step in 0..<max(steps, 1) {
            let limit = steps > 1 ? widest + (total - widest) * Double(step) / Double(steps - 1) : total
            var box = Box(), row: [Int] = [], width = 0.0
            func close() {
                let height = row.map { boxes[$0].height }.max() ?? 0
                box.height += height + (box.rows.isEmpty ? 0 : gap)
                box.width = max(box.width, width)
                box.rows.append((row, height))
            }
            for child in children {
                let next = row.isEmpty ? boxes[child].width : width + gap + boxes[child].width
                if !row.isEmpty, next > limit + 1e-6 {
                    close()
                    (row, width) = ([child], boxes[child].width)
                } else {
                    row.append(child)
                    width = next
                }
            }
            close()
            // The area of the smallest frame of the wanted shape around the rows.
            let side = max(box.width, box.height * aspect), cost = side * side / aspect
            if cost < (best?.cost ?? .infinity) - 1e-6 { best = (box, cost) }
        }
        return best?.box ?? .init()
    }
}
