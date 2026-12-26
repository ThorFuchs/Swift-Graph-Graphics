// SPDX-License-Identifier: Apache-2.0

/// Text the caller measured, in points. Core never measures or changes text.
public struct MeasuredLabel: Hashable, Sendable, Codable {
    public let text: String
    public let width, height: Double

    public init(_ text: String, width: Double, height: Double) {
        self.text = text
        self.width = width
        self.height = height
    }

    var isValid: Bool { GraphRect(x: 0, y: 0, width: width, height: height).isValid }
}

public enum GraphSide: String, Hashable, Sendable, Codable, CaseIterable {
    case top, right, bottom, left
}

/// A fixed attachment point on the border of a node.
public struct GraphPort: Hashable, Sendable, Codable, Identifiable {
    public let id: PortID
    public let side: GraphSide
    /// Distance along the side in points, from the left for top and bottom, from the top for left and right.
    public let offset: Double

    public init(id: PortID, side: GraphSide, offset: Double) {
        self.id = id
        self.side = side
        self.offset = offset
    }

    /// The attachment point on a node placed at `frame`.
    public func anchor(in frame: GraphRect) -> GraphPoint {
        switch side {
        case .top: .init(x: frame.x + offset, y: frame.y)
        case .bottom: .init(x: frame.x + offset, y: frame.maxY)
        case .left: .init(x: frame.x, y: frame.y + offset)
        case .right: .init(x: frame.maxX, y: frame.y + offset)
        }
    }
}

/// A node with the size its content needs, including padding.
public struct MeasuredNode: Hashable, Sendable, Identifiable, Codable {
    public let id: NodeID
    public let label: String
    public let width, height: Double
    public let ports: [GraphPort]
    /// The innermost group that contains the node.
    public let group: GroupID?
    /// An icon before the label. The size has to include ``GraphSymbol/size`` and ``GraphSymbol/spacing``.
    public let symbol: GraphSymbol?
    /// The outline inside the measured box. See ``GraphNodeShape/size(for:height:padding:)``.
    public let shape: GraphNodeShape
    /// How many of the last lines of the label are quiet, such as an owner or an address below a name.
    public let detailLines: Int
    /// Fills the outline when the color has a meaning, such as a kind or a team, in place of ``GraphStyle/nodeFill``.
    /// The label turns black or white where the color of the style would be hard to read. Name the meaning in a ``GraphLegendEntry``.
    public let color: GraphColor?
    /// Text beside or below the outline, for a node that is too small to hold its name. The layout keeps room for it.
    public let caption: MeasuredLabel?
    /// What assistive technologies call the node, when its label and caption don't say enough, such as `Decision, worth 58`.
    public let spokenName: String?

    public init(id: NodeID, label: String, width: Double, height: Double,
                ports: [GraphPort] = [], group: GroupID? = nil, symbol: GraphSymbol? = nil, shape: GraphNodeShape = .box, detailLines: Int = 0,
                color: GraphColor? = nil, caption: MeasuredLabel? = nil, spokenName: String? = nil) throws {
        guard !id.rawValue.isEmpty else { throw GraphIssue.invalidID(id.rawValue) }
        guard GraphRect(x: 0, y: 0, width: width, height: height).isValid, caption?.isValid ?? true else { throw GraphIssue.invalidGeometry }
        var seen = Set<PortID>()
        for port in ports {
            guard !port.id.rawValue.isEmpty, seen.insert(port.id).inserted else { throw GraphIssue.invalidID(port.id.rawValue) }
            let length = port.side == .top || port.side == .bottom ? width : height
            guard port.offset.isFinite, port.offset >= 0, port.offset <= length else {
                throw GraphIssue.invalidPort(port.id, node: id)
            }
        }
        self.id = id
        self.label = label
        self.width = width
        self.height = height
        self.ports = ports
        self.group = group
        self.symbol = symbol
        self.shape = shape
        self.detailLines = max(0, detailLines)
        self.color = color
        self.caption = caption
        self.spokenName = spokenName
    }

    /// The same node in another group or with another width, for layouts that decide about them.
    func placed(in group: GroupID?, width: Double? = nil) throws -> MeasuredNode {
        try .init(id: id, label: label, width: width ?? self.width, height: height, ports: ports, group: group, symbol: symbol, shape: shape,
                  detailLines: detailLines, color: color, caption: caption, spokenName: spokenName)
    }

    /// What the node is called: its label, its caption, or both.
    package var name: String { spokenName ?? [label, caption?.text ?? ""].filter { !$0.isEmpty }.joined(separator: ", ") }

