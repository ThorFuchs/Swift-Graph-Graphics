// SPDX-License-Identifier: Apache-2.0

/// A process whose steps stand in the lane of whoever does them.
///
/// Every group is a lane, in the order of the input, and every node belongs to one. The process
/// runs along the lanes in the graph's direction: each step stands after the steps before it. Ways back
/// are allowed. Lines have right angles only, run around the steps and never share a line. Between the
/// possible ways the one with the fewest bends and crossings is taken, one edge after the other.
///
/// Lanes may be empty. Lanes inside lanes are rejected.
public struct SwimlaneLayout: GraphLayoutProvider {
    /// The space between two steps of a row, and the distance of parallel lines.
    public let stepGap, lineGap: Double

    public init(stepGap: Double = 36, lineGap: Double = 10) {
        self.stepGap = stepGap
        self.lineGap = lineGap
    }

    public var identity: GraphLayoutIdentity { .init(name: "swimlane", version: "1", options: "stepGap=\(stepGap);lineGap=\(lineGap)") }

    public var capabilities: Set<GraphFeature> {
        [.groups, .groupLabels, .edgeLabels, .parallelEdges, .selfLoops, .cycles, .direction, .measuredSizes, .nodeShapes]
    }

    public func layout(_ input: MeasuredGraph) throws -> GraphScene {
        guard stepGap.isFinite, lineGap.isFinite, stepGap > 0, lineGap > 0 else { throw GraphIssue.invalidGeometry }
        try requireCapabilities(for: input)
        try input.requireNetworkSize()
        guard !input.groups.isEmpty || !input.nodes.isEmpty else { return try GraphScene(nodes: [], edges: []) }
        let plan = try LanePlan(input)
        var router = LaneRouter(plan)
        router.routeAll()
        return try LaneGeometry(plan, paths: router.paths, stepGap: stepGap, lineGap: lineGap).scene().movedToOrigin()
    }
}

/// A place in the grid. Odd coordinates are columns and rows, even ones the gutters around them.
///
/// `x` always runs with the process and `y` across the lanes, whatever the direction of the drawing.
private struct Cell: Hashable {
    var x, y: Int

    func moved(_ way: Way, _ steps: Int = 1) -> Cell { .init(x: x + way.dx * steps, y: y + way.dy * steps) }
}

private enum Way: Int, CaseIterable {
    case forward, across, backward, back

    var dx: Int { self == .forward ? 1 : self == .backward ? -1 : 0 }
    var dy: Int { self == .across ? 1 : self == .back ? -1 : 0 }
    var isAlong: Bool { self == .forward || self == .backward }
    var opposite: Way { Way(rawValue: (rawValue + 2) % 4)! }
}

// MARK: Placement

/// Gives every node a column and a row of its lane.
private struct LanePlan {
    let input: MeasuredGraph
    /// Source and target of every edge, as node indices.
    let ends: [(source: Int, target: Int)]
    let cells: [Cell]
    let columns, rows: Int
    /// The lane of each row.
    let laneOfRow: [Int]

