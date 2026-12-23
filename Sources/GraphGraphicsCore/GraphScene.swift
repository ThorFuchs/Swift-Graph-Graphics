// SPDX-License-Identifier: Apache-2.0

public enum GraphIssue: Error, Equatable, Sendable {
    case invalidGeometry
    case invalidID(String)
    case missingNode(String)
    case invalidTree
    case tooLarge
}

/// Coordinates in points relative to the upper left of the scene.
public struct GraphPoint: Equatable, Sendable {
    public let x, y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct MeasuredNode: Equatable, Sendable, Identifiable {
    public let id, label: String
    public let width, height: Double

    public init(id: String, label: String, width: Double, height: Double) throws {
        guard !id.isEmpty else { throw GraphIssue.invalidID(id) }
        guard width.isFinite, height.isFinite, width > 0, height > 0 else {
            throw GraphIssue.invalidGeometry
        }
        self.id = id
        self.label = label
        self.width = width
        self.height = height
    }
}

/// Initial subset for prepared polylines and indented trees.
public struct GraphScene: Equatable, Sendable {
    public struct Node: Equatable, Sendable, Identifiable {
        public let value: MeasuredNode
        public let origin: GraphPoint
        public var id: String { value.id }

        public init(_ value: MeasuredNode, origin: GraphPoint) {
            self.value = value
            self.origin = origin
        }
    }

    public struct Edge: Equatable, Sendable, Identifiable {
        public let id, source, target: String
        public let points: [GraphPoint]

        public init(id: String, source: String, target: String, points: [GraphPoint]) {
            self.id = id
            self.source = source
            self.target = target
            self.points = points
        }
    }

    public let nodes: [Node]
    public let edges: [Edge]
    public let width, height: Double

    public init(nodes: [Node], edges: [Edge]) throws {
        guard nodes.count <= 5_000, edges.count <= 10_000 else { throw GraphIssue.tooLarge }
        var nodeIDs = Set<String>()
        var edgeIDs = Set<String>()
        var width = 0.0
        var height = 0.0
        func include(_ point: GraphPoint) throws {
            guard point.x.isFinite, point.y.isFinite, point.x >= 0, point.y >= 0 else {
                throw GraphIssue.invalidGeometry
            }
            width = max(width, point.x)
            height = max(height, point.y)
        }
        for node in nodes {
            guard nodeIDs.insert(node.id).inserted else { throw GraphIssue.invalidID(node.id) }
            try include(node.origin)
            try include(.init(x: node.origin.x + node.value.width, y: node.origin.y + node.value.height))
        }
        var remaining = 100_000
        for edge in edges {
            guard !edge.id.isEmpty, edgeIDs.insert(edge.id).inserted else { throw GraphIssue.invalidID(edge.id) }
            guard nodeIDs.contains(edge.source) else { throw GraphIssue.missingNode(edge.source) }
            guard nodeIDs.contains(edge.target) else { throw GraphIssue.missingNode(edge.target) }
            guard edge.points.count >= 2 else { throw GraphIssue.invalidGeometry }
            guard edge.points.count <= remaining else { throw GraphIssue.tooLarge }
            remaining -= edge.points.count
            for point in edge.points { try include(point) }
        }
        self.nodes = nodes
        self.edges = edges
        self.width = width
        self.height = height
    }
}

/// Each adapter specifies its admitted input and returns the same scene type.
public protocol GraphLayoutProvider: Sendable {
    associatedtype Input: Sendable
    func layout(_ input: Input) throws -> GraphScene
}
