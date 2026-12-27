// SPDX-License-Identifier: Apache-2.0

/// One or two parents and their children, in the order they are drawn.
public struct Family: Hashable, Sendable, Codable {
    public let partners: [NodeID]
    /// The mark between two partners, for example with a year or a ring as its label. Children hang from it.
    public let union: MeasuredNode?
    public let children: [NodeID]

    public init(_ first: NodeID, _ second: NodeID, union: MeasuredNode, children: [NodeID] = []) {
        partners = [first, second]
        self.union = union
        self.children = children
    }

    /// Children of whom only one parent is known.
    public init(_ parent: NodeID, children: [NodeID]) {
        partners = [parent]
        union = nil
        self.children = children
    }
}

public struct FamilyTree: Hashable, Sendable, Codable {
    public let people: [MeasuredNode]
    public let families: [Family]

    public init(people: [MeasuredNode], families: [Family]) {
        self.people = people
        self.families = families
    }
}

/// A family over several generations: partners side by side, and children below the mark between their parents.
///
/// A child has two parents here, unlike in a tree, and can bring its own ancestors along. Someone may have
/// several partners. The order of children holds as long as it doesn't cost crossings with the family of a
/// partner. A person without a family of their own in the input is allowed.
public struct FamilyTreeLayout: GraphLayoutProvider {
    public let personGap, partnerGap, generationGap: Double