    private enum Key: String, CodingKey { case id, label, width, height, ports, group, symbol, shape, detailLines, color, caption, spokenName }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        try self.init(
            id: values.decode(NodeID.self, forKey: .id),
            label: values.decode(String.self, forKey: .label),
            width: values.decode(Double.self, forKey: .width),
            height: values.decode(Double.self, forKey: .height),
            ports: values.decodeIfPresent([GraphPort].self, forKey: .ports) ?? [],
            group: values.decodeIfPresent(GroupID.self, forKey: .group),
            symbol: values.decodeIfPresent(GraphSymbol.self, forKey: .symbol),
            shape: values.decodeIfPresent(GraphNodeShape.self, forKey: .shape) ?? .box,
            detailLines: values.decodeIfPresent(Int.self, forKey: .detailLines) ?? 0,
            color: values.decodeIfPresent(GraphColor.self, forKey: .color),
            caption: values.decodeIfPresent(MeasuredLabel.self, forKey: .caption),
            spokenName: values.decodeIfPresent(String.self, forKey: .spokenName))
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        try values.encode(id, forKey: .id)
        try values.encode(label, forKey: .label)
        try values.encode(width, forKey: .width)
        try values.encode(height, forKey: .height)
        if !ports.isEmpty { try values.encode(ports, forKey: .ports) }
        try values.encodeIfPresent(group, forKey: .group)
        try values.encodeIfPresent(symbol, forKey: .symbol)
        if shape != .box { try values.encode(shape, forKey: .shape) }
        if detailLines > 0 { try values.encode(detailLines, forKey: .detailLines) }
        try values.encodeIfPresent(color, forKey: .color)
        try values.encodeIfPresent(caption, forKey: .caption)
        try values.encodeIfPresent(spokenName, forKey: .spokenName)
    }

    func port(_ id: PortID) -> GraphPort? { ports.first { $0.id == id } }
}

/// A box or a hull around nodes and other groups.
public struct MeasuredGroup: Hashable, Sendable, Identifiable, Codable {
    public let id: GroupID
    public let parent: GroupID?
    public let label: MeasuredLabel?
    /// Draws the border in this color and the fill in a faint tint of it, or `nil` for the colors of the style.
    public let color: GraphColor?

    public init(id: GroupID, parent: GroupID? = nil, label: MeasuredLabel? = nil, color: GraphColor? = nil) {
        self.id = id
        self.parent = parent
        self.label = label
        self.color = color
    }
}

/// Which ends of an edge carry an arrowhead. Independent of source and target.
public enum GraphArrows: String, Hashable, Sendable, Codable {
    case none, forward, backward, both

    public var atStart: Bool { self == .backward || self == .both }
    public var atEnd: Bool { self == .forward || self == .both }
}

public struct MeasuredEdge: Hashable, Sendable, Identifiable, Codable {
    public let id: EdgeID
    public let source, target: GraphEndpoint
    public let arrows: GraphArrows
    public let label: MeasuredLabel?
    /// Orders the layout but is never drawn, hit or announced.
    public let isConstraint: Bool
    /// How the edge is drawn, or `nil` for the line of the style.
    public let line: GraphLine?

    public init(id: EdgeID, source: GraphEndpoint, target: GraphEndpoint, arrows: GraphArrows = .forward,
                label: MeasuredLabel? = nil, isConstraint: Bool = false, line: GraphLine? = nil) {
        self.id = id
        self.source = source
        self.target = target
        self.arrows = arrows
        self.label = label
        self.isConstraint = isConstraint
        self.line = line
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: values.decode(EdgeID.self, forKey: .id),
            source: values.decode(GraphEndpoint.self, forKey: .source),
            target: values.decode(GraphEndpoint.self, forKey: .target),
            arrows: values.decodeIfPresent(GraphArrows.self, forKey: .arrows) ?? .forward,
            label: values.decodeIfPresent(MeasuredLabel.self, forKey: .label),
            isConstraint: values.decodeIfPresent(Bool.self, forKey: .isConstraint) ?? false,
            line: values.decodeIfPresent(GraphLine.self, forKey: .line))
    }
}

/// The way a layered layout or a tree grows.
public enum GraphDirection: String, Hashable, Sendable, Codable, CaseIterable {
    case down, up, right, left
}

/// Validated input for a layout provider. Cycles, parallel edges, loops and isolated nodes are ordinary input.
///
/// Decodes the format of `Examples/control-flow.json`. Sizes are in points.
public struct MeasuredGraph: Hashable, Sendable, Codable {
    public let name: String
    public let direction: GraphDirection
    public let nodes: [MeasuredNode]
    public let groups: [MeasuredGroup]
    public let edges: [MeasuredEdge]

    public init(name: String = "", direction: GraphDirection = .down, nodes: [MeasuredNode],
                groups: [MeasuredGroup] = [], edges: [MeasuredEdge] = []) throws {
        try validateTopology(
            nodes: nodes, groups: groups.map { ($0.id, $0.parent) },
            edges: edges.map { ($0.id, $0.source, $0.target) })
        guard groups.allSatisfy({ $0.label?.isValid ?? true }), edges.allSatisfy({ $0.label?.isValid ?? true && $0.line?.isValid ?? true }) else {
            throw GraphIssue.invalidGeometry
        }
        self.name = name
        self.direction = direction
        self.nodes = nodes
        self.groups = groups
        self.edges = edges
    }

