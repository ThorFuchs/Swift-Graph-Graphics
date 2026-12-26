// SPDX-License-Identifier: Apache-2.0

/// Why input or geometry was rejected. Nothing is dropped or repaired silently.
public enum GraphIssue: Error, Equatable, Sendable {
    /// A number is not finite, a size is not positive, or a route is empty.
    case invalidGeometry
    /// An identifier is empty or used twice in its kind.
    case invalidID(String)
    case missingNode(NodeID)
    case missingGroup(GroupID)
    case missingPort(PortID, node: NodeID)
    /// The input exceeds a limit in ``GraphLimits``.
    case tooLarge
    /// Groups contain each other.
    case groupCycle(GroupID)
    /// A port lies outside its side.
    case invalidPort(PortID, node: NodeID)

    // Trees
    case emptyTree
    case multipleRoots(NodeID, NodeID)
    /// A node is listed under two parents: the input is a DAG or a general graph.
    case multipleParents(NodeID)
    /// The node lies on a cycle, or below one, and has no path to a root.
    case cycle(NodeID)
    /// A side was chosen for a node that is not a child of the root.
    case notABranch(NodeID)

    // Networks
    /// The node has no way to the root of a radial network.
    case unreachable(NodeID)
    /// The node has no rank, or two.
    case invalidRank(NodeID)
    /// The steps don't form one line: this node branches, joins, or lies apart.
    case notAChain(NodeID)
    /// The steps don't form one circle: this node has no way on, or more than one, or lies apart.
    case notACycle(NodeID)
    /// More than two matches lead to this one, or two to the same side of it.
    case crowdedMatch(GroupID)
    /// An assistant has reports of their own.
    case assistantWithReports(NodeID)
    /// The person is their own ancestor or partner, or is a child in two families.
    case invalidFamily(NodeID)
    /// The edge joins two nodes in the same column of a two-column network.
    case sameSide(EdgeID)
    /// The probabilities after this chance don't add up to 1, or one of them is missing or lies outside of 0...1.
    case invalidProbability(NodeID)
    /// The node has a kind that doesn't fit its place, such as a result with branches or a gate without inputs.
    case misplaced(NodeID)
    /// The node belongs to no lane.
    case noLane(NodeID)

    // Providers
    /// The provider can't honor a feature of the input.
    case unsupported(GraphFeature, provider: String, element: GraphElementID?)
    /// The provider failed or returned a result that contradicts the input.
    case provider(String, message: String)
}

/// Bounds on the work a scene or a layout accepts.
public enum GraphLimits {
    public static let nodes = 5_000
    public static let edges = 10_000
    public static let groups = 1_000
    /// Control and end points of every route in a scene.
    public static let routePoints = 100_000
    /// The largest coordinate magnitude and extent, in points.
    public static let coordinate = 1_000_000.0
}

/// A finding that leaves the scene usable. Show or log it, it is part of the result.
public struct GraphDiagnostic: Hashable, Sendable, Codable {
    public enum Code: String, Sendable, Codable {
        /// The provider returned no route for a visible edge.
        case missingRoute
        /// Two boxes that must be disjoint overlap.
        case overlap
        /// A provider warning, passed on verbatim.
        case providerWarning
        /// An input wish that the provider approximated.
        case approximated
    }

    public let code: Code
    /// The affected element as text, such as `edge e3`.
    public let element: String?
    public let message: String

    public init(_ code: Code, element: GraphElementID? = nil, message: String) {
        self.code = code
        self.element = element?.description
        self.message = message
    }
}

/// What an input can ask of a layout.
public enum GraphFeature: String, Hashable, Sendable, Codable, CaseIterable {
    case groups, nestedGroups, groupEndpoints
    case ports, edgeLabels, groupLabels
    case parallelEdges, selfLoops, cycles
    /// Edges that order the layout and are never drawn.
    case constraints
    case direction
    /// Node boxes keep the size the caller measured.
    case measuredSizes
    /// Lines end at the outline of a node that isn't a plain box.
    case nodeShapes
    /// Text beside or below the outline of a node.
    case captions
}
