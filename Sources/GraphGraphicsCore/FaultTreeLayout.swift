// SPDX-License-Identifier: Apache-2.0

/// An event in a fault tree with the gate that joins its causes.
public struct FaultEvent: Hashable, Sendable, Codable {
    public enum Gate: String, Hashable, Sendable, Codable {
        /// The event happens only when all causes happen.
        case and
        /// One cause is enough.
        case or
    }

    /// A box for an event with causes. Causes that aren't analyzed further are usually circles, with their name as caption.
    public let node: MeasuredNode
    /// The event that this one contributes to. `nil` only for the top event.
    public let parent: NodeID?
    /// Needed for every event with causes.
    public let gate: Gate?
    /// How likely an event without causes is, from 0 to 1.
    public let probability: Double?

    public init(_ node: MeasuredNode, parent: NodeID? = nil, gate: Gate? = nil, probability: Double? = nil) {
        self.node = node
        self.parent = parent
        self.gate = gate
        self.probability = probability
    }
}

/// How likely every event of a fault tree is, if its causes don't depend on each other.
///
/// Compute it before the layout and write the numbers into labels. An event that stands in the tree twice isn't
/// independent of itself, so the result is only an estimate then.
public struct FaultProbabilities: Hashable, Sendable {
    public let probability: [NodeID: Double]

    public init(_ events: [FaultEvent]) throws {
        let (tree, order) = try FaultTreeLayout.tree(events)
        var result = [Double](repeating: 0, count: order.count)
        for index in order.indices.reversed() {
            switch order[index].gate {
            case nil:
                guard let value = order[index].probability, value >= 0, value <= 1 else { throw GraphIssue.invalidProbability(order[index].node.id) }
                result[index] = value
            case .and: result[index] = tree.children[index].reduce(1) { $0 * result[$1] }
            case .or: result[index] = 1 - tree.children[index].reduce(1) { $0 * (1 - result[$1]) }
            }
        }
        probability = Dictionary(uniqueKeysWithValues: zip(order.map(\.node.id), result))
    }
}

/// A fault tree: the top event, below it a gate for its causes, and so on down to the basic events.
///
/// Every gate is a node of its own with the ID `gate/` and the ID of its event.
public struct FaultTreeLayout: GraphLayoutProvider {
    public let causeGap, levelGap: Double
    /// The side of a gate.
    public let gateSize: Double

    public init(causeGap: Double = 18, levelGap: Double = 32, gateSize: Double = 30) {
        self.causeGap = causeGap
        self.levelGap = levelGap
        self.gateSize = gateSize
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "fault-tree", version: "1", options: "causeGap=\(causeGap);levelGap=\(levelGap);gateSize=\(gateSize)")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .nodeShapes, .captions] }

    static func tree(_ events: [FaultEvent]) throws -> (tree: OrderedTree, events: [FaultEvent]) {
        let byID = Dictionary(events.map { ($0.node.id, $0) }) { first, _ in first }
        let tree = try OrderedTree(events.map { .init(try .init(id: $0.node.id, label: "", width: $0.node.footprint.width, height: $0.node.footprint.height), parent: $0.parent) })
        let order = tree.nodes.compactMap { byID[$0.id] }
        for (index, event) in order.enumerated() where (event.gate == nil) != tree.children[index].isEmpty { throw GraphIssue.misplaced(event.node.id) }
        return (tree, order)
    }

    public func layout(_ input: [FaultEvent]) throws -> GraphScene {
        guard [causeGap, levelGap, gateSize].allSatisfy({ $0.isFinite && $0 > 0 }) else { throw GraphIssue.invalidGeometry }
        let (tree, events) = try Self.tree(input)
        let stem = 12.0
        // An event and its gate share one box of the tree. The caption of an event with causes would lie on its line.
        let boxes = try OrderedTree(events.map { event in
            let size = event.node.footprint
            if event.gate != nil, event.node.caption != nil { throw GraphIssue.unsupported(.captions, provider: identity.name, element: .node(event.node.id)) }
            return .init(try .init(id: event.node.id, label: "", width: max(size.width, gateSize), height: size.height + (event.gate == nil ? 0 : stem + gateSize)), parent: event.parent)
        })
        let frames = try TidyTreeLayout(siblingGap: causeGap, subtreeGap: causeGap, levelGap: levelGap).place(boxes).frames
        var nodes: [GraphScene.Node] = [], edges: [GraphScene.Edge] = []
        for (index, event) in events.enumerated() {
            let x = frames[index].center.x, y = frames[index].y, node = event.node
            nodes.append(.init(node, origin: .init(x: x - node.width / 2, y: y)))
            if index > 0 {
                let parent = frames[tree.parent[index]], bend = y - levelGap / 2, gate = GraphRect(x: parent.center.x - gateSize / 2, y: parent.maxY - gateSize, width: gateSize, height: gateSize)
                let shape: GraphNodeShape = events[tree.parent[index]].gate == .and ? .andGate : .orGate
                let start = shape.anchor(on: .bottom, offset: 0, in: gate), aside = abs(start.x - x) < 2 ? start.x - x : 0
                // A shift of a point or less would look like a mistake.
                let end = node.shape.anchor(on: .top, offset: aside, in: .init(x: x - node.width / 2, y: y, width: node.width, height: node.height))
                let points = abs(start.x - x) < 2 ? [start, end] : [start, .init(x: start.x, y: bend), .init(x: x, y: bend), end]
                edges.append(.init(id: tree.edgeID(to: index), source: .node(gateID(events[tree.parent[index]])), target: .node(node.id), sections: GraphSection(polyline: points).map { [$0] } ?? []))
            }
            guard let gate = event.gate else { continue }
            let below = GraphPoint(x: x, y: node.shape.anchor(on: .bottom, offset: 0, in: .init(x: x - node.width / 2, y: y, width: node.width, height: node.height)).y)
            let top = GraphPoint(x: x, y: frames[index].maxY - gateSize)
            nodes.append(.init(try .init(id: gateID(event), label: "", width: gateSize, height: gateSize, shape: gate == .and ? .andGate : .orGate, spokenName: node.name), origin: .init(x: x - gateSize / 2, y: top.y)))
            edges.append(.init(id: .init("gate/" + node.id.rawValue), source: .node(node.id), target: .node(gateID(event)), sections: [.init(start: below, segments: [.line(to: top)])]))
        }
        return try GraphScene(nodes: nodes, edges: edges).movedToOrigin()
    }

    private func gateID(_ event: FaultEvent) -> NodeID { .init("gate/" + event.node.id.rawValue) }
}
