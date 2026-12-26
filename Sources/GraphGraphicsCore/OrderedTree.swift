// SPDX-License-Identifier: Apache-2.0

public struct TreeItem: Hashable, Sendable, Codable {
    public let node: MeasuredNode
    public let parent: NodeID?
    /// How the line from the parent is drawn, or `nil` for the line of the style.
    public let line: GraphLine?

    public init(_ node: MeasuredNode, parent: NodeID? = nil, line: GraphLine? = nil) {
        self.node = node
        self.parent = parent
        self.line = line
    }
}

/// One root and an explicit sibling order, shared by every tree layout.
///
/// Built iteratively, so depth is bounded only by ``GraphLimits/nodes``. Item order defines
/// sibling order, and children may precede their parents.
struct OrderedTree {
    /// In preorder. Index 0 is the root.
    let nodes: [MeasuredNode]
    /// The parent of each node, -1 for the root.
    let parent: [Int]
    let children: [[Int]]
    let depth: [Int]
    /// How the line that leads to each node is drawn.
    let lines: [GraphLine?]

    init(_ items: [TreeItem]) throws {
        guard items.count <= GraphLimits.nodes else { throw GraphIssue.tooLarge }
        guard !items.isEmpty else { throw GraphIssue.emptyTree }
        var indices: [NodeID: Int] = [:]
        var root: Int?
        for (index, item) in items.enumerated() {
            if let first = indices.updateValue(index, forKey: item.node.id) {
                guard items[first].parent != item.parent else { throw GraphIssue.invalidID(item.node.id.rawValue) }
                throw GraphIssue.multipleParents(item.node.id)
            }
            if item.node.shape != .box { throw GraphIssue.unsupported(.nodeShapes, provider: "tree", element: .node(item.node.id)) }
            if item.node.caption != nil { throw GraphIssue.unsupported(.captions, provider: "tree", element: .node(item.node.id)) }
            if item.parent == nil {
                if let root { throw GraphIssue.multipleRoots(items[root].node.id, item.node.id) }
                root = index
            }
        }
        var itemChildren = [[Int]](repeating: [], count: items.count)
        for (index, item) in items.enumerated() {
            guard let id = item.parent else { continue }
            guard let parent = indices[id] else { throw GraphIssue.missingNode(id) }
            itemChildren[parent].append(index)
        }
        var nodes: [MeasuredNode] = [], parent: [Int] = [], children: [[Int]] = [], depth: [Int] = [], lines: [GraphLine?] = []
        var visited = [Bool](repeating: false, count: items.count)
        var pending: [(item: Int, parent: Int, depth: Int)] = root.map { [($0, -1, 0)] } ?? []
        while let next = pending.popLast() {
            let index = nodes.count
            visited[next.item] = true
            nodes.append(items[next.item].node)
            lines.append(items[next.item].line)
            parent.append(next.parent)
            depth.append(next.depth)
            children.append([])
            if next.parent >= 0 { children[next.parent].append(index) }
            for child in itemChildren[next.item].reversed() { pending.append((child, index, next.depth + 1)) }
        }
        // Every parent exists and is unique, so an unreachable node is on or below a cycle.
        if let lost = visited.firstIndex(of: false) { throw GraphIssue.cycle(items[lost].node.id) }
        self.nodes = nodes
        self.parent = parent
        self.children = children
        self.depth = depth
        self.lines = lines
    }

    private init(nodes: [MeasuredNode], parent: [Int], children: [[Int]], depth: [Int], lines: [GraphLine?]) {
        self.nodes = nodes
        self.parent = parent
        self.children = children
        self.depth = depth
        self.lines = lines
    }

    /// The root with only the given branches, and the index each node has in this tree.
    func keeping(branches: Set<Int>) -> (tree: OrderedTree, indices: [Int]) {
        var kept = [0]
        var renamed = [Int](repeating: -1, count: nodes.count)
        renamed[0] = 0
        for index in nodes.indices.dropFirst()
        where parent[index] == 0 ? branches.contains(index) : renamed[parent[index]] >= 0 {
            renamed[index] = kept.count
            kept.append(index)
        }
        let tree = OrderedTree(
            nodes: kept.map { nodes[$0] },
            parent: kept.map { parent[$0] < 0 ? -1 : renamed[parent[$0]] },
            children: kept.map { children[$0].map { renamed[$0] }.filter { $0 >= 0 } },
            depth: kept.map { depth[$0] },
            lines: kept.map { lines[$0] })
        return (tree, kept)
    }

    /// A node with everything below it, and the index each node has in this tree.
    func subtree(at root: Int) -> (tree: OrderedTree, indices: Range<Int>) {
        var end = root + 1
        while end < nodes.count, depth[end] > depth[root] { end += 1 }
        let range = root..<end
        let tree = OrderedTree(
            nodes: Array(nodes[range]), parent: range.map { $0 == root ? -1 : parent[$0] - root },
            children: range.map { children[$0].map { $0 - root } }, depth: range.map { depth[$0] - depth[root] }, lines: Array(lines[range]))
        return (tree, range)
    }

    /// Children before parents and siblings in order.
    static func postorder(_ children: [[Int]]) -> [Int] {
        var result: [Int] = []
        result.reserveCapacity(children.count)
        // Reversed preorder with mirrored siblings.
        var pending = [0]
        while let index = pending.popLast() {
            result.append(index)
            pending.append(contentsOf: children[index])
        }
        return result.reversed()
    }

    /// The scene ID of the connector that leads to a node.
    func edgeID(to child: Int) -> EdgeID { .init("parent/" + nodes[child].id.rawValue) }

    func edge(to child: Int, sections: [GraphSection]) -> GraphScene.Edge {
        .init(id: edgeID(to: child), source: .node(nodes[parent[child]].id), target: .node(nodes[child].id), sections: sections, line: lines[child])
    }

    static let capabilities: Set<GraphFeature> = [.measuredSizes, .direction]
}

/// Where a tree layout starts the children of a node.
public enum TreeLevels: String, Hashable, Sendable, Codable {
    /// All nodes of one depth share a line, so depth can be compared across the tree.
    case aligned
    /// Directly after their own parent, which saves space when nodes on one level differ in thickness.
    case compact
}

/// How a tree layout draws the way from a parent to a child.
public enum TreeConnector: String, Hashable, Sendable, Codable {
    /// Right-angled steps.
    case elbow
    /// An S-curve inside the gap between two levels.
    case curve
}