    init(_ input: MeasuredGraph) throws {
        self.input = input
        let index = Dictionary(uniqueKeysWithValues: input.nodes.enumerated().map { ($1.id, $0) })
        let laneIndex = Dictionary(uniqueKeysWithValues: input.groups.enumerated().map { ($1.id, $0) })
        let lanes = try input.nodes.map { node in
            guard let lane = node.group.flatMap({ laneIndex[$0] }) else { throw GraphIssue.noLane(node.id) }
            return lane
        }
        ends = try input.edges.map { edge in
            guard let a = edge.source.nodeID.flatMap({ index[$0] }), let b = edge.target.nodeID.flatMap({ index[$0] }) else { throw GraphIssue.invalidGeometry }
            return (a, b)
        }
        let (layers, before) = Self.layers(input.nodes.count, ends)
        columns = max(1, (layers.max() ?? 0) + 1)
        // Rows of a lane: as many as the fullest column needs. A step stays in the row of the steps before it.
        var rowInLane = [Int](repeating: 0, count: input.nodes.count), rowCount = [Int](repeating: 1, count: input.groups.count)
        var taken: [[Int: Set<Int>]] = .init(repeating: [:], count: input.groups.count)
        var byLayer: [[Int]] = .init(repeating: [], count: columns)
        for node in input.nodes.indices { byLayer[layers[node]].append(node) }
        for (layer, nodes) in byLayer.enumerated() {
            func wish(_ node: Int) -> Double {
                let own = before[node].filter { lanes[$0] == lanes[node] }
                return own.isEmpty ? 0 : Double(own.map { rowInLane[$0] }.reduce(0, +)) / Double(own.count)
            }
            let wishes = Dictionary(uniqueKeysWithValues: nodes.map { ($0, wish($0)) })
            for node in nodes.sorted(by: { (wishes[$0]!, $0) < (wishes[$1]!, $1) }) {
                let lane = lanes[node]
                var row = Int(wishes[node]!)
                while taken[lane][layer, default: []].contains(row) { row += 1 }
                taken[lane][layer, default: []].insert(row)
                rowInLane[node] = row
                rowCount[lane] = max(rowCount[lane], row + 1)
            }
        }
        var first: [Int] = [], total = 0
        for count in rowCount { first.append(total); total += count }
        rows = total
        laneOfRow = rowCount.enumerated().flatMap { [Int](repeating: $0, count: $1) }
        cells = input.nodes.indices.map { Cell(x: 2 * layers[$0] + 1, y: 2 * (first[lanes[$0]] + rowInLane[$0]) + 1) }
    }

    /// The longest way to each node, without the edges that lead back, and the nodes right before it.
    private static func layers(_ count: Int, _ ends: [(source: Int, target: Int)]) -> (layers: [Int], before: [[Int]]) {
        var out: [[Int]] = .init(repeating: [], count: count), entered = [Int](repeating: 0, count: count)
        for (source, target) in ends where source != target { out[source].append(target); entered[target] += 1 }
        // Depth first from the starts, then from whatever is left, both in input order.
        var state = [Int](repeating: 0, count: count), order: [Int] = [], before: [[Int]] = .init(repeating: [], count: count), after = before
        for root in (0..<count).filter({ entered[$0] == 0 }) + Array(0..<count) where state[root] == 0 {
            var stack = [(node: root, next: 0)]
            state[root] = 1
            while let (node, next) = stack.last {
                guard next < out[node].count else { state[node] = 2; order.append(node); stack.removeLast(); continue }
                stack[stack.count - 1].next += 1
                let target = out[node][next]
                // An edge to a node on the stack closes a cycle.
                guard state[target] != 1 else { continue }
                before[target].append(node)
                after[node].append(target)
                if state[target] == 0 { state[target] = 1; stack.append((target, 0)) }
            }
        }
        var layers = [Int](repeating: 0, count: count)
        for node in order.reversed() { for target in after[node] { layers[target] = max(layers[target], layers[node] + 1) } }
        // Something that only joins later stands right before the step it joins.
        for node in 0..<count where before[node].isEmpty { if let next = after[node].map({ layers[$0] }).min() { layers[node] = next - 1 } }
        return (layers, before)
    }
}

// MARK: Ways

/// Finds a way through the grid for every edge, the short ones first.
private struct LaneRouter {
    let plan: LanePlan
    /// The cells of each edge, from the source to the target.
    var paths: [[Cell]]

    private let width, height: Int
    private var occupied: Set<Cell> = []
    /// How many edges use the piece that leaves a cell forward (0) or across (1), and pass a cell straight along (2) or across (3).
    private var used: [Int32]
    private struct Side: Hashable { let node: Int, way: Way }
    private var leaving: [Side: Int] = [:], arriving: [Side: Int] = [:]
    private var cost: [Double], stamp: [Int32], from: [Int32]
    private var round: Int32 = 0

    init(_ plan: LanePlan) {
        self.plan = plan
        paths = .init(repeating: [], count: plan.ends.count)
        (width, height) = (2 * plan.columns + 1, 2 * plan.rows + 1)
        occupied = Set(plan.cells)
        used = .init(repeating: 0, count: width * height * 4)
        cost = .init(repeating: 0, count: width * height * 4)
        stamp = .init(repeating: 0, count: width * height * 4)
        from = .init(repeating: -1, count: width * height * 4)
    }

