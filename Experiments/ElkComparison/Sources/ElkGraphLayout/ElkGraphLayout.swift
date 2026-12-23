// SPDX-License-Identifier: Apache-2.0
import ElkSwift
import Foundation
import GraphGraphicsCore

/// Places and routes a ``MeasuredGraph`` with ElkSwift's layered algorithm. Experimental.
///
/// ElkSwift talks in untyped dictionaries. They stay in this file, and every value that comes back
/// is checked against the graph.
public struct ElkGraphLayout: GraphLayoutProvider {
    public let nodeSpacing, layerSpacing, groupPadding: Double
    /// ElkSwift checks this between its phases, so a layout may run a little longer.
    /// It has no way to cancel a running layout from outside.
    public let timeout: Double
    /// Whether graphs with ports are tried at all, for measurements in a process of their own.
    ///
    /// ElkSwift 32f8042 never reads `portConstraints`, so routes miss their ports, and with groups
    /// in the same graph it ends the process with an index out of range.
    public let triesPorts: Bool

    public init(nodeSpacing: Double = 24, layerSpacing: Double = 36, groupPadding: Double = 12, timeout: Double = 10,
                triesPorts: Bool = false) {
        self.triesPorts = triesPorts
        self.nodeSpacing = nodeSpacing
        self.layerSpacing = layerSpacing
        self.groupPadding = groupPadding
        self.timeout = timeout
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "elk.layered", version: "32f8042", options: "nodeSpacing=\(nodeSpacing);layerSpacing=\(layerSpacing);groupPadding=\(groupPadding)")
    }

    public var capabilities: Set<GraphFeature> { Set(GraphFeature.allCases).subtracting(triesPorts ? [] : [.ports]) }

    public func layout(_ input: MeasuredGraph) throws -> GraphScene {
        try requireCapabilities(for: input)
        let translation = ElkTranslation(input, options: self)
        let result: [String: Any]
        do {
            result = try ELK().layout(graph: translation.root, timeout: timeout)
        } catch {
            throw GraphIssue.provider(identity.name, message: "\(error)")
        }
        return try translation.scene(from: result, provider: identity.name)
    }
}

/// Generated names as in the Graphviz provider: `n0`, `g0`, `e0`, ports `n0p0`.
struct ElkTranslation {
    let graph: MeasuredGraph
    private let groupPadding: Double
    /// The innermost group around both ends of every edge.
    private var containers: [Int?] = []
    private(set) var root: [String: Any] = [:]

