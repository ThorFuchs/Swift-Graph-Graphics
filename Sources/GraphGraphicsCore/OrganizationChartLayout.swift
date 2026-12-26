// SPDX-License-Identifier: Apache-2.0

/// A person or a unit of an organization.
public struct OrganizationItem: Hashable, Sendable, Codable {
    public let node: MeasuredNode
    /// `nil` only for the head of the organization.
    public let manager: NodeID?
    /// Stands beside the line below the manager, and not among the reports.
    public let isAssistant: Bool

    public init(_ node: MeasuredNode, manager: NodeID? = nil, isAssistant: Bool = false) {
        self.node = node
        self.manager = manager
        self.isAssistant = isAssistant
    }

    private enum Key: String, CodingKey { case node, manager, isAssistant }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        try self.init(values.decode(MeasuredNode.self, forKey: .node), manager: values.decodeIfPresent(NodeID.self, forKey: .manager),
                      isAssistant: values.decodeIfPresent(Bool.self, forKey: .isAssistant) ?? false)
    }
}

/// An organization with one line of management, and perhaps more reporting lines across it.
public struct OrganizationChart: Hashable, Sendable, Codable {
    public let items: [OrganizationItem]
    /// Lines from a second manager to a report, dashed unless the edge has a line of its own.
    public let secondLines: [MeasuredEdge]

    public init(_ items: [OrganizationItem], secondLines: [MeasuredEdge] = []) {
        self.items = items
        self.secondLines = secondLines
    }

    private enum Key: String, CodingKey { case items, secondLines }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        try self.init(values.decode([OrganizationItem].self, forKey: .items), secondLines: values.decodeIfPresent([MeasuredEdge].self, forKey: .secondLines) ?? [])
    }
}

/// An organization chart: every manager above their reports, with assistants beside the line in between.
///
/// Assistants alternate between left and right. With `stacksTeams`, reports without reports of their own stand
/// below each other instead of side by side when nobody in the team has reports, which keeps a broad organization
/// narrow. Second reporting lines run around the boxes and never change the places.
public struct OrganizationChartLayout: GraphLayoutProvider {
    public let siblingGap, levelGap, assistantGap: Double
    public let stacksTeams: Bool
    public let levels: TreeLevels