    mutating func routeAll() {
        func length(_ edge: Int) -> Int {
            let a = plan.cells[plan.ends[edge].source], b = plan.cells[plan.ends[edge].target]
            return abs(a.x - b.x) + abs(a.y - b.y)
        }
        /// Edges that can run straight forward come first and keep the middle of their steps, loops take what is left.
        func turn(_ edge: Int) -> Int {
            let (source, target) = plan.ends[edge], a = plan.cells[source], b = plan.cells[target]
            if source == target { return 2 }
            return a.y == b.y && a.x < b.x && !stride(from: a.x + 2, to: b.x, by: 2).contains { occupied.contains(.init(x: $0, y: a.y)) } ? 0 : 1
        }
        let keys = plan.ends.indices.map { (turn($0), length($0), $0) }
        for (_, _, edge) in keys.sorted(by: <) {
            let (source, target) = plan.ends[edge]
            let path = source == target ? loop(at: source) : way(from: source, to: target)
            paths[edge] = path
            record(path, source: source, target: target)
        }
    }

    /// Around the corner of the step whose two sides have the fewest lines.
    private func loop(at node: Int) -> [Cell] {
        func lines(_ way: Way) -> Int { leaving[Side(node: node, way: way), default: 0] + arriving[Side(node: node, way: way), default: 0] }
        let corners: [(Way, Way)] = [(.back, .backward), (.forward, .back), (.forward, .across), (.across, .backward)]
        let (out, back) = corners.min { lines($0.0) + lines($0.1) < lines($1.0) + lines($1.1) }!
        let cell = plan.cells[node]
        return [cell, cell.moved(out), cell.moved(out).moved(back), cell.moved(back), cell]
    }

    private func id(_ cell: Cell) -> Int { cell.y * width + cell.x }

    private func step(from a: Cell, to b: Cell) -> Way { b.x > a.x ? .forward : b.x < a.x ? .backward : b.y > a.y ? .across : .back }

    private mutating func record(_ path: [Cell], source: Int, target: Int) {
        var last: Way?
        for (a, b) in zip(path, path.dropFirst()) {
            let way = step(from: a, to: b)
            used[id(way == .forward || way == .across ? a : b) * 4 + (way.isAlong ? 0 : 1)] += 1
            if last == way { used[id(a) * 4 + (way.isAlong ? 2 : 3)] += 1 }
            last = way
        }
        leaving[Side(node: source, way: step(from: path[0], to: path[1])), default: 0] += 1
        arriving[Side(node: target, way: step(from: path[path.count - 1], to: path[path.count - 2])), default: 0] += 1
    }

