// SPDX-License-Identifier: Apache-2.0

/// Places a network so that nodes with a short way between them stand close together.
///
/// Position, distance and direction on the page have no meaning of their own. The result has no
/// randomness: equal input gives an equal drawing. Unconnected parts stand side by side.
public struct ForceNetworkLayout: GraphLayoutProvider {
    /// Free space along an edge and between any two boxes.
    public let edgeLength, nodeGap: Double

    public init(edgeLength: Double = 48, nodeGap: Double = 16) {
        self.edgeLength = edgeLength
        self.nodeGap = nodeGap
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "force-network", version: "1", options: "edgeLength=\(edgeLength);nodeGap=\(nodeGap)")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .edgeLabels, .parallelEdges, .selfLoops, .cycles, .nodeShapes] }

    public func layout(_ input: MeasuredGraph) throws -> GraphScene {
        try requireCapabilities(for: input)
        return try ClusteredNetworkLayout(edgeLength: edgeLength, nodeGap: nodeGap).layout(input)
    }
}

/// A network with groups as boxes: every group is placed for itself, then groups and free nodes
/// are placed like ``ForceNetworkLayout`` does it.
///
/// Groups never overlap and hold exactly their own nodes, also when nested. Edges may end at a
/// group. An edge between a group and its own content has no route and is reported.
public struct ClusteredNetworkLayout: GraphLayoutProvider {
    public let edgeLength, nodeGap: Double
    /// Space between the border of a group and its content.
    public let groupPadding: Double

