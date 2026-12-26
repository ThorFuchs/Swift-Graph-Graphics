// SPDX-License-Identifier: Apache-2.0

/// Steps that follow each other, in one line or in rows that turn at the end.
///
/// The edges give the order. Every step has at most one predecessor and one successor, and there
/// is one start. Anything else is a control flow and is rejected.
///
/// With `stepsPerRow`, every second row runs backward, so the arrow to the next row stays short
/// and never crosses a step.
public struct ProcessChainLayout: GraphLayoutProvider {
    public let stepsPerRow: Int?
    public let stepGap, rowGap: Double

    public init(stepsPerRow: Int? = nil, stepGap: Double = 36, rowGap: Double = 36) {
        self.stepsPerRow = stepsPerRow
        self.stepGap = stepGap
        self.rowGap = rowGap
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "process-chain", version: "1", options: "stepsPerRow=\(stepsPerRow.map(String.init) ?? "all");stepGap=\(stepGap);rowGap=\(rowGap)")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes, .edgeLabels, .direction, .nodeShapes] }

    public func layout(_ input: MeasuredGraph) throws -> GraphScene {
        guard stepGap.isFinite, rowGap.isFinite, stepGap > 0, rowGap > 0, stepsPerRow ?? 1 >= 1 else { throw GraphIssue.invalidGeometry }
        try requireCapabilities(for: input)
        guard !input.nodes.isEmpty else { return try GraphScene(nodes: [], edges: []) }
        let (steps, links) = try Self.chain(input)
        let nodes = steps.map { input.nodes[$0] }
        let horizontal = input.direction == .right || input.direction == .left
        let perRow = min(stepsPerRow ?? steps.count, steps.count)
        func length(_ node: MeasuredNode) -> Double { horizontal ? node.width : node.height }
        func depth(_ node: MeasuredNode) -> Double { horizontal ? node.height : node.width }
        func slot(_ step: Int) -> (row: Int, column: Int) {
            let row = step / perRow, position = step % perRow
            return (row, row % 2 == 0 ? position : perRow - 1 - position)
        }
        // Columns share their width, so that rows line up.
        let rows = (steps.count - 1) / perRow + 1
        var columnLength = [Double](repeating: 0, count: perRow), rowDepth = [Double](repeating: 0, count: rows)
        var columnGap = [Double](repeating: stepGap, count: perRow), between = [Double](repeating: rowGap, count: rows)
        for (step, node) in nodes.enumerated() {
            let (row, column) = slot(step)
            columnLength[column] = max(columnLength[column], length(node))
            rowDepth[row] = max(rowDepth[row], depth(node))
            guard step < links.count, let label = input.edges[links[step]].label else { continue }
            let along = horizontal ? label.width : label.height, across = horizontal ? label.height : label.width
            let next = slot(step + 1)
            if next.row == row {
                columnGap[min(column, next.column)] = max(columnGap[min(column, next.column)], along + 24)
                // The label stands beside the line and may be taller than half a step.
                rowDepth[row] = max(rowDepth[row], 2 * (across + 4))
            } else {
                between[row] = max(between[row], across + 24)
            }
        }
        var columnStart = [0.0], rowStart = [0.0]
        for column in 0..<perRow { columnStart.append(columnStart[column] + columnLength[column] + columnGap[column]) }
        for row in 0..<rows { rowStart.append(rowStart[row] + rowDepth[row] + between[row]) }
        let sign = input.direction == .left || input.direction == .up ? -1.0 : 1.0
        func point(_ along: Double, _ across: Double) -> GraphPoint { horizontal ? .init(x: sign * along, y: across) : .init(x: across, y: sign * along) }
        let centers = nodes.indices.map { step in
            let (row, column) = slot(step)
            return (along: columnStart[column] + columnLength[column] / 2, across: rowStart[row] + rowDepth[row] / 2)
        }
        let placed = nodes.indices.map { step in
            let frame = GraphRect(center: point(centers[step].along, centers[step].across), width: nodes[step].width, height: nodes[step].height)
            return GraphScene.Node(nodes[step], origin: .init(x: frame.x, y: frame.y))
        }
        let edges = links.enumerated().map { step, link in
            let edge = input.edges[link], a = placed[step].outline, b = placed[step + 1].outline
            let start = a.exit(toward: b.frame.center) ?? a.frame.center, end = b.exit(toward: a.frame.center) ?? b.frame.center
            let middle = start.interpolated(to: end, 0.5)
            let label = edge.label.map { label in
                // Above a flat line, to the right of a steep one.
                abs(end.x - start.x) >= abs(end.y - start.y)
                    ? GraphScene.Label(label, center: .init(x: middle.x, y: middle.y - label.height / 2 - 4))
                    : GraphScene.Label(label, center: .init(x: middle.x + label.width / 2 + 5, y: middle.y))
            }
            return GraphScene.Edge(id: edge.id, source: edge.source, target: edge.target, arrows: edge.arrows,
                                   sections: [.init(start: start, segments: [.line(to: end)])], label: label, line: edge.line)
        }
        return try GraphScene(nodes: placed, edges: edges).movedToOrigin()
    }

    /// The nodes from the first to the last step, and the edges between them.
    private static func chain(_ input: MeasuredGraph) throws -> (steps: [Int], links: [Int]) {
        let indices = Dictionary(uniqueKeysWithValues: input.nodes.enumerated().map { ($1.id, $0) })
        var next = [(node: Int, edge: Int)?](repeating: nil, count: input.nodes.count), entered = [Bool](repeating: false, count: input.nodes.count)
        for (index, edge) in input.edges.enumerated() {
            guard let a = edge.source.nodeID.flatMap({ indices[$0] }), let b = edge.target.nodeID.flatMap({ indices[$0] }) else { continue }
            guard next[a] == nil else { throw GraphIssue.notAChain(input.nodes[a].id) }
            guard !entered[b] else { throw GraphIssue.notAChain(input.nodes[b].id) }
            next[a] = (b, index)
            entered[b] = true
        }
        let starts = entered.indices.filter { !entered[$0] }
        guard let start = starts.first else { throw GraphIssue.cycle(input.nodes[0].id) }
        guard starts.count == 1 else { throw GraphIssue.notAChain(input.nodes[starts[1]].id) }
        var steps = [start], links: [Int] = []
        while let step = next[steps[steps.count - 1]] {
            steps.append(step.node)
            links.append(step.edge)
        }
        // One start and no branch: whatever is left over goes around in a circle.
        if steps.count < input.nodes.count, let lost = Set(input.nodes.indices).subtracting(steps).min() { throw GraphIssue.cycle(input.nodes[lost].id) }
        return (steps, links)
    }
}