    /// The cheapest way by A*. A state is a cell and the direction it was entered in.
    private mutating func way(from source: Int, to target: Int) -> [Cell] {
        let start = plan.cells[source], goal = plan.cells[target]
        round += 1
        var heap = Heap()
        func rest(_ cell: Cell) -> Double { Double(abs(cell.x - goal.x) + abs(cell.y - goal.y)) }
        func piece(_ cell: Cell, _ way: Way) -> Double {
            let next = cell.moved(way)
            let count = Double(used[id(way == .forward || way == .across ? cell : next) * 4 + (way.isAlong ? 0 : 1)])
            // Two lines in a gutter only make it wider. In a row or column they have to share the side of a step.
            return 1 + count * ((way.isAlong ? cell.y : cell.x) % 2 == 1 ? 4 : 0.3)
        }
        func offer(_ cell: Cell, _ way: Way, _ value: Double, _ previous: Int32) {
            let state = id(cell) * 4 + way.rawValue
            guard stamp[state] != round || value < cost[state] else { return }
            stamp[state] = round
            cost[state] = value
            from[state] = previous
            heap.push(value + rest(cell), Int32(state))
        }
        for way in Way.allCases {
            let side = Side(node: source, way: way)
            let ways = way == .forward ? 0.0 : way == .backward ? 4 : 1
            offer(start.moved(way), way, piece(start, way) + ways + 4 * Double(leaving[side] ?? 0) + 6 * Double(arriving[side] ?? 0), -1)
        }
        while let (priority, state) = heap.pop() {
            let cell = Cell(x: Int(state) / 4 % width, y: Int(state) / 4 / width), way = Way(rawValue: Int(state) % 4)!
            guard priority <= cost[Int(state)] + rest(cell) + 1e-9 else { continue }
            if cell == goal {
                var path = [cell], state = state
                while from[Int(state)] >= 0 {
                    state = from[Int(state)]
                    path.append(Cell(x: Int(state) / 4 % width, y: Int(state) / 4 / width))
                }
                return [start] + path.reversed()
            }
            for next in Way.allCases where next != way.opposite {
                let to = cell.moved(next)
                guard to.x >= 0, to.y >= 0, to.x < width, to.y < height, to == goal || !occupied.contains(to) else { continue }
                var value = cost[Int(state)] + piece(cell, next)
                value += next == way ? 3 * Double(used[id(cell) * 4 + (next.isAlong ? 3 : 2)]) : 3
                if to == goal {
                    let side = Side(node: target, way: next.opposite)
                    value += (next == .forward ? 0 : next == .backward ? 4 : 1) + 0.5 * Double(arriving[side] ?? 0) + 6 * Double(leaving[side] ?? 0)
                }
                offer(to, next, value, state)
            }
        }
        // The outer gutters are free, so there always is a way.
        return [start, goal]
    }

    /// A binary heap. Equal priorities leave in the order they came, so that equal input gives equal drawings.
    private struct Heap {
        private var items: [(priority: Double, order: Int, state: Int32)] = []
        private var count = 0

        private func before(_ a: Int, _ b: Int) -> Bool { (items[a].priority, items[a].order) < (items[b].priority, items[b].order) }

        mutating func push(_ priority: Double, _ state: Int32) {
            items.append((priority, count, state))
            count += 1
            var i = items.count - 1
            while i > 0, before(i, (i - 1) / 2) { items.swapAt(i, (i - 1) / 2); i = (i - 1) / 2 }
        }

        mutating func pop() -> (Double, Int32)? {
            guard let first = items.first else { return nil }
            items.swapAt(0, items.count - 1)
            items.removeLast()
            var i = 0
            while true {
                var least = i
                for child in [2 * i + 1, 2 * i + 2] where child < items.count && before(child, least) { least = child }
                guard least != i else { return (first.priority, first.state) }
                items.swapAt(i, least)
                i = least
            }
        }
    }
}

// MARK: Geometry

/// A straight piece of a way, on one line of the grid.
private struct Run {
    let edge: Int
    let isAlong: Bool
    /// The line: the row of a run along the lanes, the column of one across.
    let line: Int
    let low, high: Int
    /// Where the way turns at the low and the high end: toward smaller (-1) or larger (1) lines, or not at all at a step.
    var lowTurn = 0, highTurn = 0
    /// The runs of the same way it meets there.
    var lowNext: Int?, highNext: Int?
    var offset = 0.0
}

/// Turns grid ways into points: gives lines on one grid line a distance, then sizes columns, rows and gutters.
private struct LaneGeometry {
    private static let clearance = 16.0, laneGap = 6.0, header = 12.0

    let plan: LanePlan
    let stepGap, lineGap: Double
    let isHorizontal: Bool
    let sign: Double
    private let nodeAt: [Cell: Int]
    /// The runs of each edge.
    private var runs: [[Run]] = []
    /// The most lines side by side in each gutter.
    private var columnTracks: [Int], rowTracks: [Int]

    init(_ plan: LanePlan, paths: [[Cell]], stepGap: Double, lineGap: Double) {
        self.plan = plan
        nodeAt = Dictionary(uniqueKeysWithValues: plan.cells.enumerated().map { ($1, $0) })
        self.stepGap = stepGap
        self.lineGap = lineGap
        let direction = plan.input.direction
        isHorizontal = direction == .right || direction == .left
        sign = direction == .left || direction == .up ? -1 : 1
        columnTracks = .init(repeating: 0, count: 2 * plan.columns + 1)
        rowTracks = .init(repeating: 0, count: 2 * plan.rows + 1)
        runs = paths.enumerated().map { Self.runs($1, edge: $0) }
        spread()
    }

