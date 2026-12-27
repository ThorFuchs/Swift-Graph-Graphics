// SPDX-License-Identifier: Apache-2.0

/// Tables with rows, and links from row to row: entities with their attributes, or data on its way through systems.
public struct TableGraph: Hashable, Sendable, Codable {
    public struct Table: Hashable, Sendable, Codable, Identifiable {
        public let id: GroupID
        public let title: MeasuredLabel?
        /// Top to bottom. Their IDs are unique in the whole graph, for example `order.customer`.
        public let rows: [MeasuredNode]
        /// See ``MeasuredGroup/color``.
        public let color: GraphColor?

        public init(id: GroupID, title: MeasuredLabel? = nil, rows: [MeasuredNode], color: GraphColor? = nil) {
            self.id = id
            self.title = title
            self.rows = rows
            self.color = color
        }
    }

    public struct Link: Hashable, Sendable, Codable, Identifiable {
        public let id: EdgeID
        /// A row, or a whole table.
        public let source, target: GraphEndpoint
        public let arrows: GraphArrows
        /// How many records take part, for relations between entities.
        public let sourceEnd, targetEnd: GraphEnd?
        public let label: MeasuredLabel?
        public let line: GraphLine?

        public init(id: EdgeID, source: GraphEndpoint, target: GraphEndpoint, arrows: GraphArrows = .none, sourceEnd: GraphEnd? = nil, targetEnd: GraphEnd? = nil,
                    label: MeasuredLabel? = nil, line: GraphLine? = nil) {
            self.id = id
            self.source = source
            self.target = target
            self.arrows = arrows
            self.sourceEnd = sourceEnd
            self.targetEnd = targetEnd
            self.label = label
            self.line = line
        }
    }

    public let tables: [Table]
    public let links: [Link]
    /// The tables of each column from left to right, or `nil` to let the links decide.
    public let columns: [[GroupID]]?

    public init(tables: [Table], links: [Link], columns: [[GroupID]]? = nil) {
        self.tables = tables
        self.links = links
        self.columns = columns
    }
}

/// Tables in columns, with lines that start and end at their rows.
///
/// - For an entity-relationship diagram, rows are attributes, and ``GraphEnd`` marks the ends of each relation.
/// - For data lineage, rows are columns of data sets, and arrows follow the data.
///
/// Links lead from left to right as far as possible. Lines that pass a column run between its tables. A link inside of
/// one column bows out to the right, or to the left where the right side of its rows is taken. Use ``GraphStyle/nodeAlignment`` with `leading`, so that the names of rows start at one line.
public struct TableGraphLayout: GraphLayoutProvider {
    public let columnGap, tableGap, padding: Double

