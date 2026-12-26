// SPDX-License-Identifier: Apache-2.0

/// One match of a knock-out tournament: two sides, perhaps a winner, and the match the winner goes on to.
public struct TournamentMatch: Hashable, Sendable, Codable, Identifiable {
    public enum Side: String, Hashable, Sendable, Codable { case first, second }

    public let id: GroupID
    /// The name of the match, a date or a result.
    public let label: MeasuredLabel?
    /// Both sides have IDs of their own in every match. A side that isn't known yet is a node with a placeholder as its label.
    public let first, second: MeasuredNode
    /// `nil` as long as the match isn't decided.
    public let winner: Side?
    /// `nil` for the final.
    public let next: GroupID?
    /// The place of the winner in the next match, or `nil` for the first one that is free.
    public let nextSide: Side?

    public init(id: GroupID, label: MeasuredLabel? = nil, first: MeasuredNode, second: MeasuredNode, winner: Side? = nil, next: GroupID? = nil, nextSide: Side? = nil) {
        self.id = id
        self.label = label
        self.first = first
        self.second = second
        self.winner = winner
        self.next = next
        self.nextSide = nextSide
    }
}

/// A knock-out tournament: one column per round, and the final at the right end.
///
/// Every match is a group with its two sides as nodes. The way of a winner starts at its row and is
/// thicker than the way out of a match that isn't decided. Mark the winner itself in the node, with
/// ``GraphSymbol/trophy`` or in the label, because the winner of the final has no way out.
public struct TournamentBracketLayout: GraphLayoutProvider {
    public let matchGap, roundGap, padding: Double

    public init(matchGap: Double = 20, roundGap: Double = 48, padding: Double = 6) {
        self.matchGap = matchGap
        self.roundGap = roundGap
        self.padding = padding
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "tournament-bracket", version: "1", options: "matchGap=\(matchGap);roundGap=\(roundGap);padding=\(padding)")
    }

    public var capabilities: Set<GraphFeature> { [.groups, .groupLabels] }

    public func layout(_ input: [TournamentMatch]) throws -> GraphScene {
        guard padding.isFinite, padding >= 0 else { throw GraphIssue.invalidGeometry }
        guard input.count <= GraphLimits.groups else { throw GraphIssue.tooLarge }
        var indices: [GroupID: Int] = [:]
        for (index, match) in input.enumerated() {
            guard indices.updateValue(index, forKey: match.id) == nil else { throw GraphIssue.invalidID(match.id.rawValue) }
        }
        // The place that each winner takes in the next match.
        var taken: [Int: Set<TournamentMatch.Side>] = [:], places = [TournamentMatch.Side](repeating: .first, count: input.count)
        for chosen in [true, false] {
            for (index, match) in input.enumerated() where (match.nextSide != nil) == chosen {
                guard let next = match.next else { continue }
                guard let target = indices[next] else { throw GraphIssue.missingGroup(next) }
                let free = [TournamentMatch.Side.first, .second].first { taken[target]?.contains($0) != true }
                guard let place = match.nextSide ?? free, taken[target, default: []].insert(place).inserted else { throw GraphIssue.crowdedMatch(next) }
                places[index] = place
            }
        }
        let cards = try input.map { match in
            for node in [match.first, match.second] where node.shape != .box {
                throw GraphIssue.unsupported(.nodeShapes, provider: identity.name, element: .node(node.id))
            }
            return try RowCard(id: match.id, title: match.label, rows: [match.first, match.second], padding: padding)
        }
        // The final is the root, and the match that fills the upper place comes first.
        let order = input.indices.sorted { (places[$0] == .first ? 0 : 1, $0) < (places[$1] == .first ? 0 : 1, $1) }
        let tree = try OrderedTree(order.map { index in
            .init(try .init(id: .init(input[index].id.rawValue), label: "", width: cards[index].width, height: cards[index].height),
                  parent: input[index].next.map { .init($0.rawValue) })
        })
        let frames = try TidyTreeLayout(direction: .left, siblingGap: matchGap, subtreeGap: matchGap, levelGap: roundGap, connector: .elbow).place(tree).frames
        var frame = [GraphRect](repeating: frames[0], count: input.count)
        for (position, node) in tree.nodes.enumerated() { if let index = indices[.init(node.id.rawValue)] { frame[index] = frames[position] } }

        let placed = input.indices.map { cards[$0].placed(in: frame[$0]) }
        func row(_ match: Int, _ side: TournamentMatch.Side) -> GraphScene.Node { placed[match].rows[side == .first ? 0 : 1] }
        let edges = input.indices.compactMap { index -> GraphScene.Edge? in
            guard let next = input[index].next.flatMap({ indices[$0] }) else { return nil }
            let target = row(next, places[index]), from = input[index].winner.map { row(index, $0) }
            let start = GraphPoint(x: from?.frame.maxX ?? frame[index].maxX, y: from?.frame.center.y ?? frame[index].center.y)
            let section = crossing(from: start, to: .init(x: target.frame.x, y: target.frame.center.y),
                                   bendingFrom: frame[index].maxX, to: frame[index].maxX + roundGap, connector: .elbow)
            return .init(id: .init("next/" + input[index].id.rawValue), source: from.map { .node($0.id) } ?? .group(input[index].id), target: .node(target.id),
                         sections: [section], line: from == nil ? nil : GraphLine(width: 2))
        }
        // Rounds from the first to the final, each from top to bottom.
        let reading = input.indices.sorted { (frame[$0].maxX, frame[$0].y) < (frame[$1].maxX, frame[$1].y) }
        return try GraphScene(nodes: reading.flatMap { placed[$0].rows }, groups: reading.map { placed[$0].group }, edges: edges).movedToOrigin()
    }
}