    private static func runs(_ path: [Cell], edge: Int) -> [Run] {
        var corners = [path[0]]
        for index in 1..<path.count - 1 where (path[index - 1].x == path[index].x) != (path[index].x == path[index + 1].x) { corners.append(path[index]) }
        corners.append(path[path.count - 1])
        return (1..<corners.count).map { index in
            let a = corners[index - 1], b = corners[index], isAlong = a.y == b.y
            func turn(_ from: Int?, at corner: Cell) -> Int {
                guard let from, corners.indices.contains(from) else { return 0 }
                return isAlong ? (corners[from].y - corner.y).signum() : (corners[from].x - corner.x).signum()
            }
            let atA = turn(index - 2, at: a), atB = turn(index + 1, at: b)
            let (from, to) = isAlong ? (a.x, b.x) : (a.y, b.y)
            let before = index > 1 ? index - 2 : nil, after = index < corners.count - 1 ? index : nil
            return Run(edge: edge, isAlong: isAlong, line: isAlong ? a.y : a.x, low: min(from, to), high: max(from, to),
                       lowTurn: from < to ? atA : atB, highTurn: from < to ? atB : atA,
                       lowNext: from < to ? before : after, highNext: from < to ? after : before)
        }
    }

    // MARK: Lines side by side

    private mutating func spread() {
        struct Line: Hashable { let isAlong: Bool, line: Int }
        var members: [Line: [(edge: Int, run: Int)]] = [:]
        for (edge, list) in runs.enumerated() { for (index, run) in list.enumerated() { members[.init(isAlong: run.isAlong, line: run.line), default: []].append((edge, index)) } }
        let occupied = Set(plan.cells)
        // Gutters first: where lines turn there decides whether they meet on a row or column.
        for (line, places) in members.sorted(by: { ($0.key.line % 2, $0.key.line, $0.key.isAlong ? 0 : 1) < ($1.key.line % 2, $1.key.line, $1.key.isAlong ? 0 : 1) }) {
            let list = places.map { runs[$0.edge][$0.run] }
            func touch(_ a: Run, _ b: Run) -> Bool {
                let low = max(a.low, b.low), high = min(a.high, b.high)
                if low != high || line.line % 2 == 0 { return low <= high }
                // Two ends in a gutter are apart if the first line turns off before the second one comes in.
                if low % 2 == 0 {
                    let (first, second) = a.high == low ? (a, b) : (b, a)
                    guard let out = first.highNext, let into = second.lowNext else { return false }
                    return runs[first.edge][out].offset > runs[second.edge][into].offset - 1
                }
                // A step keeps them apart too.
                return low % 2 == 1 && !occupied.contains(line.isAlong ? .init(x: low, y: line.line) : .init(x: line.line, y: low))
            }
            for cluster in Self.clusters(list, touch) where cluster.count > 1 {
                let order = Self.ordered(cluster.map { list[$0] }, touch)
                var tracks: [Int] = []
                for (position, item) in order.enumerated() {
                    tracks.append(1 + (order[..<position].enumerated().filter { touch(list[cluster[$0.element]], list[cluster[item]]) }.map { tracks[$0.offset] }.max() ?? -1))
                }
                let count = tracks.max()! + 1
                if line.isAlong { rowTracks[line.line] = max(rowTracks[line.line], count) } else { columnTracks[line.line] = max(columnTracks[line.line], count) }
                var gap = lineGap
                if line.line % 2 == 1 {
                    // All lines have to meet the sides of the steps at their ends.
                    let sides = cluster.flatMap { index in [list[index].low, list[index].high].compactMap { end in side(line.isAlong ? .init(x: end, y: line.line) : .init(x: line.line, y: end), across: line.isAlong) } }
                    if count > 1, let least = sides.min() { gap = min(gap, 0.6 * least / Double(count - 1)) }
                }
                for (position, item) in order.enumerated() {
                    let place = places[cluster[item]]
                    runs[place.edge][place.run].offset = (Double(tracks[position]) - Double(count - 1) / 2) * gap
                }
            }
            if line.line % 2 == 0 {
                if line.isAlong { rowTracks[line.line] = max(rowTracks[line.line], 1) } else { columnTracks[line.line] = max(columnTracks[line.line], 1) }
            }
        }
    }

