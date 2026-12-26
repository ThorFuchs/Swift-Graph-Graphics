// SPDX-License-Identifier: Apache-2.0

/// A network whose nodes stand on given ranks, first rank first.
public struct RankedGraph: Hashable, Sendable, Codable {
    public let graph: MeasuredGraph
    /// Every node exactly once. The order inside a rank is a wish, see ``RankedNetworkLayout/Order``.
    public let ranks: [[NodeID]]

    public init(_ graph: MeasuredGraph, ranks: [[NodeID]]) {
        self.graph = graph
        self.ranks = ranks
    }
}

/// Places nodes on the ranks the caller gives, lined up on their centers.
///
/// Ranks follow the graph's direction. No rank is guessed: a node without one is an error. Edges
/// that pass ranks run between the nodes there, so they cross no box. Edges inside a rank bow
/// around their neighbors.
///
/// Crossings are reduced with weighted medians after Gansner et al., "A Technique for Drawing
/// Directed Graphs" (1993). Positions minimize the squared lengths across the ranks and keep the
/// gaps exactly.
public struct RankedNetworkLayout: GraphLayoutProvider {
    public enum Order: String, Hashable, Sendable, Codable {
        /// Nodes change places inside their rank where that saves crossings.
        case fewerCrossings
        /// The order of the input.
        case input
    }

    /// How an edge between two neighboring ranks is drawn.
    public enum Line: String, Hashable, Sendable, Codable {
        /// An S-curve that leaves and enters at right angles to the ranks.
        case curved
        /// Straight from center to center, as layers of a neural network are drawn. An edge that would touch another node stays curved.
        case straight
    }

    public let rankGap, nodeGap: Double
    public let order: Order
    public let line: Line