    public init(columnGap: Double = 88, tableGap: Double = 28, padding: Double = 6) {
        self.columnGap = columnGap
        self.tableGap = tableGap
        self.padding = padding
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "table-graph", version: "1", options: "columnGap=\(columnGap);tableGap=\(tableGap);padding=\(padding)")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .groups, .groupLabels, .groupEndpoints, .edgeLabels, .parallelEdges, .selfLoops, .cycles] }

    public func layout(_ input: TableGraph) throws -> GraphScene {
        guard [columnGap, tableGap, padding].allSatisfy({ $0.isFinite && $0 >= 0 }), columnGap > 0 else { throw GraphIssue.invalidGeometry }
        var tables: [GroupID: Int] = [:], owner: [NodeID: Int] = [:]
        for (index, table) in input.tables.enumerated() {
            guard !table.id.rawValue.isEmpty, tables.updateValue(index, forKey: table.id) == nil else { throw GraphIssue.invalidID(table.id.rawValue) }
            guard !table.rows.isEmpty || table.title != nil, table.title?.isValid ?? true else { throw GraphIssue.invalidGeometry }
            for row in table.rows { guard owner.updateValue(index, forKey: row.id) == nil else { throw GraphIssue.invalidID(row.id.rawValue) } }
        }
        func table(_ endpoint: GraphEndpoint) throws -> Int {
            switch endpoint {
            case .group(let id):
                guard let index = tables[id] else { throw GraphIssue.missingGroup(id) }
                return index
            case .node(let id, let port):
                guard let index = owner[id] else { throw GraphIssue.missingNode(id) }
                if let port { throw GraphIssue.missingPort(port, node: id) }
                return index
            }
        }
        let ends = try input.links.map { (source: try table($0.source), target: try table($0.target)) }
        let columns = try self.columns(input, ends, tables)

        // Tables in one column are equally wide, so that lines meet straight borders.
        var cards = [RowCard?](repeating: nil, count: input.tables.count)
        for column in columns {
            let own = try column.map { try RowCard(id: input.tables[$0].id, title: input.tables[$0].title, rows: input.tables[$0].rows, padding: padding) }
            let width = own.map(\.width).max() ?? 0
            for index in column {
                cards[index] = try RowCard(id: input.tables[index].id, title: input.tables[index].title, rows: input.tables[index].rows, padding: padding, minimumWidth: width)
            }
        }
        let boxes = try zip(input.tables, cards).map { table, card in
            guard let card else { throw GraphIssue.invalidRank(.init(table.id.rawValue)) }
            return try MeasuredNode(id: .init(table.id.rawValue), label: "", width: card.width, height: card.height)
        }
        /// The middle of a row, from the middle of its table.
        var middles: [NodeID: Double] = [:], heights: [NodeID: Double] = [:]
        for (card, box) in zip(cards, boxes) {
            guard let card else { continue }
            for row in card.placed(in: .init(x: 0, y: -box.height / 2, width: box.width, height: box.height)).rows { (middles[row.id], heights[row.id]) = (row.frame.center.y, row.frame.height) }
        }
        // Links between the same two ends stand side by side, all inside of their rows.
        func height(_ endpoint: GraphEndpoint) -> Double {
            switch endpoint {
            case .node(let id, _): heights[id] ?? 0
            case .group(let id): tables[id].map { boxes[$0].height } ?? 0
            }
        }
        let shifts = zip(input.links, placesBeside(input.links.map { ($0.source, $0.target) })).map { link, place in
            place.count > 1 ? place.position * min(12, min(height(link.source), height(link.target)) * 0.6 / Double(place.count - 1)) : 0
        }
        /// Where a link meets its row, from the middle of the table.
        func offset(_ endpoint: GraphEndpoint, of link: Int) -> Double? { endpoint.nodeID.map { (middles[$0] ?? 0) + shifts[link] } }
        // Links inside of a column are drawn here afterwards.
        var column = [Int](repeating: 0, count: input.tables.count)
        for (number, members) in columns.enumerated() { for index in members { column[index] = number } }
        let across = input.links.indices.filter { column[ends[$0].source] != column[ends[$0].target] }
        let graph = try MeasuredGraph(direction: .right, nodes: boxes, edges: across.map { index in
            let link = input.links[index]
            return .init(id: link.id, source: .node(boxes[ends[index].source].id), target: .node(boxes[ends[index].target].id), arrows: link.arrows, label: link.label, line: link.line)
        })
        let placed = try RankedNetworkLayout(rankGap: columnGap, nodeGap: tableGap).layout(.init(graph, ranks: columns.map { $0.map { boxes[$0].id } })) { edge, node in
            let index = across[edge]
            return offset(node == boxes[ends[index].source].id ? input.links[index].source : input.links[index].target, of: index)
        }

        var nodes: [GraphScene.Node] = [], groups: [GraphScene.Group] = []
        for ((card, box), table) in zip(zip(cards, placed.nodes), input.tables) {
            guard let card else { continue }
            let content = card.placed(in: box.frame)
            nodes += content.rows
            groups.append(.init(id: content.group.id, frame: content.group.frame, label: content.group.label, color: table.color))
        }
        let routes = Dictionary(uniqueKeysWithValues: placed.edges.map { ($0.id, $0) })
        var taken = placed.edges.compactMap { $0.label?.frame } + placed.nodes.map(\.frame), bows = [Int](repeating: 0, count: 2 * columns.count)
        // The sides of rows where links to other columns already end.
        struct Place: Hashable { let end: GraphEndpoint, isRight: Bool }
        var used = Set<Place>()
        for index in across {
            let leadsRight = column[ends[index].source] < column[ends[index].target]
            used.formUnion([.init(end: input.links[index].source, isRight: leadsRight), .init(end: input.links[index].target, isRight: !leadsRight)])
        }
        let edges = input.links.enumerated().map { index, link in
            var sections = routes[link.id]?.sections ?? [], label = routes[link.id]?.label
            if routes[link.id] == nil {
                let a = placed.nodes[ends[index].source].frame, b = placed.nodes[ends[index].target].frame, number = column[ends[index].source]
                let free = [true, false].filter { side in [link.source, link.target].allSatisfy { !used.contains(.init(end: $0, isRight: side)) } }
                let isRight = free.first ?? true, sign = isRight ? 1.0 : -1.0
                var from = GraphPoint(x: isRight ? a.maxX : a.x, y: a.center.y + (offset(link.source, of: index) ?? shifts[index])), to = GraphPoint(x: isRight ? b.maxX : b.x, y: b.center.y + (offset(link.target, of: index) ?? shifts[index]))
                // A link from a row or a table to itself needs two places.
                if link.source == link.target { (from.y, to.y) = (from.y - 6, to.y + 6) }
                let bow = 2 * number + (isRight ? 1 : 0), out = from.x + sign * (40 + 10 * Double(bows[bow] % 4))
                bows[bow] += 1
                sections = [.init(start: from, segments: [.cubic(.init(x: out, y: from.y), .init(x: out, y: to.y), to: to)])]
                label = link.label.map { text in
                    let middle = GraphPoint(x: from.x * 0.25 + out * 0.75 + sign * (4 + text.width / 2), y: (from.y + to.y) / 2)
                    var frame = GraphRect(center: middle, width: text.width, height: text.height)
                    while taken.contains(where: { $0.intersects(frame) }) { frame.y += 4 }
                    taken.append(frame)
                    return .init(text.text, frame: frame)
                }
            }
            return GraphScene.Edge(id: link.id, source: link.source, target: link.target, arrows: link.arrows, sections: sections, label: label, line: link.line,
                                   sourceEnd: link.sourceEnd, targetEnd: link.targetEnd)
        }
        return try GraphScene(nodes: nodes, groups: groups, edges: edges, diagnostics: placed.diagnostics).movedToOrigin()
    }

    /// The given columns, or for each table the longest way of links that leads to it. Links that close a circle don't count.
    private func columns(_ input: TableGraph, _ ends: [(source: Int, target: Int)], _ tables: [GroupID: Int]) throws -> [[Int]] {
        if let given = input.columns {
            var seen = Set<Int>()
            let result = try given.filter { !$0.isEmpty }.map { column in
                try column.map { id in
                    guard let index = tables[id] else { throw GraphIssue.missingGroup(id) }
                    guard seen.insert(index).inserted else { throw GraphIssue.invalidRank(.init(id.rawValue)) }
                    return index
                }
            }
            if let lost = input.tables.indices.first(where: { !seen.contains($0) }) { throw GraphIssue.invalidRank(.init(input.tables[lost].id.rawValue)) }
            return result
        }
        let count = input.tables.count
        var next = [[Int]](repeating: [], count: count)
        for end in ends where end.source != end.target { next[end.source].append(end.target) }
        // Depth first, without recursion. A link back to an open table closes a circle.
        var state = [Int](repeating: 0, count: count), order: [Int] = [], forward = [[Int]](repeating: [], count: count)
        for start in 0..<count where state[start] == 0 {
            var stack = [(start, 0)]
            state[start] = 1
            while let (table, position) = stack.last {
                guard position < next[table].count else {
                    state[table] = 2
                    order.append(table)
                    stack.removeLast()
                    continue
                }
                stack[stack.count - 1].1 += 1
                let other = next[table][position]
                if state[other] == 1 { continue }
                forward[table].append(other)
                if state[other] == 0 {
                    state[other] = 1
                    stack.append((other, 0))
                }
            }
        }
        var level = [Int](repeating: 0, count: count), hasSource = [Bool](repeating: false, count: count)
        for table in order.reversed() {
            for other in forward[table] { (level[other], hasSource[other]) = (max(level[other], level[table] + 1), true) }
        }
        // A table that nothing leads to stands right before the first one it leads to.
        for table in 0..<count where !hasSource[table] { if let first = forward[table].map({ level[$0] }).min() { level[table] = first - 1 } }
        return (0...(level.max() ?? 0)).map { number in (0..<count).filter { level[$0] == number } }.filter { !$0.isEmpty }
    }
}