    public init(siblingGap: Double = 20, levelGap: Double = 40, assistantGap: Double = 14, stacksTeams: Bool = false, levels: TreeLevels = .aligned) {
        self.siblingGap = siblingGap
        self.levelGap = levelGap
        self.assistantGap = assistantGap
        self.stacksTeams = stacksTeams
        self.levels = levels
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "organization-chart", version: "1", options: "siblingGap=\(siblingGap);levelGap=\(levelGap);assistantGap=\(assistantGap);"
            + "stacksTeams=\(stacksTeams);levels=\(levels.rawValue)")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .edgeLabels] }

    /// A manager with everyone who stands around the line below: positions relative to the middle of the upper side.
    private struct Block {
        var half = 0.0, height = 0.0
        var members: [(node: Int, frame: GraphRect, route: [GraphPoint])] = []
    }

    public func layout(_ input: OrganizationChart) throws -> GraphScene {
        guard [siblingGap, levelGap, assistantGap].allSatisfy({ $0.isFinite && $0 >= 0 }), levelGap > 0, assistantGap > 0 else { throw GraphIssue.invalidGeometry }
        let assistants = Set(input.items.filter(\.isAssistant).map(\.node.id))
        // Assistants are read right after their manager.
        let items = input.items.filter(\.isAssistant) + input.items.filter { !$0.isAssistant }
        let tree = try OrderedTree(items.map { TreeItem($0.node, parent: $0.manager) })
        for index in tree.nodes.indices where assistants.contains(tree.nodes[index].id) {
            guard index > 0, tree.children[index].isEmpty else { throw GraphIssue.assistantWithReports(tree.nodes[index].id) }
        }
        let helpers = tree.children.map { $0.filter { assistants.contains(tree.nodes[$0].id) } }
        let reports = tree.children.map { $0.filter { !assistants.contains(tree.nodes[$0].id) } }
        // The head's own team stays side by side, or the chart would be a list.
        let stacks = tree.nodes.indices.map { index in
            stacksTeams && index > 0 && reports[index].count > 1 && reports[index].allSatisfy { tree.children[$0].isEmpty }
        }
        let blocks = tree.nodes.indices.map { block(for: $0, in: tree, helpers: helpers[$0], team: stacks[$0] ? reports[$0] : []) }

        var inside = Set<Int>()
        for block in blocks { for member in block.members { inside.insert(member.node) } }
        let outer = tree.nodes.indices.filter { !inside.contains($0) }
        let outline = try OrderedTree(outer.map { index in
            TreeItem(try .init(id: tree.nodes[index].id, label: "", width: 2 * blocks[index].half, height: blocks[index].height),
                     parent: index == 0 ? nil : tree.nodes[tree.parent[index]].id)
        })
        let placed = try TidyTreeLayout(siblingGap: siblingGap, subtreeGap: siblingGap * 1.4, levelGap: levelGap, levels: levels).place(outline)
        var frames = [GraphRect](repeating: placed.frames[0], count: tree.nodes.count), routes = [[GraphPoint]](repeating: [], count: tree.nodes.count)
        let indices = Dictionary(uniqueKeysWithValues: tree.nodes.enumerated().map { ($1.id, $0) })
        // A manager who almost stands above a report moves the last bit, so that the line has no tiny step.
        var centers = placed.frames.map(\.center.x)
        for position in outline.nodes.indices.reversed() {
            let near = outline.children[position].map { centers[$0] }.min { abs($0 - centers[position]) < abs($1 - centers[position]) }
            if let near, abs(near - centers[position]) < min(4, siblingGap / 4) { centers[position] = near }
        }
        for (position, node) in outline.nodes.enumerated() {
            guard let index = indices[node.id] else { continue }
            let frame = placed.frames[position], own = tree.nodes[index], top = GraphPoint(x: centers[position], y: frame.y)
            frames[index] = .init(x: top.x - own.width / 2, y: top.y, width: own.width, height: own.height)
            // The line leaves the manager and passes between the assistants.
            if position > 0 {
                let parent = frames[tree.parent[index]], turn = top.y - levelGap / 2
                routes[index] = [.init(x: parent.center.x, y: parent.maxY), .init(x: parent.center.x, y: turn), .init(x: top.x, y: turn), top]
            }
            for member in blocks[index].members {
                frames[member.node] = member.frame.translated(x: top.x, y: top.y)
                routes[member.node] = member.route.map { .init(x: $0.x + top.x, y: $0.y + top.y) }
            }
        }
        let nodes = zip(tree.nodes, frames).map { GraphScene.Node($0, origin: .init(x: $1.x, y: $1.y)) }
        let lines = tree.nodes.indices.dropFirst().map { index -> GraphScene.Edge in
            // Straight pieces that go on in the same direction are one.
            var points: [GraphPoint] = []
            for point in routes[index] {
                if points.count > 1 {
                    let a = points[points.count - 2], b = points[points.count - 1]
                    if abs((b.x - a.x) * (point.y - b.y) - (b.y - a.y) * (point.x - b.x)) < 1e-6 { points.removeLast() }
                }
                points.append(point)
            }
            return tree.edge(to: index, sections: GraphSection(polyline: points).map { [$0] } ?? [])
        }
        let second = try MeasuredGraph(nodes: tree.nodes, edges: input.secondLines.map {
            .init(id: $0.id, source: $0.source, target: $0.target, arrows: $0.arrows, label: $0.label, isConstraint: $0.isConstraint, line: $0.line ?? .dashed)
        })
        for (feature, element) in second.requiredFeatures where [.ports, .constraints, .selfLoops].contains(feature) {
            throw GraphIssue.unsupported(feature, provider: identity.name, element: element)
        }
        let crossing = NetworkRouter(nodes: nodes).route(second.edges)
        return try GraphScene(nodes: nodes, edges: lines + crossing.edges, diagnostics: crossing.diagnostics).movedToOrigin()
    }

    private func block(for index: Int, in tree: OrderedTree, helpers: [Int], team: [Int]) -> Block {
        let node = tree.nodes[index]
        var block = Block(half: node.width / 2, height: node.height)
        for pair in stride(from: 0, to: helpers.count, by: 2) {
            let row = helpers[pair..<min(pair + 2, helpers.count)]
            let height = row.map { tree.nodes[$0].height }.max() ?? 0, middle = block.height + assistantGap + height / 2
            for (position, helper) in row.enumerated() {
                let box = tree.nodes[helper], left = position == 0, inner = left ? -assistantGap : assistantGap
                block.members.append((helper, .init(x: left ? inner - box.width : inner, y: middle - box.height / 2, width: box.width, height: box.height),
                                      [.init(x: 0, y: node.height), .init(x: 0, y: middle), .init(x: inner, y: middle)]))
                block.half = max(block.half, assistantGap + box.width)
            }
            block.height = middle + height / 2
        }
        guard !team.isEmpty else { return block }
        // The team hangs from a rail in the middle of the block, or at the left end of the manager without assistants.
        let rail = helpers.isEmpty ? -node.width / 2 + min(assistantGap, node.width / 2) : 0
        block.height += assistantGap * 0.6
        for member in team {
            let box = tree.nodes[member], x = rail + assistantGap
            block.height += assistantGap * 0.7
            let middle = block.height + box.height / 2
            block.members.append((member, .init(x: x, y: block.height, width: box.width, height: box.height),
                                  [.init(x: rail, y: node.height), .init(x: rail, y: middle), .init(x: x, y: middle)]))
            block.half = max(block.half, x + box.width)
            block.height += box.height
        }
        return block
    }
}