    public init(personGap: Double = 24, partnerGap: Double = 14, generationGap: Double = 48) {
        self.personGap = personGap
        self.partnerGap = partnerGap
        self.generationGap = generationGap
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "family-tree", version: "1", options: "personGap=\(personGap);partnerGap=\(partnerGap);generationGap=\(generationGap)")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .nodeShapes] }

    /// People who are partners of each other, side by side with the marks between them, or the place where a line passes a generation.
    private struct Household {
        /// Indices of people, and of families as `people.count + family`.
        var members: [Int] = []
        var width = 0.0
        var generation = 0
    }

    /// A line from a family or a passing place down to a child or the next passing place.
    private struct Link {
        let family: Int, child: Int
        let upper, lower: Int
        /// Where the line starts and ends, from the middle of each household.
        let from, to: Double
    }

    public func layout(_ input: FamilyTree) throws -> GraphScene {
        guard [personGap, partnerGap, generationGap].allSatisfy({ $0.isFinite && $0 >= 0 }), generationGap > 0 else { throw GraphIssue.invalidGeometry }
        let people = input.people, families = input.families, count = people.count
        guard count + families.count <= MeasuredGraph.networkNodes else { throw GraphIssue.tooLarge }
        guard !people.isEmpty else { return try GraphScene(nodes: [], edges: []) }
        var indices: [NodeID: Int] = [:]
        for (index, node) in people.enumerated() {
            guard indices.updateValue(index, forKey: node.id) == nil else { throw GraphIssue.invalidID(node.id.rawValue) }
        }
        if let node = (people + families.compactMap(\.union)).first(where: { $0.caption != nil }) {
            throw GraphIssue.unsupported(.captions, provider: identity.name, element: .node(node.id))
        }
        func person(_ id: NodeID) throws -> Int {
            guard let index = indices[id] else { throw GraphIssue.missingNode(id) }
            return index
        }
        let partners = try families.map { try $0.partners.map(person) }, children = try families.map { try $0.children.map(person) }
        var origin = [Int?](repeating: nil, count: count)
        for (family, group) in partners.enumerated() {
            guard let first = group.first, group.count <= 2, group.count == 1 || families[family].union != nil else { throw GraphIssue.invalidGeometry }
            if group.count == 2, group[1] == first { throw GraphIssue.invalidFamily(people[first].id) }
            for child in children[family] {
                guard origin[child] == nil else { throw GraphIssue.invalidFamily(people[child].id) }
                origin[child] = family
            }
        }

        var (households, home) = households(people, families, partners)
        try assignGenerations(&households, home, partners, children, origin, people)

        // Every line between generations that aren't neighbors gets a place on each one it passes.
        func size(_ member: Int) -> (width: Double, height: Double) {
            let node = member < count ? people[member] : families[member - count].union
            return (node?.width ?? 0, node?.height ?? 0)
        }
        var middle = [Double](repeating: 0, count: count + families.count)
        for index in households.indices {
            var x = 0.0
            for (position, member) in households[index].members.enumerated() {
                if position > 0 { x += partnerGap }
                middle[member] = x + size(member).width / 2
                x += size(member).width
            }
            households[index].width = x
            for member in households[index].members { middle[member] -= x / 2 }
        }
        var links: [Link] = []
        for (family, group) in partners.enumerated() {
            let source = home[group[0]], anchor = group.count == 2 ? middle[count + family] : middle[group[0]]
            for child in children[family] {
                let target = home[child]
                var upper = source, from = anchor
                for generation in (households[source].generation + 1)..<max(households[target].generation, households[source].generation + 1) {
                    households.append(.init(width: 8, generation: generation))
                    guard households.count <= GraphLimits.nodes else { throw GraphIssue.tooLarge }
                    links.append(.init(family: family, child: child, upper: upper, lower: households.count - 1, from: from, to: 0))
                    (upper, from) = (households.count - 1, 0)
                }
                links.append(.init(family: family, child: child, upper: upper, lower: target, from: from, to: middle[child]))
            }
        }

        var rows = [[Int]](repeating: [], count: (households.map(\.generation).max() ?? 0) + 1)
        for index in firstOrder(households, links) { rows[households[index].generation].append(index) }
        let x = positions(&rows, households, links)
        return try scene(input, households, home, partners, rows, links, x: x, middle: middle, size: size)
    }

    // MARK: Generations

    private func households(_ people: [MeasuredNode], _ families: [Family], _ partners: [[Int]]) -> (households: [Household], home: [Int]) {
        var unions = [[Int]](repeating: [], count: people.count)
        for (family, group) in partners.enumerated() where group.count == 2 { for person in group { unions[person].append(family) } }
        var home = [Int](repeating: -1, count: people.count), used = Set<Int>(), result: [Household] = []
        // A row of partners starts with someone who has one partner, so that marks stand between the two they join.
        for start in people.indices.filter({ unions[$0].count <= 1 }) + people.indices.filter({ unions[$0].count > 1 }) where home[start] < 0 {
            var household = Household(), pending: [(person: Int, union: Int?)] = [(start, nil)]
            while let next = pending.popLast() {
                if let union = next.union {
                    guard used.insert(union).inserted else { continue }
                    household.members.append(people.count + union)
                }
                guard home[next.person] < 0 else { continue }
                home[next.person] = result.count
                household.members.append(next.person)
                for union in unions[next.person].reversed() where !used.contains(union) {
                    if let other = partners[union].first(where: { $0 != next.person }) { pending.append((other, union)) }
                }
            }
            result.append(household)
        }
        // Read from left to right in the order of the input: turn a row around whose first two people are the other way.
        for index in result.indices {
            let members = result[index].members.filter { $0 < people.count }
            if let first = members.first, let last = members.last, members.count == 2, first > last { result[index].members.reverse() }
        }
        return (result, home)
    }

    private func assignGenerations(_ households: inout [Household], _ home: [Int], _ partners: [[Int]], _ children: [[Int]], _ origin: [Int?], _ people: [MeasuredNode]) throws {
        var below = [Set<Int>](repeating: [], count: households.count), waiting = [Int](repeating: 0, count: households.count)
        for (family, group) in partners.enumerated() {
            for child in children[family] {
                guard home[child] != home[group[0]] else { throw GraphIssue.invalidFamily(people[child].id) }
                if below[home[group[0]]].insert(home[child]).inserted { waiting[home[child]] += 1 }
            }
        }
        var order = households.indices.filter { waiting[$0] == 0 }, next = 0
        while next < order.count {
            let index = order[next]
            next += 1
            for child in below[index].sorted() {
                households[child].generation = max(households[child].generation, households[index].generation + 1)
                waiting[child] -= 1
                if waiting[child] == 0 { order.append(child) }
            }
        }
        if let stuck = home.indices.first(where: { waiting[home[$0]] > 0 }) { throw GraphIssue.invalidFamily(people[stuck].id) }
        // Ancestors without known parents stand right above their children.
        for index in order.reversed() where !households[index].members.contains(where: { $0 < people.count && origin[$0] != nil }) {
            if let nearest = below[index].map({ households[$0].generation }).min() { households[index].generation = nearest - 1 }
        }
    }

    // MARK: Order and places

    /// Depth first from the oldest, so that siblings start next to each other in their order.
    private func firstOrder(_ households: [Household], _ links: [Link]) -> [Int] {
        var down = [[Int]](repeating: [], count: households.count), up = down
        for link in links {
            down[link.upper].append(link.lower)
            up[link.lower].append(link.upper)
        }
        var seen = [Bool](repeating: false, count: households.count), result: [Int] = []
        for start in households.indices.sorted(by: { (households[$0].generation, $0) < (households[$1].generation, $1) }) {
            var pending = [start]
            while let index = pending.popLast() {
                guard !seen[index] else { continue }
                seen[index] = true
                result.append(index)
                // The parents of a partner come right after the family that the partner joins.
                pending.append(contentsOf: up[index].reversed())
                pending.append(contentsOf: down[index].reversed())
            }
        }
        return result
    }

    private func positions(_ rows: inout [[Int]], _ households: [Household], _ links: [Link]) -> [Double] {
        var up = [[Link]](repeating: [], count: households.count), down = up
        for link in links {
            down[link.upper].append(link)
            up[link.lower].append(link)
        }
        var place = [Double](repeating: 0, count: households.count)
        func gap(_ a: Int, _ b: Int) -> Double {
            (households[a].width + households[b].width) / 2 + (households[a].members.isEmpty && households[b].members.isEmpty ? 6 : personGap)
        }
        func pack(_ row: [Int]) {
            for (index, household) in row.enumerated() { place[household] = index == 0 ? 0 : place[row[index - 1]] + gap(row[index - 1], household) }
            let shift = ((row.first.map { place[$0] } ?? 0) + (row.last.map { place[$0] } ?? 0)) / 2
            for household in row { place[household] -= shift }
        }
        /// Where the lines to one side want a household to be. Lines to the children of one family count together.
        func wish(_ index: Int, above: Bool) -> Double? {
            if above {
                guard !up[index].isEmpty else { return nil }
                return up[index].reduce(0) { $0 + place[$1.upper] + $1.from - $1.to } / Double(up[index].count)
            }
            var byFamily: [Int: (low: Double, high: Double, from: Double)] = [:]
            for link in down[index] {
                let x = place[link.lower] + link.to
                let old = byFamily[link.family]
                byFamily[link.family] = (min(old?.low ?? x, x), max(old?.high ?? x, x), link.from)
            }
            guard !byFamily.isEmpty else { return nil }
            return byFamily.keys.sorted().reduce(0) { sum, family in
                guard let value = byFamily[family] else { return sum }
                return sum + (value.low + value.high) / 2 - value.from
            } / Double(byFamily.count)
        }
        /// Where the lines to one side come from, as a key for the order. Siblings share it and so keep theirs.
        func key(_ index: Int, above: Bool) -> Double? {
            let ends = above ? up[index].map { place[$0.upper] + $0.from } : down[index].map { place[$0.lower] + $0.to }
            return ends.isEmpty ? nil : ends.reduce(0, +) / Double(ends.count)
        }
        func crossings() -> Int {
            var byRow: [Int: [(Double, Double)]] = [:]
            for link in links { byRow[households[link.upper].generation, default: []].append((place[link.upper] + link.from, place[link.lower] + link.to)) }
            return byRow.values.reduce(0) { sum, lines in
                sum + lines.indices.reduce(0) { part, a in part + lines.indices.dropFirst(a + 1).count { (lines[a].0 - lines[$0].0) * (lines[a].1 - lines[$0].1) < -1e-6 } }
            }
        }
        rows.forEach(pack)
        var best = rows, fewest = crossings()
        for round in 0..<16 where fewest > 0 {
            let above = round % 2 == 0
            for row in above ? Array(rows.indices.dropFirst()) : Array(rows.indices.dropLast().reversed()) {
                let old = rows[row], keys = old.map { key($0, above: above) ?? place[$0] }
                rows[row] = old.indices.sorted { (keys[$0], $0) < (keys[$1], $1) }.map { old[$0] }
                pack(rows[row])
            }
            let count = crossings()
            if count < fewest { (fewest, best) = (count, rows) }
        }
        rows = best
        rows.forEach(pack)

        func settle(_ row: [Int], _ target: (Int) -> (Double, Double)) {
            // Least squares under fixed gaps is an isotonic regression, solved by pooling neighbors.
            var pools: [(sum: Double, weight: Double, count: Int)] = [], offset = 0.0, offsets: [Double] = []
            for (index, household) in row.enumerated() {
                if index > 0 { offset += gap(row[index - 1], household) }
                offsets.append(offset)
                let (value, weight) = target(household)
                pools.append(((value - offset) * weight, weight, 1))
                while pools.count > 1, pools[pools.count - 2].sum / pools[pools.count - 2].weight >= pools[pools.count - 1].sum / pools[pools.count - 1].weight {
                    let last = pools.removeLast()
                    pools[pools.count - 1].sum += last.sum
                    pools[pools.count - 1].weight += last.weight
                    pools[pools.count - 1].count += last.count
                }
            }
            var index = 0
            for pool in pools { for _ in 0..<pool.count { (place[row[index]], index) = (pool.sum / pool.weight + offsets[index], index + 1) } }
        }
        for _ in 0..<40 {
            for row in rows.dropFirst() { settle(row) { household in wish(household, above: true).map { ($0, 1) } ?? (place[household], 0.05) } }
            // Last from below, so that parents end up over the middle of their children.
            for row in rows.dropLast().reversed() { settle(row) { household in wish(household, above: false).map { ($0, 1) } ?? (place[household], 0.05) } }
        }
        return place
    }

    // MARK: Drawing

    private func scene(_ input: FamilyTree, _ households: [Household], _ home: [Int], _ partners: [[Int]], _ rows: [[Int]], _ links: [Link],
                       x: [Double], middle: [Double], size: (Int) -> (width: Double, height: Double)) throws -> GraphScene {
        let count = input.people.count
        func center(_ member: Int, _ household: Int) -> Double { x[household] + middle[member] }

        // Partners that aren't neighbors are joined by a line above the row, each on a height of its own.
        var bridges: [Int: Int] = [:], bridgeRows = [Int](repeating: 0, count: rows.count)
        for household in households {
            for (position, member) in household.members.enumerated() where member >= count {
                let next = [position - 1, position + 1].compactMap { household.members.indices.contains($0) ? household.members[$0] : nil }
                guard partners[member - count].contains(where: { !next.contains($0) }) else { continue }
                bridgeRows[household.generation] += 1
                bridges[member - count] = bridgeRows[household.generation]
            }
        }

        // In every gap, lines to the side that would touch get heights of their own.
        struct Run { let family: Int, upper: Int; var low, high: Double; let start: Double; var ends: [Double] }
        var runs = [[Run]](repeating: [], count: max(rows.count - 1, 0)), runOf: [Int: Int] = [:]
        for (index, link) in links.enumerated() {
            let gap = households[link.upper].generation, start = x[link.upper] + link.from, end = x[link.lower] + link.to
            if let run = runs[gap].firstIndex(where: { $0.family == link.family && $0.upper == link.upper }) {
                runs[gap][run].low = min(runs[gap][run].low, end)
                runs[gap][run].high = max(runs[gap][run].high, end)
                runs[gap][run].ends.append(end)
                runOf[index] = run
            } else {
                runs[gap].append(.init(family: link.family, upper: link.upper, low: min(start, end), high: max(start, end), start: start, ends: [end]))
                runOf[index] = runs[gap].count - 1
            }
        }
        var tracks = runs.map { [Int](repeating: 0, count: $0.count) }, trackCount = [Int](repeating: 1, count: runs.count)
        for gap in runs.indices {
            // Where one line starts right above the end of another one, it has to turn first, or both would share the way down.
            var waiting = runs[gap].indices.filter { runs[gap][$0].high - runs[gap][$0].low > 0.5 }.sorted {
                (runs[gap][$0].low, runs[gap][$0].high, $0) < (runs[gap][$1].low, runs[gap][$1].high, $1)
            }
            func turnsBefore(_ a: Int, _ b: Int) -> Bool { a != b && runs[gap][b].ends.contains { abs($0 - runs[gap][a].start) < 3 } }
            var done: [Int] = []
            while !waiting.isEmpty {
                let next = waiting.firstIndex { run in !waiting.contains { turnsBefore($0, run) } } ?? 0, run = waiting.remove(at: next), own = runs[gap][run]
                var track = done.filter { turnsBefore($0, run) }.map { tracks[gap][$0] + 1 }.max() ?? 0
                while done.contains(where: { tracks[gap][$0] == track && runs[gap][$0].low < own.high + 6 && own.low < runs[gap][$0].high + 6 }) { track += 1 }
                tracks[gap][run] = track
                trackCount[gap] = max(trackCount[gap], track + 1)
                done.append(run)
            }
        }

        let trackGap = 12.0, bridgeGap = 10.0
        var tops: [Double] = [], heights: [Double] = [], y = 0.0
        for row in rows.indices {
            y += Double(bridgeRows[row]) * bridgeGap
            tops.append(y)
            heights.append(rows[row].flatMap { households[$0].members.map { size($0).height } }.max() ?? 0)
            y += heights[row] + (row < runs.count ? generationGap + Double(trackCount[row] - 1) * trackGap : 0)
        }
        func frame(_ member: Int, _ household: Int) -> GraphRect {
            let generation = households[household].generation, box = size(member)
            return .init(center: .init(x: center(member, household), y: tops[generation] + heights[generation] / 2), width: box.width, height: box.height)
        }
        var frames: [Int: GraphRect] = [:], nodes: [GraphScene.Node] = []
        for row in rows {
            for household in row {
                for member in households[household].members {
                    let box = frame(member, household)
                    frames[member] = box
                    if let node = member < count ? input.people[member] : input.families[member - count].union { nodes.append(.init(node, origin: .init(x: box.x, y: box.y))) }
                }
            }
        }
        let outlines = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0.outline) })

        var edges: [GraphScene.Edge] = []
        for (family, group) in partners.enumerated() {
            guard let union = input.families[family].union, group.count == 2, let mark = frames[count + family], let markOutline = outlines[union.id] else { continue }
            let household = households[home[group[0]]], position = household.members.firstIndex(of: count + family) ?? 0
            for (number, person) in group.enumerated() {
                guard let box = frames[person], let outline = outlines[input.people[person].id] else { continue }
                let left = box.center.x < mark.center.x, spot = household.members.firstIndex(of: person) ?? 0
                var points: [GraphPoint]
                if abs(spot - position) == 1 {
                    let level = GraphPoint(x: left ? box.maxX : box.x, y: mark.center.y)
                    points = [outline.border(behind: level, side: left ? .right : .left), markOutline.border(behind: level, side: left ? .left : .right)]
                } else {
                    // Above everyone in between, beside the line that comes down to the person.
                    let level = tops[household.generation] - Double(bridges[family] ?? 1) * bridgeGap, shift = min(8 * Double(bridges[family] ?? 1), box.width / 3)
                    let start = GraphPoint(x: box.center.x + (left ? shift : -shift), y: box.y)
                    points = [outline.border(behind: start, side: .top), .init(x: start.x, y: level), .init(x: mark.center.x, y: level), .init(x: mark.center.x, y: mark.y)]
                }
                edges.append(.init(id: .init("partner/\(number + 1)/" + union.id.rawValue), source: .node(input.people[person].id), target: .node(union.id), arrows: .none, sections: Self.route(points)))
            }
        }
        // The pieces of a line through several generations are one route.
        var routes: [Int: [GraphPoint]] = [:]
        for (index, link) in links.enumerated() {
            let gap = households[link.upper].generation, start = x[link.upper] + link.from, end = x[link.lower] + link.to
            let turn = tops[gap] + heights[gap] + generationGap / 2 + Double(tracks[gap][runOf[index] ?? 0]) * trackGap
            var points = routes[link.child] ?? []
            if points.isEmpty {
                let source = input.families[link.family].union?.id ?? input.people[partners[link.family][0]].id
                let from = outlines[source]?.border(behind: .init(x: start, y: 0), side: .bottom)
                points = [from ?? .init(x: start, y: tops[gap] + heights[gap])]
            }
            if abs(start - end) > 0.01 { points += [.init(x: start, y: turn), .init(x: end, y: turn)] }
            if !households[link.lower].members.isEmpty, let to = outlines[input.people[link.child].id]?.border(behind: .init(x: end, y: 0), side: .top) { points.append(to) }
            routes[link.child] = points
        }
        // A child is in one family, so its ID names the line. New families elsewhere don't change it.
        for members in input.families {
            let source = members.union?.id ?? members.partners[0]
            for child in members.children {
                guard let index = input.people.firstIndex(where: { $0.id == child }), let points = routes[index] else { continue }
                edges.append(.init(id: .init("child/" + child.rawValue), source: .node(source), target: .node(child), arrows: .none, sections: Self.route(points)))
            }
        }
        return try GraphScene(nodes: nodes, edges: edges).movedToOrigin()
    }

    private static func route(_ points: [GraphPoint]) -> [GraphSection] { GraphSection(polyline: points).map { [$0] } ?? [] }
}
