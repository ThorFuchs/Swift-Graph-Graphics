// SPDX-License-Identifier: Apache-2.0

/// One part of a data record such as JSON or YAML: a value, an object or a list.
public struct DataPart: Hashable, Sendable, Codable {
    /// The row that shows the part, for example with `year: 2021` or `author` as its label.
    public let node: MeasuredNode
    /// The object or list around the part. `nil` only for the whole record.
    public let parent: NodeID?

    public init(_ node: MeasuredNode, parent: NodeID? = nil) {
        self.node = node
        self.parent = parent
    }
}

/// A data record: one card for each object or list, with a row for every field or entry.
///
/// A row that is an object or a list itself leads to the card with its content. An empty one stays a row.
/// Rows and cards keep the order of the input. Use ``GraphStyle/nodeAlignment`` with `leading`, so that keys start at one line.
public struct StructuredDataLayout: GraphLayoutProvider {
    public let cardGap, levelGap, padding: Double

    public init(cardGap: Double = 16, levelGap: Double = 44, padding: Double = 4) {
        self.cardGap = cardGap
        self.levelGap = levelGap
        self.padding = padding
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "structured-data", version: "1", options: "cardGap=\(cardGap);levelGap=\(levelGap);padding=\(padding)")
    }

    public var capabilities: Set<GraphFeature> { [.groups] }

    /// The card of an object or a list has the ID of its row.
    public func layout(_ input: [DataPart]) throws -> GraphScene {
        guard padding.isFinite, padding >= 0 else { throw GraphIssue.invalidGeometry }
        let tree = try OrderedTree(input.map { TreeItem($0.node, parent: $0.parent) })
        // The whole record stands alone at the start, then every part with content has a card.
        let owners = tree.nodes.indices.filter { !tree.children[$0].isEmpty }
        guard owners.count <= GraphLimits.groups else { throw GraphIssue.tooLarge }
        let cards = try owners.map { owner in
            try RowCard(id: .init(tree.nodes[owner].id.rawValue), rows: tree.children[owner].map { tree.nodes[$0] }, padding: padding)
        }
        let root = tree.nodes[0]
        func name(_ owner: Int) -> NodeID { .init("card " + tree.nodes[owner].id.rawValue) }
        let start = try MeasuredNode(id: .init("record"), label: "", width: root.width, height: root.height)
        let outline = try OrderedTree([TreeItem(start)] + zip(owners, cards).map { owner, card in
            // A card hangs from the card its row stands in.
            TreeItem(try .init(id: name(owner), label: "", width: card.width, height: card.height), parent: owner == 0 ? start.id : name(tree.parent[owner]))
        })
        let frames = try TidyTreeLayout(direction: .right, siblingGap: cardGap, subtreeGap: cardGap, levelGap: levelGap).place(outline).frames
        let places = Dictionary(uniqueKeysWithValues: zip(outline.nodes.map(\.id), frames))
        var nodes = [GraphScene.Node?](repeating: nil, count: tree.nodes.count), groups: [GraphScene.Group] = [], edges: [GraphScene.Edge] = []
        nodes[0] = .init(root, origin: .init(x: frames[0].x, y: frames[0].y))
        for (owner, card) in zip(owners, cards) {
            guard let frame = places[name(owner)] else { continue }
            let placed = card.placed(in: frame)
            groups.append(placed.group)
            for (index, row) in zip(tree.children[owner], placed.rows) { nodes[index] = row }
            // The owner's row lies in an earlier card.
            guard let row = nodes[owner]?.frame else { continue }
            let section = crossing(from: .init(x: row.maxX, y: row.center.y), to: .init(x: frame.x, y: frame.center.y),
                                   bendingFrom: frame.x - levelGap, to: frame.x, connector: .curve)
            edges.append(.init(id: .init("content/" + tree.nodes[owner].id.rawValue), source: .node(tree.nodes[owner].id), target: .group(card.id), sections: [section]))
        }
        return try GraphScene(nodes: nodes.compactMap { $0 }, groups: groups, edges: edges).movedToOrigin()
    }
}