    public init(rankGap: Double = 52, nodeGap: Double = 24, order: Order = .fewerCrossings, line: Line = .curved) {
        self.line = line
        self.rankGap = rankGap
        self.nodeGap = nodeGap
        self.order = order
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "ranked-network", version: "1", options: "rankGap=\(rankGap);nodeGap=\(nodeGap);order=\(order.rawValue)" + (line == .curved ? "" : ";line=\(line.rawValue)"))
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .edgeLabels, .parallelEdges, .selfLoops, .cycles, .direction, .nodeShapes] }

    /// A node, or a place where a long edge passes a rank.
    private struct Slot {
        var node: Int?
        var breadth: Double
        /// Slots on the rank before and after.
        var before: [Int] = [], after: [Int] = []
    }

    public func layout(_ input: RankedGraph) throws -> GraphScene { try layout(input) { _, _ in nil } }

    /// - Parameter port: Where an edge meets one of its nodes, from the middle of the side, or `nil` to share the side with the other edges.
    func layout(_ input: RankedGraph, port: (_ edge: Int, _ node: NodeID) -> Double?) throws -> GraphScene {
        let graph = input.graph
        guard rankGap.isFinite, nodeGap.isFinite, rankGap > 0, nodeGap >= 0 else { throw GraphIssue.invalidGeometry }
        for feature in GraphFeature.allCases where !capabilities.contains(feature) {
            if let element = graph.requiredFeatures[feature] { throw GraphIssue.unsupported(feature, provider: identity.name, element: element) }
        }
        try graph.requireNetworkSize()
        let indices = Dictionary(uniqueKeysWithValues: graph.nodes.enumerated().map { ($1.id, $0) })
        var rank = [Int](repeating: -1, count: graph.nodes.count)
        let given = input.ranks.filter { !$0.isEmpty }
        var layers: [[Int]] = []
        var slots: [Slot] = []
        let vertical = graph.direction == .down || graph.direction == .up
        for (position, ids) in given.enumerated() {
            layers.append([])
            for id in ids {
                guard let index = indices[id] else { throw GraphIssue.missingNode(id) }
                guard rank[index] < 0 else { throw GraphIssue.invalidRank(id) }
                rank[index] = position
                layers[position].append(slots.count)
                slots.append(.init(node: index, breadth: vertical ? graph.nodes[index].width : graph.nodes[index].height))
            }
        }
        if let lost = rank.firstIndex(of: -1) { throw GraphIssue.invalidRank(graph.nodes[lost].id) }
        guard !layers.isEmpty else { return try GraphScene(nodes: [], edges: []) }
        var slotOf = [Int](repeating: 0, count: graph.nodes.count)
        for (index, slot) in slots.enumerated() { if let node = slot.node { slotOf[node] = index } }

        // The slots of every edge between ranks, from the earlier rank to the later one.
        var paths = [[Int]](repeating: [], count: graph.edges.count)
        for (index, edge) in graph.edges.enumerated() {
            guard let a = edge.source.nodeID.flatMap({ indices[$0] }), let b = edge.target.nodeID.flatMap({ indices[$0] }), rank[a] != rank[b] else { continue }
            let (first, last) = rank[a] < rank[b] ? (a, b) : (b, a)
            var path = [slotOf[first]]
            for passed in (rank[first] + 1)..<max(rank[last], rank[first] + 1) where passed < rank[last] {
                layers[passed].append(slots.count)
                path.append(slots.count)
                slots.append(.init(node: nil, breadth: 6))
                guard slots.count <= GraphLimits.nodes * 4 else { throw GraphIssue.tooLarge }
            }
            path.append(slotOf[last])
            for (p, q) in zip(path, path.dropFirst()) {
                slots[p].after.append(q)
                slots[q].before.append(p)
            }
            paths[index] = path
        }
        arrange(&layers, slots)
        let cross = positions(layers, slots)

        // Ranks are as thick as their largest node. Labels fit into the gaps.
        let thickness = layers.map { layer in
            layer.compactMap { slots[$0].node }.map { vertical ? graph.nodes[$0].height : graph.nodes[$0].width }.max() ?? 0
        }
        var gaps = [Double](repeating: rankGap, count: max(layers.count - 1, 0))
        for (index, edge) in graph.edges.enumerated() where !paths[index].isEmpty {
            guard let label = edge.label, let a = edge.source.nodeID.flatMap({ indices[$0] }), let b = edge.target.nodeID.flatMap({ indices[$0] }) else { continue }
            let gap = (rank[a] + rank[b] - 1) / 2
            gaps[gap] = max(gaps[gap], (vertical ? label.height : label.width) + 32)
        }
        var starts = [0.0]
        for index in gaps.indices { starts.append(starts[index] + thickness[index] + gaps[index]) }

        let flip = graph.direction == .up || graph.direction == .left
        func point(_ main: Double, _ across: Double) -> GraphPoint {
            let main = flip ? -main : main
            return vertical ? .init(x: across, y: main) : .init(x: main, y: across)
        }
        let nodes = graph.nodes.indices.map { index in
            let node = graph.nodes[index], frame = GraphRect(center: point(starts[rank[index]] + thickness[rank[index]] / 2, cross[slotOf[index]]), width: node.width, height: node.height)
            return GraphScene.Node(node, origin: .init(x: frame.x, y: frame.y))
        }

        // Edges between ranks take turns along the side of a box, ordered by where they go.
        var ends: [[(edge: Int, toward: Double)]] = .init(repeating: [], count: graph.nodes.count * 2)
        for (index, path) in paths.enumerated() where path.count > 1 {
            if let node = slots[path[0]].node { ends[node * 2 + 1].append((index, cross[path[1]])) }
            if let node = slots[path[path.count - 1]].node { ends[node * 2].append((index, cross[path[path.count - 2]])) }
        }
        var attach: [Int: Double] = [:]
        for (key, list) in ends.enumerated() where !list.isEmpty {
            let slot = slotOf[key / 2]
            let step = list.count > 1 ? min(14, slots[slot].breadth * 0.7 / Double(list.count - 1)) : 0
            for (position, end) in list.sorted(by: { ($0.toward, $0.edge) < ($1.toward, $1.edge) }).enumerated() {
                attach[end.edge * 2 + key % 2] = cross[slot] + (Double(position) - Double(list.count - 1) / 2) * step
            }
        }

        for (index, path) in paths.enumerated() where path.count > 1 {
            for (slot, side) in [(path[0], 1), (path[path.count - 1], 0)] {
                guard let node = slots[slot].node, let offset = port(index, graph.nodes[node].id) else { continue }
                attach[index * 2 + side] = cross[slot] + offset
            }
        }

        let router = NetworkRouter(nodes: nodes)
        var ranked: [Int: GraphSection] = [:], drawn = Set<[Int]>()
        for (index, path) in paths.enumerated() where path.count > 1 {
            guard let first = slots[path[0]].node, let last = slots[path[path.count - 1]].node else { continue }
            if line == .straight, path.count == 2, drawn.insert(path).inserted, let section = router.straight(from: graph.nodes[first].id, to: graph.nodes[last].id) {
                ranked[index] = graph.edges[index].source.nodeID == graph.nodes[first].id ? section : section.reversed()
                continue
            }
            func depth(_ node: Int) -> Double { vertical ? graph.nodes[node].height : graph.nodes[node].width }
            /// Where a line meets the outline of a node, on the side toward the later or the earlier ranks.
            func border(_ node: Int, _ across: Double, later: Bool) -> Double {
                let main = starts[rank[node]] + (thickness[rank[node]] + (later ? depth(node) : -depth(node))) / 2
                guard graph.nodes[node].shape != .box else { return main }
                let side: GraphSide = vertical ? (later != flip ? .bottom : .top) : (later != flip ? .right : .left)
                let place = nodes[node].outline.border(behind: point(main, across), side: side), value = vertical ? place.y : place.x
                return flip ? -value : value
            }
            /// A short straight piece before or after the curve becomes part of it, so that an arrowhead has room.
            func joins(_ node: Int, _ length: Double) -> Bool { graph.nodes[node].shape != .box && length < 24 }
            let from = rank[first]
            var across = attach[index * 2 + 1] ?? cross[path[0]]
            let leaves = border(first, across, later: true)
            let start = point(leaves, across)
            var segments: [GraphSegment] = []
            for step in 1..<path.count {
                let level = from + step
                var top = starts[level - 1] + thickness[level - 1], bottom = starts[level]
                let next = step == path.count - 1 ? attach[index * 2] ?? cross[path[step]] : cross[path[step]]
                let end = step == path.count - 1 ? border(last, next, later: false) : bottom + thickness[level]
                // The first gap starts at the node's border, which may lie inside a thicker rank.
                let begin = segments.isEmpty ? leaves : top
                let middle = (top + bottom) / 2
                if step == 1, joins(first, top - begin) { top = begin }
                if step == path.count - 1, joins(last, end - bottom) { bottom = end }
                if top - begin > 0.01 { segments.append(.line(to: point(top, across))) }
                if abs(next - across) < 0.01 {
                    segments.append(.line(to: point(end, next)))
                } else {
                    segments.append(.cubic(point(middle, across), point(middle, next), to: point(bottom, next)))
                    if end - bottom > 0.01 { segments.append(.line(to: point(end, next))) }
                }
                across = next
            }
            let section = GraphSection(start: start, segments: segments)
            let forward = graph.edges[index].source.nodeID == graph.nodes[first].id
            ranked[index] = forward ? section : section.reversed()
        }
        let routed = router.route(graph.edges, prepared: ranked)
        return try GraphScene(nodes: nodes, edges: routed.edges, diagnostics: routed.diagnostics).movedToOrigin()
    }

    // MARK: Order

    private func arrange(_ layers: inout [[Int]], _ slots: [Slot]) {
        guard layers.count > 1 else { return }
        var place = [Double](repeating: 0, count: slots.count)
        func number(_ layer: [Int]) { for (index, slot) in layer.enumerated() { place[slot] = Double(index) } }
        layers.forEach(number)
        func median(_ others: [Int]) -> Double? {
            guard !others.isEmpty else { return nil }
            let values = others.map { place[$0] }.sorted(), middle = values.count / 2
            return values.count % 2 == 1 ? values[middle] : (values[middle - 1] + values[middle]) / 2
        }
        func crossings() -> Int { zip(layers, layers.dropFirst()).reduce(0) { $0 + Self.crossings($1.0, slots, place) } }
        // With the input's order, only the places where long edges pass may move.
        var best = layers, fewest = Int.max
        for round in 0..<24 {
            let down = round % 2 == 0
            for level in down ? Array(1..<layers.count) : Array((0..<(layers.count - 1)).reversed()) {
                let key = Dictionary(uniqueKeysWithValues: layers[level].map { ($0, median(down ? slots[$0].before : slots[$0].after) ?? place[$0]) })
                let old = layers[level]
                if order == .fewerCrossings {
                    layers[level] = old.enumerated().sorted { (key[$0.element] ?? 0, $0.offset) < (key[$1.element] ?? 0, $1.offset) }.map(\.element)
                } else {
                    var result = old.filter { slots[$0].node != nil }
                    for slot in old where slots[slot].node == nil {
                        let position = result.firstIndex { (key[$0] ?? 0) > (key[slot] ?? 0) } ?? result.count
                        result.insert(slot, at: position)
                    }
                    layers[level] = result
                }
                number(layers[level])
            }
            if order == .fewerCrossings { swapNeighbors(&layers, slots, &place) }
            let count = crossings()
            if count < fewest { (fewest, best) = (count, layers) }
            if count == 0 { break }
        }
        layers = best
    }

    /// Swaps neighbors on a rank as long as that saves crossings.
    private func swapNeighbors(_ layers: inout [[Int]], _ slots: [Slot], _ place: inout [Double]) {
        func crossed(_ a: Int, _ b: Int) -> Int {
            var sum = 0
            for (left, right) in [(slots[a].before, slots[b].before), (slots[a].after, slots[b].after)] {
                for p in left { for q in right where place[p] > place[q] { sum += 1 } }
            }
            return sum
        }
        for level in layers.indices {
            for _ in 0..<4 {
                var changed = false
                for index in layers[level].indices.dropFirst() {
                    let a = layers[level][index - 1], b = layers[level][index]
                    guard slots[a].before.count * slots[b].before.count + slots[a].after.count * slots[b].after.count < 10_000, crossed(a, b) > crossed(b, a) else { continue }
                    layers[level].swapAt(index - 1, index)
                    (place[a], place[b]) = (place[b], place[a])
                    changed = true
                }
                if !changed { break }
            }
        }
    }

    /// Crossings between a rank and the next one, counted as inversions.
    private static func crossings(_ layer: [Int], _ slots: [Slot], _ place: [Double]) -> Int {
        let ends = layer.flatMap { slots[$0].after.map { Int(place[$0]) }.sorted() }
        var tree = [Int](repeating: 0, count: (ends.max() ?? 0) + 2), result = 0
        for (count, end) in ends.enumerated() {
            var index = end + 1, notAfter = 0
            while index > 0 { (notAfter, index) = (notAfter + tree[index], index & (index - 1)) }
            result += count - notAfter
            index = end + 1
            while index < tree.count { (tree[index], index) = (tree[index] + 1, index + (index & -index)) }
        }
        return result
    }

    // MARK: Positions

    /// Centers across the ranks. Every pass moves one rank to the best places its neighbors ask for.
    private func positions(_ layers: [[Int]], _ slots: [Slot]) -> [Double] {
        var cross = [Double](repeating: 0, count: slots.count)
        func gap(_ a: Int, _ b: Int) -> Double {
            let free = slots[a].node == nil && slots[b].node == nil ? min(nodeGap, 8) : slots[a].node == nil || slots[b].node == nil ? max(nodeGap / 2, 8) : nodeGap
            return (slots[a].breadth + slots[b].breadth) / 2 + free
        }
        for layer in layers {
            var next = 0.0
            for (index, slot) in layer.enumerated() {
                if index > 0 { next += gap(layer[index - 1], slot) }
                cross[slot] = next
            }
            for slot in layer { cross[slot] -= next / 2 }
        }
        func settle(_ layer: [Int], _ wish: (Int) -> (Double, Double)?) {
            // Least squares under fixed gaps is an isotonic regression, solved by pooling neighbors.
            var pools: [(sum: Double, weight: Double, count: Int)] = [], offset = 0.0, offsets: [Double] = []
            for (index, slot) in layer.enumerated() {
                if index > 0 { offset += gap(layer[index - 1], slot) }
                offsets.append(offset)
                let (value, weight) = wish(slot) ?? (cross[slot], 0.01)
                pools.append(((value - offset) * weight, weight, 1))
                while pools.count > 1, pools[pools.count - 2].sum / pools[pools.count - 2].weight >= pools[pools.count - 1].sum / pools[pools.count - 1].weight {
                    let last = pools.removeLast()
                    pools[pools.count - 1].sum += last.sum
                    pools[pools.count - 1].weight += last.weight
                    pools[pools.count - 1].count += last.count
                }
            }
            var index = 0
            for pool in pools { for _ in 0..<pool.count { (cross[layer[index]], index) = (pool.sum / pool.weight + offsets[index], index + 1) } }
        }
        /// Straight long edges matter more than short ones.
        func weight(_ a: Int, _ b: Int) -> Double { slots[a].node == nil && slots[b].node == nil ? 8 : slots[a].node == nil || slots[b].node == nil ? 2 : 1 }
        func mean(_ slot: Int, _ others: [Int]) -> (Double, Double)? {
            guard !others.isEmpty else { return nil }
            let total = others.reduce(0) { $0 + weight(slot, $1) }
            return (others.reduce(0) { $0 + cross[$1] * weight(slot, $1) } / total, total)
        }
        for _ in 0..<12 {
            for layer in layers.dropFirst() { settle(layer) { mean($0, slots[$0].before) } }
            for layer in layers.dropLast().reversed() { settle(layer) { mean($0, slots[$0].after) } }
        }
        for _ in 0..<12 { for layer in layers { settle(layer) { mean($0, slots[$0].before + slots[$0].after) } } }
        return cross
    }
}
