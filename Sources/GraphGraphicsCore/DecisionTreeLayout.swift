// SPDX-License-Identifier: Apache-2.0

/// One point of a decision tree with the branch that leads to it.
public struct DecisionPoint: Hashable, Sendable, Codable {
    public enum Kind: String, Hashable, Sendable, Codable {
        /// Somebody chooses one of the branches: a square.
        case decision
        /// Chance picks a branch: a circle.
        case chance
        /// The end of a branch: a triangle.
        case result
    }

    /// The mark. Its shape follows from ``kind``. The caption stands below the mark, or beside it at a result.
    /// Give it a ``MeasuredNode/spokenName`` if the caption is only a number.
    public let node: MeasuredNode
    public let kind: Kind
    /// `nil` only for the first decision.
    public let parent: NodeID?
    /// What stands on the branch, such as `Sunny · 60 %`.
    public let branch: MeasuredLabel?
    /// How likely the branch is, from 0 to 1. Needed for every branch after a chance.
    public let probability: Double?
    /// What a result is worth, or what a branch costs on the way.
    public let value: Double?
    public let line: GraphLine?

    public init(_ node: MeasuredNode, kind: Kind, parent: NodeID? = nil, branch: MeasuredLabel? = nil, probability: Double? = nil, value: Double? = nil,
                line: GraphLine? = nil) {
        self.node = node
        self.kind = kind
        self.parent = parent
        self.branch = branch
        self.probability = probability
        self.value = value
        self.line = line
    }
}

/// The values of a decision tree, computed from its results back to the first decision.
///
/// Compute them before the layout: the caller writes the numbers into captions and draws the best branches with a thick line.
public struct DecisionValues: Hashable, Sendable {
    /// The expected value of every point, together with the values on its own branch.
    public let expected: [NodeID: Double]
    /// The branches that a decision should take, by the point they lead to. The first one wins a tie.
    public let best: Set<NodeID>

    /// - Parameter lowest: Whether the smallest value is the best one, as with costs.
    public init(_ points: [DecisionPoint], lowest: Bool = false) throws {
        let (tree, order) = try DecisionTreeLayout.tree(points)
        var expected = [Double](repeating: 0, count: order.count), best = Set<NodeID>()
        for index in order.indices.reversed() {
            let point = order[index], children = tree.children[index], own = point.value ?? 0
            guard own.isFinite else { throw GraphIssue.invalidGeometry }
            switch point.kind {
            case .result: expected[index] = own
            case .chance:
                let shares = children.map { order[$0].probability ?? -1 }
                guard shares.allSatisfy({ $0 >= 0 && $0 <= 1 }), abs(shares.reduce(0, +) - 1) < 1e-6 else { throw GraphIssue.invalidProbability(point.node.id) }
                expected[index] = own + zip(shares, children).reduce(0) { $0 + $1.0 * expected[$1.1] }
            case .decision:
                guard var chosen = children.first else { throw GraphIssue.misplaced(point.node.id) }
                for child in children where lowest ? expected[child] < expected[chosen] : expected[child] > expected[chosen] { chosen = child }
                best.insert(order[chosen].node.id)
                expected[index] = own + expected[chosen]
            }
        }
        self.expected = Dictionary(uniqueKeysWithValues: zip(order.map(\.node.id), expected))
        self.best = best
    }
}

/// A decision tree that grows to the right: squares for decisions, circles for chances and triangles for results.
///
/// Every branch ends in a level piece that carries its text. Siblings keep their order.
public struct DecisionTreeLayout: GraphLayoutProvider {
    /// Free height between two branches, and the width in which branches fan out.
    public let branchGap, fanWidth: Double

    public init(branchGap: Double = 14, fanWidth: Double = 36) {
        self.branchGap = branchGap
        self.fanWidth = fanWidth
    }