    /// The size of the step in a cell, across the lanes or along them.
    private func side(_ cell: Cell, across: Bool) -> Double? {
        nodeAt[cell].map { across == isHorizontal ? plan.input.nodes[$0].height : plan.input.nodes[$0].width }
    }

    /// Runs that touch each other, directly or through others.
    private static func clusters(_ list: [Run], _ touch: (Run, Run) -> Bool) -> [[Int]] {
        var rest = list.indices.sorted { (list[$0].low, list[$0].edge) < (list[$1].low, list[$1].edge) }, result: [[Int]] = []
        while !rest.isEmpty {
            var cluster = [rest.removeFirst()], next = 0
            while next < cluster.count {
                let run = list[cluster[next]]
                next += 1
                cluster += rest.filter { touch(run, list[$0]) }
                rest.removeAll { touch(run, list[$0]) }
            }
            result.append(cluster)
        }
        return result
    }

    /// Orders lines so that few cross where they turn off.
    private static func ordered(_ list: [Run], _ touch: (Run, Run) -> Bool) -> [Int] {
        /// Crossings if `a` has the smaller coordinate.
        func crossings(_ a: Run, _ b: Run) -> Int {
            guard touch(a, b) else { return 0 }
            func end(_ positionA: Int, _ turnA: Int, _ positionB: Int, _ turnB: Int, _ sign: Int) -> Int {
                // The run that ends earlier crosses the other one if it turns toward it.
                let difference = (positionA - positionB) * sign
                if difference < 0 { return turnA > 0 ? 1 : 0 }
                if difference > 0 { return turnB < 0 ? 1 : 0 }
                return turnA > 0 && turnB < 0 ? 1 : 0
            }
            return end(a.high, a.highTurn, b.high, b.highTurn, 1) + end(a.low, a.lowTurn, b.low, b.lowTurn, -1)
        }
        var order = Array(list.indices)
        for _ in 0..<min(order.count, 40) {
            var changed = false
            for index in 1..<order.count where crossings(list[order[index]], list[order[index - 1]]) < crossings(list[order[index - 1]], list[order[index]]) {
                order.swapAt(index - 1, index)
                changed = true
            }
            if !changed { break }
        }
        return order
    }

    // MARK: Sizes

