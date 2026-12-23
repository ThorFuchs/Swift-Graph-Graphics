// SPDX-License-Identifier: Apache-2.0

/// An ordered tree in levels: Reingold–Tilford contours in Buchheim's linear-time form,
/// with the measured extents of every node.
///
/// - Siblings keep their order, and nodes on one level are at least `siblingGap` apart
///   (`subtreeGap` for cousins).
/// - A level is as thick as its largest node. Levels are `levelGap` apart.
/// - A parent is centered over its first and last child.
/// - The result for reversed siblings is the exact mirror image: the layout averages the
///   left-to-right and the right-to-left pass. Order and gaps hold for the average because
///   they hold for both passes.
public struct TidyTreeLayout: GraphLayoutProvider {
    public let direction: GraphDirection
    public let siblingGap, subtreeGap, levelGap: Double
    public let connector: TreeConnector

    public init(direction: GraphDirection = .down, siblingGap: Double = 16, subtreeGap: Double = 28,
                levelGap: Double = 40, connector: TreeConnector = .curve) {
        self.direction = direction
        self.siblingGap = siblingGap
        self.subtreeGap = subtreeGap
        self.levelGap = levelGap
        self.connector = connector
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "tidy-tree", version: "1", options: "direction=\(direction.rawValue);siblingGap=\(siblingGap);"
            + "subtreeGap=\(subtreeGap);levelGap=\(levelGap);connector=\(connector.rawValue)")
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
        let forward = tidyPositions(tree, breadth: breadth, mirrored: false)
        let backward = tidyPositions(tree, breadth: breadth, mirrored: true)
        let cross = zip(forward, backward).map { ($0 - forward[0] - $1 + backward[0]) / 2 }

        var levels = [Double](repeating: 0, count: (tree.depth.max() ?? 0) + 1)
        for index in tree.nodes.indices { levels[tree.depth[index]] = max(levels[tree.depth[index]], thickness[index]) }
        var starts = [0.0]
        for level in levels { starts.append(starts[starts.count - 1] + level + levelGap) }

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
            let start = starts[tree.depth[index]]
            let node = tree.nodes[index]
            frames.append(.init(center: point(main: start + thickness[index] / 2, cross: cross[index]),
                                width: node.width, height: node.height))
            let parent = tree.parent[index]
            guard parent >= 0 else {
                routes.append(nil)
                continue
            }
            // Leave the parent straight up to the end of its level, so routes only bend inside the gap.
            let exit = starts[tree.depth[parent]] + thickness[parent]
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

    /// Centers along the sibling axis. `mirrored` packs from the last sibling to the first
    /// and returns positions that grow the other way.
    private func tidyPositions(_ tree: OrderedTree, breadth: [Double], mirrored: Bool) -> [Double] {
        let count = tree.nodes.count
        let children = mirrored ? tree.children.map { Array($0.reversed()) } : tree.children
        var number = [Int](repeating: 0, count: count)
        for list in children { for (position, child) in list.enumerated() { number[child] = position } }
        var position = [Double](repeating: 0, count: count), modifier = position, change = position, shift = position
        var thread = [Int](repeating: -1, count: count)
        var ancestor = Array(0..<count)

        func gap(_ a: Int, _ b: Int) -> Double {
            (breadth[a] + breadth[b]) / 2 + (tree.parent[a] == tree.parent[b] ? siblingGap : subtreeGap)
        }
        func nextLeft(_ v: Int) -> Int { children[v].first ?? thread[v] }
        func nextRight(_ v: Int) -> Int { children[v].last ?? thread[v] }

        /// Pushes the subtree of `v` away from its earlier siblings along their contours.
        func apportion(_ v: Int, after w: Int, siblings: [Int], defaultAncestor: Int) -> Int {
            var insideRight = v, outsideRight = v, insideLeft = w, outsideLeft = siblings[0]
            var sumInsideRight = modifier[v], sumOutsideRight = modifier[v]
            var sumInsideLeft = modifier[w], sumOutsideLeft = modifier[outsideLeft]
            while true {
                let left = nextRight(insideLeft), right = nextLeft(insideRight)
                guard left >= 0, right >= 0 else {
                    if left >= 0, nextRight(outsideRight) < 0 {
                        thread[outsideRight] = left
                        modifier[outsideRight] += sumInsideLeft - sumOutsideRight
                    }
                    if right >= 0, nextLeft(outsideLeft) < 0 {
                        thread[outsideLeft] = right
                        modifier[outsideLeft] += sumInsideRight - sumOutsideLeft
                        return v
                    }
                    return defaultAncestor
                }
                insideLeft = left
                insideRight = right
                outsideLeft = nextLeft(outsideLeft)
                outsideRight = nextRight(outsideRight)
                ancestor[outsideRight] = v
                let push = position[insideLeft] + sumInsideLeft - position[insideRight] - sumInsideRight + gap(insideLeft, insideRight)
                if push > 0 {
                    let candidate = ancestor[insideLeft]
                    let from = tree.parent[candidate] == tree.parent[v] ? candidate : defaultAncestor
                    // The siblings in between move by even shares when `executeShifts` runs.
                    let share = push / Double(number[v] - number[from])
                    change[v] -= share
                    shift[v] += push
                    change[from] += share
                    position[v] += push
                    modifier[v] += push
                    sumInsideRight += push
                    sumOutsideRight += push
                }
                sumInsideLeft += modifier[insideLeft]
                sumInsideRight += modifier[insideRight]
                sumOutsideLeft += modifier[outsideLeft]
                sumOutsideRight += modifier[outsideRight]
            }
        }

        var defaultAncestors = children.map { $0.first ?? -1 }
        for v in OrderedTree.postorder(children) {
            let own = children[v]
            var middle = 0.0
            if let first = own.first, let last = own.last {
                var moved = 0.0, rate = 0.0
                for child in own.reversed() {
                    position[child] += moved
                    modifier[child] += moved
                    rate += change[child]
                    moved += shift[child] + rate
                }
                middle = (position[first] + position[last]) / 2
            }
            let parent = tree.parent[v]
            guard parent >= 0, number[v] > 0 else {
                position[v] = middle
                continue
            }
            let siblings = children[parent], previous = siblings[number[v] - 1]
            position[v] = position[previous] + gap(previous, v)
            if !own.isEmpty { modifier[v] = position[v] - middle }
            defaultAncestors[parent] = apportion(v, after: previous, siblings: siblings, defaultAncestor: defaultAncestors[parent])
        }
        // Preorder: parents before children.
        var offset = [Double](repeating: 0, count: count)
        var result = offset
        for v in 0..<count {
            let parent = tree.parent[v]
            let inherited = parent >= 0 ? offset[parent] : 0
            result[v] = position[v] + inherited
            offset[v] = inherited + modifier[v]
        }
        return result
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