    public var identity: GraphLayoutIdentity { .init(name: "decision-tree", version: "1", options: "branchGap=\(branchGap);fanWidth=\(fanWidth)") }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .edgeLabels, .nodeShapes, .captions] }

    /// The tree and the points in its order. Results end a branch, the other kinds don't.
    static func tree(_ points: [DecisionPoint]) throws -> (tree: OrderedTree, points: [DecisionPoint]) {
        let byID = Dictionary(points.map { ($0.node.id, $0) }) { first, _ in first }
        let tree = try OrderedTree(points.map { .init(try .init(id: $0.node.id, label: "", width: $0.node.width, height: $0.node.height), parent: $0.parent, line: $0.line) })
        let order = tree.nodes.compactMap { byID[$0.id] }
        for (index, point) in order.enumerated() where (point.kind == .result) != tree.children[index].isEmpty { throw GraphIssue.misplaced(point.node.id) }
        return (tree, order)
    }

    public func layout(_ input: [DecisionPoint]) throws -> GraphScene {
        guard branchGap.isFinite, fanWidth.isFinite, branchGap >= 0, fanWidth > 0 else { throw GraphIssue.invalidGeometry }
        let (tree, points) = try Self.tree(input)
        let gap = GraphScene.Node.captionGap
        // The level piece of a branch is as long as the widest text on its level.
        var run = [Double](repeating: 0, count: (tree.depth.max() ?? 0) + 1)
        for (index, point) in points.enumerated() {
            guard point.branch?.isValid ?? true, point.line?.isValid ?? true else { throw GraphIssue.invalidGeometry }
            if index > 0 { run[tree.depth[index]] = max(run[tree.depth[index]], (point.branch?.width ?? 0) + 12) }
        }
        // Boxes that hold the text on the branch, the mark and its caption, with the branch in the middle.
        let boxes = try OrderedTree(points.enumerated().map { index, point in
            let node = point.node, caption = node.caption, ends = point.kind == .result
            let above = max(node.height / 2, (point.branch?.height ?? 0) + 3), below = node.height / 2 + (ends ? 0 : caption.map { $0.height + gap } ?? 0)
            let width = run[tree.depth[index]] + node.width + (ends ? caption.map { $0.width + 6 } ?? 0 : 0)
            return .init(try .init(id: node.id, label: "", width: width, height: 2 * max(above, below, (ends ? caption?.height ?? 0 : 0) / 2)), parent: point.parent)
        })
        let frames = try TidyTreeLayout(direction: .right, siblingGap: branchGap, subtreeGap: branchGap, levelGap: fanWidth).place(boxes).frames
        let nodes = try points.enumerated().map { index, point in
            let node = point.node, x = frames[index].x + run[tree.depth[index]], y = frames[index].center.y
            let shape: GraphNodeShape = switch point.kind {
            case .decision: .box
            case .chance: .circle
            case .result: .triangle
            }
            let shaped = try MeasuredNode(id: node.id, label: node.label, width: node.width, height: node.height, symbol: node.symbol, shape: shape,
                                          detailLines: node.detailLines, color: node.color, caption: node.caption, spokenName: node.spokenName)
            return GraphScene.Node(shaped, origin: .init(x: x, y: y - node.height / 2), captionCenter: point.kind == .result ? node.caption.map {
                .init(x: x + node.width + 6 + $0.width / 2, y: y)
            } : nil)
        }
        let edges = points.enumerated().dropFirst().map { index, point in
            let parent = nodes[tree.parent[index]], from = parent.frame, start = GraphPoint(x: frames[index].x, y: frames[index].center.y)
            // The fan starts at the mark, or behind a longer one on the same level.
            var section = [GraphPoint(x: from.maxX, y: from.center.y)]
            if start.x - fanWidth - from.maxX > 0.01 { section.append(.init(x: start.x - fanWidth, y: from.center.y)) }
            section += abs(start.y - from.center.y) > 1e-9 ? [start] : []
            section.append(.init(x: nodes[index].frame.x, y: start.y))
            return GraphScene.Edge(id: tree.edgeID(to: index), source: .node(parent.id), target: .node(point.node.id), sections: GraphSection(polyline: section).map { [$0] } ?? [],
                                   label: point.branch.map { .init($0, center: .init(x: start.x + 4 + $0.width / 2, y: start.y - 3 - $0.height / 2)) }, line: point.line)
        }
        return try GraphScene(nodes: nodes, edges: edges).movedToOrigin()
    }
}