    func scene() throws -> GraphScene {
        let nodes = plan.input.nodes, lanes = plan.input.groups
        func along(_ node: MeasuredNode) -> Double { isHorizontal ? node.width : node.height }
        func across(_ node: MeasuredNode) -> Double { isHorizontal ? node.height : node.width }
        func along(_ label: MeasuredLabel) -> Double { isHorizontal ? label.width : label.height }
        func across(_ label: MeasuredLabel) -> Double { isHorizontal ? label.height : label.width }
        var columnSize = [Double](repeating: 0, count: plan.columns), rowSize = [Double](repeating: 0, count: plan.rows)
        for (node, cell) in zip(nodes, plan.cells) {
            columnSize[cell.x / 2] = max(columnSize[cell.x / 2], along(node))
            rowSize[cell.y / 2] = max(rowSize[cell.y / 2], across(node))
        }
        for column in 0..<plan.columns { columnSize[column] = max(columnSize[column], lineGap * Double(max(0, columnTracks[2 * column + 1] - 1))) }
        for row in 0..<plan.rows {
            let isOnly = plan.laneOfRow.count { $0 == plan.laneOfRow[row] } == 1
            rowSize[row] = max(rowSize[row], isOnly ? lanes[plan.laneOfRow[row]].label.map(across) ?? 0 : 0, lineGap * Double(max(0, rowTracks[2 * row + 1] - 1)))
        }
        // The space right after and right before a column or row. A label there stands beside the start of its line.
        var columnAfter = [Double](repeating: Self.clearance, count: plan.columns), columnBefore = columnAfter
        var rowAfter = [Double](repeating: Self.clearance, count: plan.rows), rowBefore = rowAfter
        for (edge, list) in runs.enumerated() {
            guard let label = plan.input.edges[edge].label, let first = list.first else { continue }
            let cell = plan.cells[plan.ends[edge].source]
            if first.isAlong {
                if first.low == cell.x { columnAfter[cell.x / 2] = max(columnAfter[cell.x / 2], along(label) + 12) }
                else { columnBefore[cell.x / 2] = max(columnBefore[cell.x / 2], along(label) + 12) }
            } else {
                if first.low == cell.y { rowAfter[cell.y / 2] = max(rowAfter[cell.y / 2], across(label) + 10) }
                else { rowBefore[cell.y / 2] = max(rowBefore[cell.y / 2], across(label) + 10) }
            }
        }
        /// The middle of every grid line along one axis.
        let head = lanes.contains { $0.label != nil } ? (lanes.compactMap(\.label).map(along).max() ?? 0) + 2 * Self.header : 0
        var columnAt = [Double](repeating: 0, count: 2 * plan.columns + 1), position = head
        for gutter in 0...plan.columns {
            let tracks = columnTracks[2 * gutter], spread = lineGap * Double(max(0, tracks - 1)) / 2
            let after = gutter == 0 ? (tracks > 0 ? 10 : 0) : columnAfter[gutter - 1]
            let before = gutter == plan.columns ? (tracks > 0 ? 10 : 0) : columnBefore[gutter]
            let isInner = gutter > 0 && gutter < plan.columns
            // The arrowhead needs some line before it.
            let slack = isInner ? max(0, stepGap - after - before - 2 * spread) / 2 : 0
            columnAt[2 * gutter] = position + after + slack + spread
            position = columnAt[2 * gutter] + spread + slack + before
            if gutter < plan.columns {
                columnAt[2 * gutter + 1] = position + columnSize[gutter] / 2
                position += columnSize[gutter]
            }
        }
        let length = position
        var rowAt = [Double](repeating: 0, count: 2 * plan.rows + 1), laneStart = [Double](repeating: 0, count: lanes.count), laneEnd = laneStart
        position = 0
        for gutter in 0...plan.rows {
            let tracks = rowTracks[2 * gutter], spread = lineGap * Double(max(0, tracks - 1)) / 2
            let above = gutter > 0 ? plan.laneOfRow[gutter - 1] : nil, below = gutter < plan.rows ? plan.laneOfRow[gutter] : nil
            let isBorder = above != below
            rowAt[2 * gutter] = position + (gutter == 0 ? (tracks > 0 ? 10 : 0) : rowAfter[gutter - 1]) + spread
            position = rowAt[2 * gutter] + spread
            if isBorder {
                // Lines between two lanes run at the end of the upper one, never on its border.
                if let above {
                    position += tracks > 0 ? 10 : 0
                    laneEnd[above] = position
                }
                if let below {
                    if above != nil { position += Self.laneGap; laneStart[below] = position }
                }
            }
            if gutter < plan.rows {
                position += rowBefore[gutter]
                rowAt[2 * gutter + 1] = position + rowSize[gutter] / 2
                position += rowSize[gutter]
            }
        }

        // MARK: Scene
        func point(_ x: Double, _ y: Double) -> GraphPoint { isHorizontal ? .init(x: sign * x, y: y) : .init(x: y, y: sign * x) }
        func box(_ x: ClosedRange<Double>, _ y: ClosedRange<Double>) -> GraphRect {
            let a = point(x.lowerBound, y.lowerBound), b = point(x.upperBound, y.upperBound)
            return .init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        }
        let groups = lanes.enumerated().map { index, lane in
            GraphScene.Group(id: lane.id, frame: box(0...length, laneStart[index]...laneEnd[index]), label: lane.label.map {
                .init($0, center: point(head / 2, (laneStart[index] + laneEnd[index]) / 2))
            })
        }
        let placed = zip(nodes, plan.cells).map { node, cell in
            let frame = GraphRect(center: point(columnAt[cell.x], rowAt[cell.y]), width: node.width, height: node.height)
            return GraphScene.Node(node, origin: .init(x: frame.x, y: frame.y))
        }
        let sides: [Way: GraphSide] = switch plan.input.direction {
        case .right: [.forward: .right, .backward: .left, .across: .bottom, .back: .top]
        case .left: [.forward: .left, .backward: .right, .across: .bottom, .back: .top]
        case .down: [.forward: .bottom, .backward: .top, .across: .right, .back: .left]
        case .up: [.forward: .top, .backward: .bottom, .across: .right, .back: .left]
        }
        let lines: [[GraphPoint]] = runs.enumerated().map { edge, list in
            let (source, target) = plan.ends[edge]
            func at(_ run: Run) -> Double { (run.isAlong ? rowAt : columnAt)[run.line] + run.offset }
            func anchor(_ node: Int, _ run: Run, atLow: Bool) -> GraphPoint {
                let frame = placed[node].frame, side = sides[run.isAlong ? (atLow ? .forward : .backward) : (atLow ? .across : .back)]!
                let line = run.isAlong ? point(0, at(run)) : point(at(run), 0)
                return nodes[node].shape.anchor(on: side, offset: run.isAlong == isHorizontal ? line.y - frame.center.y : line.x - frame.center.x, in: frame)
            }
            let first = list[0], last = list[list.count - 1]
            let from = plan.cells[source], to = plan.cells[target]
            var points = [anchor(source, first, atLow: first.low == (first.isAlong ? from.x : from.y))]
            for (a, b) in zip(list, list.dropFirst()) { points.append(a.isAlong ? point(at(b), at(a)) : point(at(a), at(b))) }
            points.append(anchor(target, last, atLow: last.low == (last.isAlong ? to.x : to.y)))
            return points
        }
        let labels = place(lines, obstacles: placed.map(\.frame) + groups.compactMap { $0.label?.frame })
        return try GraphScene(nodes: placed, groups: groups, edges: plan.input.edges.enumerated().map { index, edge in
            .init(id: edge.id, source: edge.source, target: edge.target, arrows: edge.arrows, sections: GraphSection(polyline: lines[index]).map { [$0] } ?? [], label: labels[index], line: edge.line)
        })
    }

