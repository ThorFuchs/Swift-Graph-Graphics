// SPDX-License-Identifier: Apache-2.0
#if Graphviz
import Foundation
import GraphGraphicsCore
import GraphViz

/// Places and routes a ``MeasuredGraph`` with one of Graphviz's engines.
///
/// Graphviz gets empty boxes with generated names, so it never sees or measures text, and the
/// scene carries the caller's identifiers and labels. The engine is always the one chosen here.
///
/// An engine that can't honor a feature of the graph rejects it, see ``capabilities``. Everything
/// that was routed differently than asked is listed in ``GraphScene/diagnostics``.
public struct GraphvizGraphLayout: GraphLayoutProvider {
    /// The engines that route edges and keep node sizes.
    ///
    /// osage and patchwork are missing on purpose. osage packs boxes and ignores edges while
    /// placing, and patchwork scales nodes to an area and draws no edges.
    public enum Engine: String, Sendable, CaseIterable {
        /// Layers. The choice for control flow, and the only engine that supports every feature.
        case dot
        /// Springs with ideal edge lengths, for small undirected networks.
        case neato
        /// Forces. Supports groups.
        case fdp
        /// Forces at several scales, for large networks.
        case sfdp
        /// Rings around a center.
        case twopi
        /// Circles, for cyclic structures.
        case circo
    }

    public let engine: Engine
    /// The smallest gap between neighboring nodes, in points.
    public let nodeSpacing: Double
    /// The smallest gap between layers (dot) or rings (twopi), in points.
    public let layerSpacing: Double
    /// The gap between the border of a group and its content, in points.
    public let groupPadding: Double
    /// Where neato, fdp and sfdp start. The same seed gives the same layout.
    public let seed: UInt32

    public init(_ engine: Engine = .dot, nodeSpacing: Double = 24, layerSpacing: Double = 36, groupPadding: Double = 12, seed: UInt32 = 1) {
        func bounded(_ value: Double) -> Double { value.isFinite ? min(max(value, 0), 1_000) : 0 }
        self.engine = engine
        self.nodeSpacing = bounded(nodeSpacing)
        self.layerSpacing = bounded(layerSpacing)
        self.groupPadding = bounded(groupPadding)
        self.seed = seed
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "graphviz.\(engine.rawValue)", version: GraphvizEngine.graphvizVersion,
              options: "nodeSpacing=\(nodeSpacing);layerSpacing=\(layerSpacing);groupPadding=\(groupPadding)", seed: UInt64(seed))
    }

    public var capabilities: Set<GraphFeature> {
        var result: Set<GraphFeature> = [.measuredSizes, .ports, .edgeLabels, .parallelEdges, .selfLoops, .cycles, .nodeShapes]
        if engine == .dot || engine == .fdp { result.formUnion([.groups, .nestedGroups, .groupLabels, .groupEndpoints]) }
        if engine == .dot { result.formUnion([.constraints, .direction]) }
        return result
    }

    public func layout(_ input: MeasuredGraph) throws -> GraphScene {
        try requireCapabilities(for: input)
        let plan = try DotPlan(input, options: self)
        let result: GraphvizLayoutResult
        do {
            result = try GraphvizEngine().layout(plan.source, options: .init(
                layout: GraphvizLayout(rawValue: engine.rawValue)!, maximumNodes: GraphLimits.nodes + GraphLimits.groups,
                maximumEdges: GraphLimits.edges))
        } catch {
            throw GraphIssue.provider(identity.name, message: plan.named("\(error)"))
        }
        let scene = try plan.scene(from: result, provider: identity.name)
        guard input.direction != .down, engine != .dot else { return scene }
        return try GraphScene(nodes: scene.nodes, groups: scene.groups, edges: scene.edges, diagnostics: scene.diagnostics + [
            .init(.approximated, message: "\(engine.rawValue) has no direction, \(input.direction.rawValue) was ignored"),
        ])
    }

    /// The generated DOT source, to reproduce a layout outside of the app.
    public func source(for input: MeasuredGraph) throws -> String {
        try requireCapabilities(for: input)
        return try DotPlan(input, options: self).source
    }
}
#endif
