// SPDX-License-Identifier: Apache-2.0

/// An ordered tree with measured node sizes, packed along its contours in linear time.
///
/// The algorithm is Reingold and Tilford's in the form of van der Ploeg, "Drawing non-layered
/// tidy trees in linear time" (2014), which also covers nodes that don't share levels.
///
/// - Siblings keep their order, and nodes on one level are at least `siblingGap` apart
///   (`subtreeGap` for cousins).
/// - With ``TreeLevels/aligned``, a level is as thick as its largest node, and levels are
///   `levelGap` apart. With ``TreeLevels/compact``, children start `levelGap` after their own parent.
/// - A parent is centered over its first and last child.
/// - The result for reversed siblings is the exact mirror image: the layout averages the
///   left-to-right and the right-to-left pass. Order and gaps hold for the average because
///   they hold for both passes.
public struct TidyTreeLayout: GraphLayoutProvider {
    public let direction: GraphDirection
    public let siblingGap, subtreeGap, levelGap: Double
    public let levels: TreeLevels
    public let connector: TreeConnector

    public init(direction: GraphDirection = .down, siblingGap: Double = 16, subtreeGap: Double = 28,
                levelGap: Double = 40, levels: TreeLevels = .aligned, connector: TreeConnector = .curve) {
        self.direction = direction
        self.siblingGap = siblingGap
        self.subtreeGap = subtreeGap
        self.levelGap = levelGap
        self.levels = levels
        self.connector = connector
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "tidy-tree", version: "1", options: "direction=\(direction.rawValue);siblingGap=\(siblingGap);"
            + "subtreeGap=\(subtreeGap);levelGap=\(levelGap);levels=\(levels.rawValue);connector=\(connector.rawValue)")
    }

    public var capabilities: Set<GraphFeature> { OrderedTree.capabilities }

    public func layout(_ input: [TreeItem]) throws -> GraphScene {
        let tree = try OrderedTree(input)
        let placed = try place(tree)
        // The upper left of the drawing is the origin.
        let left = placed.frames.map(\.x).min() ?? 0, top = placed.frames.map(\.y).min() ?? 0
        return try GraphScene(
            nodes: zip(tree.nodes, placed.frames).map { .init($0, origin: .init(x: $1.x - left, y: $1.y - top)) },
            edges: placed.routes.enumerated().compactMap { index, route in
                route.map { tree.edge(to: index, sections: [$0.translated(x: -left, y: -top)]) }
            })
    }

    /// Frames and incoming routes per node, with the center of the root's leading side at (0, 0).
    func place(_ tree: OrderedTree) throws -> (frames: [GraphRect], routes: [GraphSection?]) {
        guard [siblingGap, subtreeGap, levelGap].allSatisfy({ $0.isFinite && $0 >= 0 }), levelGap > 0 else {
            throw GraphIssue.invalidGeometry
        }
        let vertical = direction == .down || direction == .up
        let breadth = tree.nodes.map { vertical ? $0.width : $0.height }
        let thickness = tree.nodes.map { vertical ? $0.height : $0.width }
        // Where each node starts, and where its children may start.
        var starts = [Double](repeating: 0, count: tree.nodes.count), ends = starts
        switch levels {
        case .aligned:
            var levels = [Double](repeating: 0, count: (tree.depth.max() ?? 0) + 1)
            for index in tree.nodes.indices { levels[tree.depth[index]] = max(levels[tree.depth[index]], thickness[index]) }
            var levelStarts = [0.0]
            for level in levels { levelStarts.append(levelStarts[levelStarts.count - 1] + level + levelGap) }
            for index in tree.nodes.indices {
                starts[index] = levelStarts[tree.depth[index]]
                ends[index] = levelStarts[tree.depth[index] + 1]
            }
        case .compact:
            for index in tree.nodes.indices {
                if tree.parent[index] >= 0 { starts[index] = ends[tree.parent[index]] }
                ends[index] = starts[index] + thickness[index] + levelGap
            }
        }
        let forward = tidyPositions(tree, breadth: breadth, ends: ends, mirrored: false)
        let backward = tidyPositions(tree, breadth: breadth, ends: ends, mirrored: true)
        let cross = zip(forward, backward).map { ($0 - forward[0] - $1 + backward[0]) / 2 }

        // `main` grows away from the root and `cross` along the siblings.
        func point(main: Double, cross: Double) -> GraphPoint {
            switch direction {
            case .down: .init(x: cross, y: main)
            case .up: .init(x: cross, y: -main)
            case .right: .init(x: main, y: cross)
            case .left: .init(x: -main, y: cross)
            }
        }
        var frames: [GraphRect] = []
        var routes: [GraphSection?] = []
        for index in tree.nodes.indices {
            let start = starts[index]
            let node = tree.nodes[index]
            frames.append(.init(center: point(main: start + thickness[index] / 2, cross: cross[index]),
                                width: node.width, height: node.height))
            let parent = tree.parent[index]
            guard parent >= 0 else {
                routes.append(nil)
                continue
            }
            // Leave the parent straight up to the end of its level, so routes only bend inside the gap.
            // The contours keep that gap free below every node.
            let exit = starts[parent] + thickness[parent]
            let bend = start - levelGap, middle = start - levelGap / 2
            let from = cross[parent], to = cross[index]
            var segments: [GraphSegment] = []
            if bend > exit { segments.append(.line(to: point(main: bend, cross: from))) }
            if from == to {
                segments.append(.line(to: point(main: start, cross: to)))
            } else if connector == .curve {
                segments.append(.cubic(point(main: middle, cross: from), point(main: middle, cross: to), to: point(main: start, cross: to)))
            } else {
                segments += [.line(to: point(main: middle, cross: from)), .line(to: point(main: middle, cross: to)),
                             .line(to: point(main: start, cross: to))]
            }
            routes.append(.init(start: point(main: exit, cross: from), segments: segments))
        }
        return (frames, routes)
    }

    /// Centers along the sibling axis. `ends` tells how far each node, with the gap behind it,
    /// blocks the way for its neighbors. `mirrored` packs from the last sibling to the first and
    /// returns positions that grow the other way.
    private func tidyPositions(_ tree: OrderedTree, breadth: [Double], ends: [Double], mirrored: Bool) -> [Double] {
        let count = tree.nodes.count
        let children = mirrored ? tree.children.map { Array($0.reversed()) } : tree.children
        /// A node lies at its position plus the modifiers from itself up to the root.
        var position = [Double](repeating: 0, count: count), modifier = position
        /// Where a contour goes on after its last node.
        var leftThread = [Int](repeating: -1, count: count), rightThread = leftThread
        /// The last node of each subtree's contours, and the sum of modifiers on the way to it.
        var leftEnd = Array(0..<count), rightEnd = leftEnd
        var leftSum = position, rightSum = position
        /// Per sibling, the change of the shift and of its growth from one sibling to the next.
        var shift = position, change = position

        func gap(_ a: Int, _ b: Int) -> Double {
            (breadth[a] + breadth[b]) / 2 + (tree.parent[a] == tree.parent[b] ? siblingGap : subtreeGap)
        }

        /// Moves the subtree of `siblings[number]` next to its earlier siblings. `reach` lists the
        /// earlier siblings that are visible from there, each with the end of its right contour.
        func separate(_ number: Int, of siblings: [Int], reach: [(end: Double, sibling: Int)]) {
            let own = siblings[number], previous = siblings[number - 1]
            var left = previous, right = own
            var sumLeft = modifier[previous], sumRight = modifier[own]
            var visible = reach.count - 1
            while left >= 0, right >= 0 {
                while ends[left] > reach[visible].end { visible -= 1 }
                let push = sumLeft + position[left] - sumRight - position[right] + gap(left, right)
                // The first step puts the two siblings side by side, which can also pull.
                if push > 0 || left == previous && right == own {
                    sumRight += push
                    modifier[own] += push
                    leftSum[own] += push
                    rightSum[own] += push
                    let from = reach[visible].sibling
                    if from < number - 1 {
                        // The siblings in between move by even shares.
                        let share = push / Double(number - from)
                        shift[siblings[from + 1]] += share
                        shift[own] -= share
                        change[own] -= push - share
                    }
                }
                let leftEnds = ends[left], rightEnds = ends[right]
                if leftEnds <= rightEnds {
                    left = children[left].last ?? rightThread[left]
                    if left >= 0 { sumLeft += modifier[left] }
                }
                if rightEnds <= leftEnds {
                    right = children[right].first ?? leftThread[right]
                    if right >= 0 { sumRight += modifier[right] }
                }
            }
            // The longer contour continues the shorter one.
            let first = siblings[0]
            if right >= 0 {
                let end = leftEnd[first], move = sumRight - modifier[right] - leftSum[first]
                leftThread[end] = right
                modifier[end] += move
                position[end] -= move
                leftEnd[first] = leftEnd[own]
                leftSum[first] = leftSum[own]
            } else if left >= 0 {
                let end = rightEnd[own], move = sumLeft - modifier[left] - rightSum[own]
                rightThread[end] = left
                modifier[end] += move
                position[end] -= move
                rightEnd[own] = rightEnd[previous]
                rightSum[own] = rightSum[previous]
            }
        }

        for parent in OrderedTree.postorder(children) {
            let siblings = children[parent]
            guard let first = siblings.first, let last = siblings.last else { continue }
            var reach = [(end: ends[rightEnd[first]], sibling: 0)]
            for number in siblings.indices.dropFirst() {
                let end = ends[rightEnd[siblings[number]]]
                separate(number, of: siblings, reach: reach)
                while let hidden = reach.last, hidden.end <= end { reach.removeLast() }
                reach.append((end, number))
            }
            position[parent] = (position[first] + modifier[first] + position[last] + modifier[last]) / 2
            leftEnd[parent] = leftEnd[first]
            leftSum[parent] = leftSum[first]
            rightEnd[parent] = rightEnd[last]
            rightSum[parent] = rightSum[last]
        }
        // Preorder: parents before children.
        var offset = modifier
        for parent in 0..<count {
            var moved = 0.0, total = 0.0
            for child in children[parent] {
                moved += shift[child]
                total += moved + change[child]
                offset[child] = offset[parent] + modifier[child] + total
            }
        }
        return zip(position, offset).map { $0 + $1 }
    }
}

extension GraphSection {
    func translated(x: Double, y: Double) -> GraphSection {
        func move(_ p: GraphPoint) -> GraphPoint { .init(x: p.x + x, y: p.y + y) }
        return .init(
            start: move(start),
            segments: segments.map {
                switch $0 {
                case .line(let end): .line(to: move(end))
                case .cubic(let a, let b, let end): .cubic(move(a), move(b), to: move(end))
                }
            },
            startTip: startTip.map(move), endTip: endTip.map(move))
    }
}
