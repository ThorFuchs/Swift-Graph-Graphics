// SPDX-License-Identifier: Apache-2.0

/// Placed and routed geometry, ready to draw. The same value feeds SwiftUI, PDF and SVG.
///
/// Coordinates are points with y down. They may be negative. ``bounds`` covers all content.
/// A scene holds no fonts, no selection and no colors but those that the caller gives an edge, so changing the style
/// never needs a layout.
public struct GraphScene: Hashable, Sendable {
    public struct Node: Hashable, Sendable, Identifiable, Codable {
        public let value: MeasuredNode
        public let origin: GraphPoint
        public var id: NodeID { value.id }
        public var frame: GraphRect { .init(x: origin.x, y: origin.y, width: value.width, height: value.height) }

        public init(_ value: MeasuredNode, origin: GraphPoint) {
            self.value = value
            self.origin = origin
        }
    }

    public struct Group: Hashable, Sendable, Identifiable, Codable {
        public let id: GroupID
        public let parent: GroupID?
        public let frame: GraphRect
        public let label: Label?

        public init(id: GroupID, parent: GroupID? = nil, frame: GraphRect, label: Label? = nil) {
            self.id = id
            self.parent = parent
            self.frame = frame
            self.label = label
        }
    }

    /// Text placed in a box of the measured size.
    public struct Label: Hashable, Sendable, Codable {
        public let text: String
        public let frame: GraphRect

        public init(_ text: String, frame: GraphRect) {
            self.text = text
            self.frame = frame
        }

        public init(_ label: MeasuredLabel, center: GraphPoint) {
            self.init(label.text, frame: .init(center: center, width: label.width, height: label.height))
        }
    }

    public struct Edge: Hashable, Sendable, Identifiable, Codable {
        public let id: EdgeID
        public let source, target: GraphEndpoint
        public let arrows: GraphArrows
        /// Empty for a constraint, or with a ``GraphDiagnostic/Code/missingRoute`` diagnostic.
        public let sections: [GraphSection]
        public let label: Label?
        public let isConstraint: Bool
        /// How the edge is drawn, or `nil` for the line of the style.
        public let line: GraphLine?

        public init(id: EdgeID, source: GraphEndpoint, target: GraphEndpoint, arrows: GraphArrows = .none,
                    sections: [GraphSection], label: Label? = nil, isConstraint: Bool = false, line: GraphLine? = nil) {
            self.id = id
            self.source = source
            self.target = target
            self.arrows = arrows
            self.sections = sections
            self.label = label
            self.isConstraint = isConstraint
            self.line = line
        }

        /// A prepared polyline between two nodes.
        public init(id: EdgeID, source: NodeID, target: NodeID, arrows: GraphArrows = .none, points: [GraphPoint], line: GraphLine? = nil) {
            self.init(id: id, source: .node(source), target: .node(target), arrows: arrows,
                      sections: GraphSection(polyline: points).map { [$0] } ?? [], line: line)
        }
    }

    /// In reading order: preorder for trees, input order for graphs.
    public let nodes: [Node]
    /// Parents before children.
    public let groups: [Group]
    public let edges: [Edge]
    public let diagnostics: [GraphDiagnostic]
    /// The smallest box around all visible content, without stroke widths. Zero for an empty scene.
    public let bounds: GraphRect

    public var width: Double { bounds.width }
    public var height: Double { bounds.height }

    /// Checks limits, identities, references and every coordinate.
    ///
    /// A visible edge without a route is an error unless `diagnostics` reports it as missing.
    public init(nodes: [Node], groups: [Group] = [], edges: [Edge], diagnostics: [GraphDiagnostic] = []) throws {
        try validateTopology(nodes: nodes.map(\.value), groups: groups.map { ($0.id, $0.parent) },
                             edges: edges.map { ($0.id, $0.source, $0.target) })
        var bounds: GraphRect?
        func include(_ rect: GraphRect) throws {
            guard rect.isValid else { throw GraphIssue.invalidGeometry }
            if bounds == nil { bounds = rect } else { bounds!.formUnion(rect) }
        }
        for node in nodes { try include(node.frame) }
        for group in groups {
            try include(group.frame)
            if let label = group.label { try include(label.frame) }
        }
        let reported = Set(diagnostics.filter { $0.code == .missingRoute }.compactMap(\.element))
        var remaining = GraphLimits.routePoints
        for edge in edges {
            guard edge.line?.isValid ?? true else { throw GraphIssue.invalidGeometry }
            if edge.sections.isEmpty {
                guard edge.isConstraint || reported.contains(GraphElementID.edge(edge.id).description) else {
                    throw GraphIssue.invalidGeometry
                }
            }
            for section in edge.sections {
                guard !section.segments.isEmpty else { throw GraphIssue.invalidGeometry }
                let points = section.allPoints
                guard points.count <= remaining else { throw GraphIssue.tooLarge }
                remaining -= points.count
                for point in points {
                    guard point.isValid else { throw GraphIssue.invalidGeometry }
                    if !edge.isConstraint {
                        if bounds == nil { bounds = .init(x: point.x, y: point.y, width: 0, height: 0) }
                        bounds!.formUnion(point)
                    }
                }
            }
            if let label = edge.label, !edge.isConstraint { try include(label.frame) }
        }
        var ordered: [Group] = []
        var children: [GroupID?: [Group]] = [:]
        for group in groups { children[group.parent, default: []].append(group) }
        var pending = Array((children[nil] ?? []).reversed())
        while let group = pending.popLast() {
            ordered.append(group)
            pending.append(contentsOf: (children[group.id] ?? []).reversed())
        }
        self.nodes = nodes
        self.groups = ordered
        self.edges = edges
        self.diagnostics = diagnostics
        self.bounds = bounds ?? .init(x: 0, y: 0, width: 0, height: 0)
    }
}

/// Prepared geometry round-trips through JSON. Decoding runs the same validation as the initializer.
extension GraphScene: Codable {
    private enum Key: String, CodingKey { case nodes, groups, edges, diagnostics }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        try self.init(
            nodes: values.decode([Node].self, forKey: .nodes),
            groups: values.decodeIfPresent([Group].self, forKey: .groups) ?? [],
            edges: values.decode([Edge].self, forKey: .edges),
            diagnostics: values.decodeIfPresent([GraphDiagnostic].self, forKey: .diagnostics) ?? [])
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        try values.encode(nodes, forKey: .nodes)
        try values.encode(groups, forKey: .groups)
        try values.encode(edges, forKey: .edges)
        try values.encode(diagnostics, forKey: .diagnostics)
    }
}