    init(_ graph: MeasuredGraph, options: ElkGraphLayout) {
        self.graph = graph
        groupPadding = options.groupPadding
        let groupIndex = Dictionary(uniqueKeysWithValues: graph.groups.enumerated().map { ($1.id, $0) })
        let nodeIndex = Dictionary(uniqueKeysWithValues: graph.nodes.enumerated().map { ($1.id, $0) })
        var members: [Int?: [Int]] = [:], children: [Int?: [Int]] = [:]
        for (index, node) in graph.nodes.enumerated() { members[node.group.flatMap { groupIndex[$0] }, default: []].append(index) }
        for (index, group) in graph.groups.enumerated() { children[group.parent.flatMap { groupIndex[$0] }, default: []].append(index) }

        func label(_ value: MeasuredLabel) -> [String: Any] { ["text": "x", "width": value.width, "height": value.height] }
        func node(_ index: Int) -> [String: Any] {
            let value = graph.nodes[index]
            var result: [String: Any] = ["id": "n\(index)", "width": value.width, "height": value.height]
            if !value.ports.isEmpty {
                let frame = GraphRect(x: 0, y: 0, width: value.width, height: value.height)
                result["layoutOptions"] = ["elk.portConstraints": "FIXED_POS"]
                result["ports"] = value.ports.enumerated().map { number, port -> [String: Any] in
                    let anchor = port.anchor(in: frame)
                    let side = switch port.side { case .top: "NORTH"; case .right: "EAST"; case .bottom: "SOUTH"; case .left: "WEST" }
                    return ["id": "n\(index)p\(number)", "x": anchor.x, "y": anchor.y, "width": 0.0, "height": 0.0, "layoutOptions": ["elk.port.side": side]]
                }
            }
            return result
        }
        func name(_ endpoint: GraphEndpoint) -> String {
            switch endpoint {
            case .group(let id): return "g\(groupIndex[id]!)"
            case .node(let id, let port):
                let index = nodeIndex[id]!
                return "n\(index)" + (port.flatMap { port in graph.nodes[index].ports.firstIndex { $0.id == port } }.map { "p\($0)" } ?? "")
            }
        }
        /// From the inside out, starting with the endpoint itself if it is a group.
        func path(_ endpoint: GraphEndpoint) -> [Int] {
            var current: GroupID? = switch endpoint { case .group(let id): id; case .node(let id, _): graph.nodes[nodeIndex[id]!].group }
            var result: [Int] = []
            while let id = current, let index = groupIndex[id] {
                result.append(index)
                current = graph.groups[index].parent
            }
            return result
        }
        containers = graph.edges.map { edge in
            // A loop on a group lies outside of it.
            if edge.source == edge.target, case .group = edge.source { return path(edge.source).dropFirst().first }
            let around = Set(path(edge.target))
            return path(edge.source).first { around.contains($0) }
        }
        let edgesIn = Dictionary(grouping: graph.edges.indices, by: { [containers] in containers[$0] })
        /// ELK returns routes relative to the container of the edge, so each edge is declared there.
        func edges(in group: Int?) -> [[String: Any]] {
            (edgesIn[group] ?? []).map { index in
                let edge = graph.edges[index]
                var result: [String: Any] = ["id": "e\(index)", "sources": [name(edge.source)], "targets": [name(edge.target)]]
                if let value = edge.label, !edge.isConstraint { result["labels"] = [label(value)] }
                return result
            }
        }
        func content(of group: Int?) -> [[String: Any]] {
            (members[group] ?? []).map(node) + (children[group] ?? []).map { index in
                var result: [String: Any] = ["id": "g\(index)", "children": content(of: index), "edges": edges(in: index)]
                let padding = options.groupPadding, value = graph.groups[index].label
                let top = padding + (value.map { $0.height + padding / 2 } ?? 0)
                result["layoutOptions"] = ["elk.padding": "[top=\(top),left=\(padding),bottom=\(padding),right=\(padding)]"]
                // An empty group is a plain node for ELK.
                result["width"] = max(2 * padding, (value?.width ?? 0) + 2 * padding)
                result["height"] = top + padding
                return result
            }
        }
        let direction = switch graph.direction { case .down: "DOWN"; case .up: "UP"; case .right: "RIGHT"; case .left: "LEFT" }
        root = [
            "id": "root",
            "layoutOptions": [
                "elk.algorithm": "layered", "elk.direction": direction, "elk.hierarchyHandling": "INCLUDE_CHILDREN",
                "elk.edgeRouting": "ORTHOGONAL", "elk.randomSeed": 1,
                "elk.spacing.nodeNode": options.nodeSpacing, "elk.layered.spacing.nodeNodeBetweenLayers": options.layerSpacing,
            ] as [String: Any],
            "children": content(of: nil),
            "edges": edges(in: nil),
        ]
    }