    private enum Key: String, CodingKey { case name, direction, units, nodes, groups, edges }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        let units = try values.decodeIfPresent(String.self, forKey: .units) ?? "pt"
        guard units == "pt" else {
            throw DecodingError.dataCorruptedError(forKey: .units, in: values, debugDescription: "Sizes must be in pt")
        }
        try self.init(
            name: values.decodeIfPresent(String.self, forKey: .name) ?? "",
            direction: values.decodeIfPresent(GraphDirection.self, forKey: .direction) ?? .down,
            nodes: values.decode([MeasuredNode].self, forKey: .nodes),
            groups: values.decodeIfPresent([MeasuredGroup].self, forKey: .groups) ?? [],
            edges: values.decodeIfPresent([MeasuredEdge].self, forKey: .edges) ?? [])
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        try values.encode(name, forKey: .name)
        try values.encode(direction, forKey: .direction)
        try values.encode("pt", forKey: .units)
        try values.encode(nodes, forKey: .nodes)
        if !groups.isEmpty { try values.encode(groups, forKey: .groups) }
        try values.encode(edges, forKey: .edges)
    }

    /// The features this graph asks for, each with the first element that needs it.
    public var requiredFeatures: [GraphFeature: GraphElementID?] {
        var result: [GraphFeature: GraphElementID?] = [.measuredSizes: nodes.first.map { .node($0.id) }]
        func need(_ feature: GraphFeature, _ element: GraphElementID) {
            if result[feature] == nil { result[feature] = .some(element) }
        }
        if let node = nodes.first(where: { $0.shape != .box }) { need(.nodeShapes, .node(node.id)) }
        if let node = nodes.first(where: { $0.caption != nil }) { need(.captions, .node(node.id)) }
        for group in groups {
            need(.groups, .group(group.id))
            if group.parent != nil { need(.nestedGroups, .group(group.id)) }
            if group.label != nil { need(.groupLabels, .group(group.id)) }
        }
        struct Pair: Hashable { let a, b: GraphElementID }
        var pairs = Set<Pair>()
        for edge in edges {
            let id = GraphElementID.edge(edge.id)
            for endpoint in [edge.source, edge.target] {
                switch endpoint {
                case .group: need(.groupEndpoints, id)
                case .node(_, port: .some): need(.ports, id)
                case .node: break
                }
            }
            if edge.isConstraint { need(.constraints, id) }
            if edge.label != nil { need(.edgeLabels, id) }
            if edge.source.element == edge.target.element { need(.selfLoops, id) }
            if !pairs.insert(.init(a: edge.source.element, b: edge.target.element)).inserted { need(.parallelEdges, id) }
        }
        return result
    }
}

/// Checks shared by input graphs and scenes: limits, unique IDs, references, acyclic groups.
func validateTopology(nodes: [MeasuredNode], groups: [(GroupID, GroupID?)],
                      edges: [(EdgeID, GraphEndpoint, GraphEndpoint)]) throws {
    guard nodes.count <= GraphLimits.nodes, edges.count <= GraphLimits.edges, groups.count <= GraphLimits.groups else {
        throw GraphIssue.tooLarge
    }
    var parents: [GroupID: GroupID?] = [:]
    for (id, parent) in groups {
        guard !id.rawValue.isEmpty, parents.updateValue(parent, forKey: id) == nil else { throw GraphIssue.invalidID(id.rawValue) }
    }
    var settled = Set<GroupID>()
    for (id, parent) in groups {
        if let parent, parents[parent] == nil { throw GraphIssue.missingGroup(parent) }
        var path = Set<GroupID>()
        var current: GroupID? = id
        while let group = current, !settled.contains(group) {
            guard path.insert(group).inserted else { throw GraphIssue.groupCycle(group) }
            current = parents[group] ?? nil
        }
        settled.formUnion(path)
    }
    var ports: [NodeID: Set<PortID>] = [:]
    for node in nodes {
        guard ports.updateValue(Set(node.ports.map(\.id)), forKey: node.id) == nil else {
            throw GraphIssue.invalidID(node.id.rawValue)
        }
        if let group = node.group, parents[group] == nil { throw GraphIssue.missingGroup(group) }
    }
    var edgeIDs = Set<EdgeID>()
    for (id, source, target) in edges {
        guard !id.rawValue.isEmpty, edgeIDs.insert(id).inserted else { throw GraphIssue.invalidID(id.rawValue) }
        for endpoint in [source, target] {
            switch endpoint {
            case .group(let group):
                guard parents[group] != nil else { throw GraphIssue.missingGroup(group) }
            case .node(let node, let port):
                guard let known = ports[node] else { throw GraphIssue.missingNode(node) }
                if let port, !known.contains(port) { throw GraphIssue.missingPort(port, node: node) }
            }
        }
    }
}
