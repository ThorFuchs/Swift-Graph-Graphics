// SPDX-License-Identifier: Apache-2.0

/// The root in the middle and its branches as tidy trees to the right and to the left.
///
/// Branches keep their order from top to bottom on each side. A side given in `sides` always
/// holds. The other branches split once, in order: the first ones go to the right and the rest
/// to the left. The split point is the one with the smallest difference between the leaf heights of both sides,
/// explicit branches included. On a tie the right side gets more branches.
public struct MindMapLayout: GraphLayoutProvider {
    public enum Side: String, Hashable, Sendable, Codable { case right, left }

    public let sides: [NodeID: Side]
    public let siblingGap, subtreeGap, levelGap: Double
    public let levels: TreeLevels
    public let connector: TreeConnector

    public init(sides: [NodeID: Side] = [:], siblingGap: Double = 12, subtreeGap: Double = 20,
                levelGap: Double = 40, levels: TreeLevels = .aligned, connector: TreeConnector = .curve) {
        self.sides = sides
        self.siblingGap = siblingGap
        self.subtreeGap = subtreeGap
        self.levelGap = levelGap
        self.levels = levels
        self.connector = connector
    }

    public var identity: GraphLayoutIdentity {
        let chosen = sides.sorted { $0.key < $1.key }.map { "\($0.key.rawValue.debugDescription):\($0.value.rawValue)" }
        return .init(name: "mind-map", version: "1", options: "siblingGap=\(siblingGap);subtreeGap=\(subtreeGap);"
            + "levelGap=\(levelGap);levels=\(levels.rawValue);connector=\(connector.rawValue);sides=[\(chosen.joined(separator: ","))]")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes] }

    public func layout(_ input: [TreeItem]) throws -> GraphScene {
        let tree = try OrderedTree(input)
        let branches = tree.children[0]
        let known = Set(branches.map { tree.nodes[$0].id })
        if let wrong = sides.keys.filter({ !known.contains($0) }).min() { throw GraphIssue.notABranch(wrong) }
        let right = rightBranches(tree)

        var frames = [GraphRect?](repeating: nil, count: tree.nodes.count)
        var routes = [GraphSection?](repeating: nil, count: tree.nodes.count)
        let root = tree.nodes[0]
        for (direction, chosen) in [(GraphDirection.right, right), (.left, Set(branches).subtracting(right))] {
            let part = tree.keeping(branches: chosen)
            let placed = try TidyTreeLayout(direction: direction, siblingGap: siblingGap, subtreeGap: subtreeGap,
                                            levelGap: levelGap, levels: levels, connector: connector).place(part.tree)
            // Both halves put the root's inner side at 0. Move them so that the root's center is there.
            let offset = direction == .right ? -root.width / 2 : root.width / 2
            for (local, index) in part.indices.enumerated() {
                var frame = placed.frames[local]
                frame.x += offset
                frames[index] = frame
                routes[index] = placed.routes[local]?.translated(x: offset, y: 0)
            }
        }
        let placed = frames.compactMap { $0 }
        let left = placed.map(\.x).min() ?? 0, top = placed.map(\.y).min() ?? 0
        return try GraphScene(
            nodes: zip(tree.nodes, placed).map { .init($0, origin: .init(x: $1.x - left, y: $1.y - top)) },
            edges: routes.enumerated().compactMap { index, route in
                route.map { tree.edge(to: index, sections: [$0.translated(x: -left, y: -top)]) }
            })
    }

    private func rightBranches(_ tree: OrderedTree) -> Set<Int> {
        // The height a branch needs, at least that of its stacked leaves.
        var extent = [Double](repeating: 0, count: tree.nodes.count)
        for index in tree.nodes.indices.reversed() {
            extent[index] = max(extent[index], tree.nodes[index].height + siblingGap)
            if tree.parent[index] >= 0 { extent[tree.parent[index]] += extent[index] }
        }
        var right = Set<Int>(), free: [Int] = []
        var difference = 0.0
        for branch in tree.children[0] {
            switch sides[tree.nodes[branch].id] {
            case .right:
                right.insert(branch)
                difference += extent[branch]
            case .left: difference -= extent[branch]
            case nil:
                free.append(branch)
                difference -= extent[branch]
            }
        }
        var best = (split: 0, difference: abs(difference))
        for (index, branch) in free.enumerated() {
            difference += 2 * extent[branch]
            if abs(difference) <= best.difference { best = (index + 1, abs(difference)) }
        }
        return right.union(free.prefix(best.split))
    }
}
