// SPDX-License-Identifier: Apache-2.0
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Places boxes so that their distances on the page match their distances in the network.
///
/// Stress majorization after Gansner, Koren and North, "Graph Drawing by Stress Majorization"
/// (2004), started from classical scaling, so there is no random number: the same input gives
/// the same drawing. Overlaps left by the boxes are pushed apart afterwards.
struct StressPlacement {
    let sizes: [(width: Double, height: Double)]
    /// Pairs of indices, without repeats, and the length that a label on the way needs.
    let links: [(a: Int, b: Int, label: Double)]
    /// Free space between two boxes that are joined, if no label needs more.
    let linkGap: Double
    /// Free space between any two boxes.
    let nodeGap: Double
    /// Members of the same group come closer to each other than the way between them asks for, and others stay farther away.
    var groups: [Int?] = []

    /// The centers. Parts that aren't connected are placed one by one and set side by side.
    func centers() -> [GraphPoint] {
        let count = sizes.count
        var neighbors = [[Int]](repeating: [], count: count), room = [Int: Double]()
        for link in links where link.a != link.b {
            neighbors[link.a].append(link.b)
            neighbors[link.b].append(link.a)
            room[min(link.a, link.b) * count + max(link.a, link.b)] = max(linkGap, link.label)
        }
        var part = [Int](repeating: -1, count: count), parts: [[Int]] = []
        for start in 0..<count where part[start] < 0 {
            var members = [start], next = 0
            part[start] = parts.count
            while next < members.count {
                for other in neighbors[members[next]] where part[other] < 0 {
                    part[other] = parts.count
                    members.append(other)
                }
                next += 1
            }
            parts.append(members.sorted())
        }
        var result = [GraphPoint](repeating: .init(x: 0, y: 0), count: count)
        var boxes: [(members: [Int], frame: GraphRect)] = parts.map { members in
            let placed = connected(members, neighbors: neighbors, room: room)
            for (index, point) in zip(members, placed) { result[index] = point }
            var frame = GraphRect(center: placed[0], width: sizes[members[0]].width, height: sizes[members[0]].height)
            for index in members { frame.formUnion(GraphRect(center: result[index], width: sizes[index].width, height: sizes[index].height)) }
            return (members, frame)
        }
        guard boxes.count > 1 else { return result }
        // The largest part first, then rows about as wide as the whole is high times 1.6.
        boxes = boxes.enumerated().sorted { ($1.element.members.count, $0.offset) < ($0.element.members.count, $1.offset) }.map(\.element)
        let gap = max(nodeGap, linkGap)
        let area = boxes.reduce(0) { $0 + ($1.frame.width + gap) * ($1.frame.height + gap) }
        let limit = max((area * 1.6).squareRoot(), boxes.map(\.frame.width).max() ?? 0)
        var x = 0.0, y = 0.0, row = 0.0
        for box in boxes {
            if x > 0, x + box.frame.width > limit { (x, y, row) = (0, y + row + gap, 0) }
            for index in box.members {
                result[index].x += x - box.frame.x
                result[index].y += y - box.frame.y
            }
            x += box.frame.width + gap
            row = max(row, box.frame.height)
        }
        return result
    }

    private func connected(_ members: [Int], neighbors: [[Int]], room: [Int: Double]) -> [GraphPoint] {
        let count = members.count
        guard count > 1 else { return [.init(x: 0, y: 0)] }
        var local = [Int: Int](minimumCapacity: count)
        for (index, member) in members.enumerated() { local[member] = index }
        let reach = members.map { (sizes[$0].width + sizes[$0].height) / 4 }
        let adjacent = members.map { neighbors[$0].compactMap { local[$0] } }
        // Nodes with many neighbors need longer edges to give each of them room.
        let crowd = adjacent.map { linkGap * 0.18 * max(0, Double($0.count) - 4).squareRoot() }
        var distance = [Double](repeating: 0, count: count * count)
        for start in 0..<count {
            let row = Self.shortest(from: start, adjacent) { a, b in
                let i = min(members[a], members[b]), j = max(members[a], members[b])
                return reach[a] + reach[b] + (room[i * sizes.count + j] ?? linkGap) + crowd[a] + crowd[b]
            }
            for index in 0..<count { distance[start * count + index] = row[index] }
        }
        // Both directions add the same numbers in another order.
        for i in 0..<count { for j in 0..<i { distance[i * count + j] = distance[j * count + i] } }
        if groups.contains(where: { $0 != nil }) {
            for i in 0..<count {
                for j in 0..<count where i != j {
                    let a = groups[members[i]], b = groups[members[j]]
                    distance[i * count + j] *= a == b ? (a == nil ? 1 : 0.75) : 1.25
                }
            }
        }
        var (x, y) = Self.classicalScaling(distance, count)
        for _ in 0..<300 {
            var moved = 0.0
            for i in 0..<count {
                var sumX = 0.0, sumY = 0.0, weights = 0.0
                for j in 0..<count where j != i {
                    let ideal = distance[i * count + j], weight = 1 / (ideal * ideal)
                    let dx = x[i] - x[j], dy = y[i] - y[j], length = max((dx * dx + dy * dy).squareRoot(), 1e-9)
                    sumX += weight * (x[j] + ideal * dx / length)
                    sumY += weight * (y[j] + ideal * dy / length)
                    weights += weight
                }
                let newX = sumX / weights, newY = sumY / weights
                moved = max(moved, abs(newX - x[i]) + abs(newY - y[i]))
                (x[i], y[i]) = (newX, newY)
            }
            if moved < 0.05 { break }
        }
        return separated(members, zip(x, y).map { GraphPoint(x: $0, y: $1) })
    }