    func scene(from result: [String: Any], provider: String) throws -> GraphScene {
        func broken(_ message: String) -> GraphIssue { .provider(provider, message: message) }
        func number(_ values: [String: Any], _ key: String) throws -> Double {
            guard let value = values[key] as? Double, value.isFinite else { throw broken("\(key) is missing") }
            return value
        }
        func point(_ value: Any?) throws -> GraphPoint {
            guard let value = value as? [String: Any] else { throw broken("a route has no points") }
            return try .init(x: number(value, "x"), y: number(value, "y"))
        }
        var frames: [String: GraphRect] = [:]
        var routes: [String: [String: Any]] = [:]
        var pending = [(result, GraphPoint(x: 0, y: 0))]
        while let (container, origin) = pending.popLast() {
            for edge in container["edges"] as? [[String: Any]] ?? [] {
                guard let id = edge["id"] as? String, routes.updateValue(edge, forKey: id) == nil else { throw broken("an edge has no unique id") }
            }
            for child in container["children"] as? [[String: Any]] ?? [] {
                guard let id = child["id"] as? String else { throw broken("an element has no id") }
                // Children are relative to their container.
                let place = GraphPoint(x: origin.x + (try number(child, "x")), y: origin.y + (try number(child, "y")))
                let frame = GraphRect(x: place.x, y: place.y, width: try number(child, "width"), height: try number(child, "height"))
                guard frames.updateValue(frame, forKey: id) == nil else { throw broken("\(id) appears twice") }
                pending.append((child, place))
            }
        }
        var diagnostics: [GraphDiagnostic] = []
        let nodes = try graph.nodes.enumerated().map { index, node in
            guard let frame = frames.removeValue(forKey: "n\(index)") else { throw broken("node \(node.id) is missing") }
            guard abs(frame.width - node.width) < 1e-6, abs(frame.height - node.height) < 1e-6 else { throw broken("node \(node.id) changed its size") }
            return GraphScene.Node(node, origin: .init(x: frame.x, y: frame.y))
        }
        let groups = try graph.groups.enumerated().map { index, group in
            guard let frame = frames.removeValue(forKey: "g\(index)") else { throw broken("group \(group.id) is missing") }
            // ELK reserved the space above the content, see the padding.
            let label = group.label.map { GraphScene.Label($0, center: .init(x: frame.center.x, y: frame.y + groupPadding * 0.75 + $0.height / 2)) }
            return GraphScene.Group(id: group.id, parent: group.parent, frame: frame, label: label)
        }
        guard frames.isEmpty else { throw broken("unknown elements \(frames.keys.sorted())") }

        /// The one translation from an edge's container to the scene.
        let origins = containers.map { index in index.map { GraphPoint(x: groups[$0].frame.x, y: groups[$0].frame.y) } ?? .init(x: 0, y: 0) }
        let edges = try graph.edges.enumerated().map { index, edge in
            guard let route = routes.removeValue(forKey: "e\(index)") else { throw broken("edge \(edge.id) is missing") }
            var sections: [GraphSection] = [], label: GraphScene.Label?
            let origin = origins[index]
            func placed(_ value: Any?) throws -> GraphPoint {
                let relative = try point(value)
                return .init(x: relative.x + origin.x, y: relative.y + origin.y)
            }
            if !edge.isConstraint {
                sections = try (route["sections"] as? [[String: Any]] ?? []).compactMap { section in
                    let bends = try (section["bendPoints"] as? [Any] ?? []).map(placed)
                    return try GraphSection(polyline: [placed(section["startPoint"])] + bends + [placed(section["endPoint"])])
                }
                if sections.isEmpty { diagnostics.append(.init(.missingRoute, element: .edge(edge.id), message: "ELK found no route")) }
                if let text = edge.label {
                    let place = try placed((route["labels"] as? [[String: Any]])?.first)
                    label = .init(text.text, frame: .init(x: place.x, y: place.y, width: text.width, height: text.height))
                }
            }
            return GraphScene.Edge(id: edge.id, source: edge.source, target: edge.target, arrows: edge.arrows,
                                   sections: sections, label: label, isConstraint: edge.isConstraint)
        }
        guard routes.isEmpty else { throw broken("unknown edges \(routes.keys.sorted())") }
        return try GraphScene(nodes: nodes, groups: groups, edges: edges, diagnostics: diagnostics)
    }
}