    /// Puts each label beside its line, as near to the start as it is free.
    private func place(_ lines: [[GraphPoint]], obstacles: [GraphRect]) -> [GraphScene.Label?] {
        var taken: [GraphRect] = []
        return lines.enumerated().map { index, points in
            guard let label = plan.input.edges[index].label else { return nil }
            var best: (frame: GraphRect, cost: Double)?
            for (number, (a, b)) in zip(points, points.dropFirst()).enumerated() {
                let isFlat = abs(a.y - b.y) < 1e-6, length = a.distance(to: b), size = isFlat ? label.width : label.height
                guard length > 0 else { continue }
                let near = min(length, size / 2 + (number == 0 ? 5 : 8)), middle = length / 2
                for (order, distance) in [near, middle].enumerated() {
                    let on = a.interpolated(to: b, distance / length)
                    // Above a flat line and right of a steep one, if it is free there.
                    for (other, side) in [1.0, -1].enumerated() {
                        let center = isFlat ? GraphPoint(x: on.x, y: on.y - side * (label.height / 2 + 3)) : .init(x: on.x + side * (label.width / 2 + 5), y: on.y)
                        let frame = GraphRect(center: center, width: label.width, height: label.height)
                        var cost = Double(number) * 2 + Double(order) + Double(other) * 0.5 + (length < size ? 1 : 0)
                        cost += 40 * Double(obstacles.count { $0.intersects(frame) } + taken.count { $0.intersects(frame) })
                        cost += 10 * Double(lines.count { line in zip(line, line.dropFirst()).contains { frame.crosses($0, $1) } })
                        if cost < best?.cost ?? .infinity { best = (frame, cost) }
                    }
                }
            }
            guard let best else { return nil }
            taken.append(best.frame)
            return .init(label.text, frame: best.frame)
        }
    }
}