    public init(edgeLength: Double = 48, nodeGap: Double = 16, groupPadding: Double = 16) {
        self.edgeLength = edgeLength
        self.nodeGap = nodeGap
        self.groupPadding = groupPadding
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "clustered-network", version: "1", options: "edgeLength=\(edgeLength);nodeGap=\(nodeGap);groupPadding=\(groupPadding)")
    }

    public var capabilities: Set<GraphFeature> {
        [.measuredSizes, .groups, .nestedGroups, .groupLabels, .groupEndpoints, .edgeLabels, .parallelEdges, .selfLoops, .cycles, .nodeShapes]
    }

    /// What stands in one box: a node or a whole group.
    private enum Item: Hashable { case node(Int), group(Int) }

    public func layout(_ input: MeasuredGraph) throws -> GraphScene {
        guard [edgeLength, nodeGap, groupPadding].allSatisfy({ $0.isFinite && $0 >= 0 }), edgeLength > 0 else { throw GraphIssue.invalidGeometry }
        try requireCapabilities(for: input)
        try input.requireNetworkSize()
        let nodeIndex = Dictionary(uniqueKeysWithValues: input.nodes.enumerated().map { ($1.id, $0) })
        let groupIndex = Dictionary(uniqueKeysWithValues: input.groups.enumerated().map { ($1.id, $0) })
        let parents = input.groups.map { $0.parent.flatMap { groupIndex[$0] } }
        /// The content of each group, and of the page at the end.
        var content = [[Item]](repeating: [], count: input.groups.count + 1)
        let page = input.groups.count
        for (index, node) in input.nodes.enumerated() { content[node.group.flatMap { groupIndex[$0] } ?? page].append(.node(index)) }
        for (index, parent) in parents.enumerated() { content[parent ?? page].append(.group(index)) }

        /// From the element itself out to the page.
        func path(_ endpoint: GraphEndpoint) -> [(item: Item, container: Int)] {
            var result: [(Item, Int)] = []
            var next: Int?
            switch endpoint {
            case .node(let id, _):
                guard let index = nodeIndex[id] else { return [] }
                next = input.nodes[index].group.flatMap { groupIndex[$0] }
                result.append((.node(index), next ?? page))
            case .group(let id): next = groupIndex[id]
            }
            while let group = next {
                next = parents[group]
                result.append((.group(group), next ?? page))
            }
            return result
        }
        // An edge pulls at the two items of the innermost box that holds both of its ends.
        struct Link: Hashable { let a, b: Item }
        var links = [[Link]](repeating: [], count: content.count), labels = [[Link: Double]](repeating: [:], count: content.count)
        for edge in input.edges {
            let source = path(edge.source), target = path(edge.target)
            guard let (a, b) = source.lazy.compactMap({ a in target.first { $0.container == a.container }.map { (a, $0) } }).first, a.item != b.item else { continue }
            // Both directions between two items count as one link. The longest label decides how long it is.
            let back = Link(a: b.item, b: a.item), link = labels[a.container][back] == nil ? Link(a: a.item, b: b.item) : back
            if labels[a.container][link] == nil { links[a.container].append(link) }
            labels[a.container][link] = max(labels[a.container][link] ?? 0, edge.label.map { $0.width + 24 } ?? 0)
        }

        // Inner groups first, so that a group knows its size before it is placed.
        var depth = [Int](repeating: 0, count: content.count)
        for index in parents.indices {
            var next = parents[index]
            while let group = next { (depth[index], next) = (depth[index] + 1, parents[group]) }
        }
        depth[page] = -1
        var sizes = [(width: Double, height: Double)](repeating: (0, 0), count: content.count)
        /// Centers relative to the center of the containing box's content.
        var centers = [Item: GraphPoint]()
        func size(_ item: Item) -> (width: Double, height: Double) {
            switch item {
            case .node(let index): (input.nodes[index].width, input.nodes[index].height)
            case .group(let index): sizes[index]
            }
        }
        for container in content.indices.sorted(by: { (depth[$1], $0) < (depth[$0], $1) }) {
            let items = content[container]
            var bounds: GraphRect?
            if !items.isEmpty {
                let position = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($1, $0) })
                let placed = StressPlacement(
                    sizes: items.map(size), links: links[container].compactMap { link in
                        position[link.a].flatMap { a in position[link.b].map { (a, $0, labels[container][link] ?? 0) } }
                    },
                    linkGap: edgeLength, nodeGap: nodeGap).centers()
                for (item, center) in zip(items, placed) {
                    let frame = GraphRect(center: center, width: size(item).width, height: size(item).height)
                    if bounds == nil { bounds = frame } else { bounds!.formUnion(frame) }
                }
                for (item, center) in zip(items, placed) {
                    centers[item] = .init(x: center.x - (bounds?.center.x ?? 0), y: center.y - (bounds?.center.y ?? 0))
                }
            }
            guard container != page else { continue }
            let label = input.groups[container].label
            sizes[container] = (max(bounds?.width ?? 0, label?.width ?? 0) + 2 * groupPadding,
                                (bounds?.height ?? 0) + (label.map { $0.height + 8 } ?? 0) + 2 * groupPadding)
        }

        /// Absolute centers of all items, from the page inward.
        func resolved(_ centers: [Item: GraphPoint]) -> [Item: GraphPoint] {
            var result: [Item: GraphPoint] = [:]
            var pending = [(page, GraphPoint(x: 0, y: 0))]
            while let (container, origin) = pending.popLast() {
                for item in content[container] {
                    let center = centers[item] ?? .init(x: 0, y: 0)
                    let absolute = GraphPoint(x: origin.x + center.x, y: origin.y + center.y)
                    result[item] = absolute
                    if case .group(let group) = item {
                        // The title takes the top of the box.
                        let title = input.groups[group].label.map { $0.height + 8 } ?? 0
                        pending.append((group, .init(x: absolute.x, y: absolute.y + title / 2)))
                    }
                }
            }
            return result
        }
        mirror(input, content: content, parents: parents, page: page, depth: depth, path: path, centers: &centers, resolved: resolved)

        let placed = resolved(centers)
        let frames = input.nodes.indices.map { GraphRect(center: placed[.node($0)] ?? .init(x: 0, y: 0), width: input.nodes[$0].width, height: input.nodes[$0].height) }
        let groups = input.groups.enumerated().map { index, group in
            let frame = GraphRect(center: placed[.group(index)] ?? .init(x: 0, y: 0), width: sizes[index].width, height: sizes[index].height)
            return GraphScene.Group(id: group.id, parent: group.parent, frame: frame, label: group.label.map {
                .init($0.text, frame: .init(x: frame.x + groupPadding, y: frame.y + groupPadding * 0.6, width: $0.width, height: $0.height))
            })
        }
        return try GraphScene(network: input, frames: frames, groups: groups)
    }

    /// Mirrors the content of groups where that shortens the edges that leave them. Sizes stay the same.
    private func mirror(_ input: MeasuredGraph, content: [[Item]], parents: [Int?], page: Int, depth: [Int], path: (GraphEndpoint) -> [(item: Item, container: Int)],
                        centers: inout [Item: GraphPoint], resolved: ([Item: GraphPoint]) -> [Item: GraphPoint]) {
        guard page > 0 else { return }
        var leaving = [[(inner: Item, outer: Item)]](repeating: [], count: page)
        for edge in input.edges {
            let source = path(edge.source), target = path(edge.target)
            guard let a = source.first?.item, let b = target.first?.item else { continue }
            let inSource = Set(source.dropFirst().map(\.item)), inTarget = Set(target.dropFirst().map(\.item))
            for item in inSource.symmetricDifference(inTarget) {
                guard case .group(let group) = item else { continue }
                leaving[group].append(inSource.contains(item) ? (a, b) : (b, a))
            }
        }
        for _ in 0..<2 {
            for group in (0..<page).sorted(by: { (depth[$0], $0) < (depth[$1], $1) }) where content[group].count > 1 && !leaving[group].isEmpty {
                let places = resolved(centers)
                guard let middle = places[.group(group)] else { continue }
                let title = (input.groups[group].label.map { $0.height + 8 } ?? 0) / 2
                func length(_ flipX: Bool, _ flipY: Bool) -> Double {
                    leaving[group].reduce(0) { sum, link in
                        guard var p = places[link.inner], let q = places[link.outer] else { return sum }
                        if flipX { p.x = 2 * middle.x - p.x }
                        if flipY { p.y = 2 * (middle.y + title) - p.y }
                        return sum + p.distance(to: q)
                    }
                }
                let options = [(false, false), (true, false), (false, true), (true, true)].map { (flip: $0, length: length($0.0, $0.1)) }
                guard let best = options.min(by: { $0.length < $1.length }), best.length < options[0].length - 1 else { continue }
                for item in content[group] {
                    guard let center = centers[item] else { continue }
                    centers[item] = .init(x: best.flip.0 ? -center.x : center.x, y: best.flip.1 ? -center.y : center.y)
                }
            }
        }
    }
}
