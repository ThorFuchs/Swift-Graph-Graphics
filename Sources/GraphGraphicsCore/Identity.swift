// SPDX-License-Identifier: Apache-2.0

/// A caller-owned identifier. The type parameter keeps node, edge, group and port
/// identifiers apart at compile time. Providers must return the same values.
public struct GraphID<Kind>: Hashable, Sendable, Codable, Comparable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String

    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    public var description: String { rawValue }
}

public enum NodeKind {}
public enum EdgeKind {}
public enum GroupKind {}
public enum PortKind {}

public typealias NodeID = GraphID<NodeKind>
public typealias EdgeID = GraphID<EdgeKind>
public typealias GroupID = GraphID<GroupKind>
/// Unique within its node.
public typealias PortID = GraphID<PortKind>

/// Any element of a graph or scene, for selection, diagnostics and semantic export.
public enum GraphElementID: Hashable, Sendable, CustomStringConvertible {
    case node(NodeID)
    case edge(EdgeID)
    case group(GroupID)
    /// An entry of the legend, by its position. It is drawn but can't be selected.
    case legend(Int)

    public var description: String {
        switch self {
        case .node(let id): "node \(id)"
        case .edge(let id): "edge \(id)"
        case .group(let id): "group \(id)"
        case .legend(let index): "legend \(index)"
        }
    }
}

/// Where an edge attaches. A group endpoint is never replaced by one of its nodes.
///
/// Encoded as a string for a plain node, otherwise as `{"node": …, "port": …}` or `{"group": …}`.
public enum GraphEndpoint: Hashable, Sendable, Codable {
    case node(NodeID, port: PortID? = nil)
    case group(GroupID)

    private enum Key: String, CodingKey { case node, port, group }

    public init(from decoder: any Decoder) throws {
        if let id = try? decoder.singleValueContainer().decode(NodeID.self) {
            self = .node(id)
            return
        }
        let values = try decoder.container(keyedBy: Key.self)
        let node = try values.decodeIfPresent(NodeID.self, forKey: .node)
        let port = try values.decodeIfPresent(PortID.self, forKey: .port)
        let group = try values.decodeIfPresent(GroupID.self, forKey: .group)
        switch (node, port, group) {
        case (let node?, let port, nil): self = .node(node, port: port)
        case (nil, nil, let group?): self = .group(group)
        default:
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath, debugDescription: "An endpoint is a node with an optional port, or a group"))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case .node(let id, nil):
            var container = encoder.singleValueContainer()
            try container.encode(id)
        case .node(let id, let port?):
            var container = encoder.container(keyedBy: Key.self)
            try container.encode(id, forKey: .node)
            try container.encode(port, forKey: .port)
        case .group(let id):
            var container = encoder.container(keyedBy: Key.self)
            try container.encode(id, forKey: .group)
        }
    }

    public var nodeID: NodeID? {
        if case .node(let id, _) = self { id } else { nil }
    }

    public var element: GraphElementID {
        switch self {
        case .node(let id, _): .node(id)
        case .group(let id): .group(id)
        }
    }
}