    /// Dijkstra's algorithm with a binary heap.
    private static func shortest(from start: Int, _ adjacent: [[Int]], length: (Int, Int) -> Double) -> [Double] {
        var result = [Double](repeating: .infinity, count: adjacent.count)
        var heap: [(Double, Int)] = [(0, start)]
        result[start] = 0
        while let (distance, index) = heap.first {
            let last = heap.removeLast()
            if !heap.isEmpty {
                heap[0] = last
                var i = 0
                while true {
                    var least = i
                    for child in [2 * i + 1, 2 * i + 2] where child < heap.count && heap[child].0 < heap[least].0 { least = child }
                    guard least != i else { break }
                    heap.swapAt(i, least)
                    i = least
                }
            }
            guard distance <= result[index] else { continue }
            for next in adjacent[index] {
                let way = distance + length(index, next)
                guard way < result[next] else { continue }
                result[next] = way
                heap.append((way, next))
                var i = heap.count - 1
                while i > 0, heap[i].0 < heap[(i - 1) / 2].0 {
                    heap.swapAt(i, (i - 1) / 2)
                    i = (i - 1) / 2
                }
            }
        }
        return result
    }

    /// The two strongest directions of the distances. The first one is the x axis, so long networks lie flat.
    private static func classicalScaling(_ distance: [Double], _ count: Int) -> ([Double], [Double]) {
        var matrix = distance.map { -$0 * $0 / 2 }
        let rows = (0..<count).map { i in matrix[(i * count)..<((i + 1) * count)].reduce(0, +) / Double(count) }
        let mean = rows.reduce(0, +) / Double(count)
        for i in 0..<count { for j in 0..<count { matrix[i * count + j] += mean - rows[i] - rows[j] } }
        var axes: [[Double]] = []
        for axis in 0..<2 {
            // An uneven start vector that isn't orthogonal to an axis by accident.
            var vector = (0..<count).map { cos(Double($0 + 1) * (axis == 0 ? 2.399963 : 1.170532)) }
            var value = 0.0
            for _ in 0..<60 {
                for other in axes {
                    let share = zip(vector, other).reduce(0) { $0 + $1.0 * $1.1 }
                    for i in 0..<count { vector[i] -= share * other[i] }
                }
                var product = [Double](repeating: 0, count: count)
                for i in 0..<count {
                    var sum = 0.0
                    for j in 0..<count { sum += matrix[i * count + j] * vector[j] }
                    product[i] = sum
                }
                value = product.reduce(0) { $0 + $1 * $1 }.squareRoot()
                guard value > 1e-9 else { break }
                vector = product.map { $0 / value }
            }
            axes.append(value > 1e-9 ? vector : vector.map { _ in 0 })
        }
        // A sunflower pattern keeps nodes apart that have equal distances to all others.
        let unit = distance.max() ?? 1
        func scaled(_ axis: Int) -> [Double] {
            var spread = 0.0
            for i in 0..<count { for j in 0..<count { spread += axes[axis][i] * matrix[i * count + j] * axes[axis][j] } }
            let scale = max(spread, 0).squareRoot()
            return (0..<count).map { i in
                let angle = Double(i) * 2.399963, radius = 0.05 * unit * (Double(i + 1) / Double(count)).squareRoot()
                return axes[axis][i] * scale + radius * (axis == 0 ? cos(angle) : sin(angle))
            }
        }
        return (scaled(0), scaled(1))
    }

    /// Pushes overlapping boxes apart, along the axis where less is missing.
    private func separated(_ members: [Int], _ start: [GraphPoint]) -> [GraphPoint] {
        var points = start
        func missing(_ i: Int, _ j: Int) -> (x: Double, y: Double) {
            let a = sizes[members[i]], b = sizes[members[j]]
            return ((a.width + b.width) / 2 + nodeGap - abs(points[i].x - points[j].x), (a.height + b.height) / 2 + nodeGap - abs(points[i].y - points[j].y))
        }
        for _ in 0..<400 {
            var clean = true
            for i in points.indices {
                for j in 0..<i {
                    let need = missing(i, j)
                    guard need.x > 1e-6, need.y > 1e-6 else { continue }
                    clean = false
                    if need.x < need.y {
                        let push = (need.x / 2 + 1e-4) * (points[i].x >= points[j].x ? 1 : -1)
                        points[i].x += push
                        points[j].x -= push
                    } else {
                        let push = (need.y / 2 + 1e-4) * (points[i].y >= points[j].y ? 1 : -1)
                        points[i].y += push
                        points[j].y -= push
                    }
                }
            }
            if clean { return points }
        }
        // Rarely, pushes go in circles. Scaling always ends, because no two centers are the same.
        var scale = 1.0
        for i in points.indices {
            for j in 0..<i {
                let need = missing(i, j)
                guard need.x > 1e-6, need.y > 1e-6 else { continue }
                let dx = abs(points[i].x - points[j].x), dy = abs(points[i].y - points[j].y)
                scale = max(scale, min((need.x + dx) / max(dx, 1e-6), (need.y + dy) / max(dy, 1e-6)))
            }
        }
        return points.map { .init(x: $0.x * scale, y: $0.y * scale) }
    }
}
