// SPDX-License-Identifier: Apache-2.0
import Foundation
@testable import GraphGraphicsCore
import Testing

private let red = GraphColor(hex: 0xC6283C)
private let special = GraphLine(.dashed, width: 3, color: red)

@Suite struct LineTests {
    private func pair(_ line: GraphLine?, arrows: GraphArrows = .forward) throws -> GraphScene {
        try GraphScene(nodes: [.init(node("a"), origin: .init(x: 0, y: 0)), .init(node("b"), origin: .init(x: 200, y: 0))],
                       edges: [.init(id: "e", source: "a", target: "b", arrows: arrows, points: [.init(x: 100, y: 10), .init(x: 200, y: 10)], line: line)])
    }

    @Test func everyLayoutKeepsTheLine() throws {
        let nodes = try ["a", "b", "c"].map { try node($0) }
        func edges(_ pairs: [(String, String)]) -> [MeasuredEdge] {
            pairs.map { .init(id: .init($0 + $1), source: .node(.init($0)), target: .node(.init($1)), line: special) }
        }
        let graph = try MeasuredGraph(nodes: nodes, edges: edges([("a", "b"), ("b", "c")]))
        let ring = try MeasuredGraph(nodes: nodes, edges: edges([("a", "b"), ("b", "c"), ("c", "a")]))
        let lanes = try MeasuredGraph(nodes: ["a", "b", "c"].map { try node($0, group: "lane") }, groups: [.init(id: "lane")], edges: graph.edges)
        let tree = [TreeItem(nodes[0]), TreeItem(nodes[1], parent: "a", line: special), TreeItem(nodes[2], parent: "b", line: special)]
        let scenes = try [
            CircularNetworkLayout().layout(graph), ForceNetworkLayout().layout(graph), ClusteredNetworkLayout().layout(lanes),
            RadialNetworkLayout().layout(.init(graph, root: "a")), RankedNetworkLayout().layout(.init(graph, ranks: [["a"], ["b"], ["c"]])),
            ProcessChainLayout().layout(graph), SwimlaneLayout().layout(lanes), ProcessCycleLayout().layout(ring),
            TidyTreeLayout().layout(tree), IndentedTreeLayout().layout(tree), RadialTreeLayout().layout(tree), MindMapLayout().layout(tree),
            WorkBreakdownLayout().layout(tree), CauseEffectLayout().layout(tree),
        ]
        for (index, scene) in scenes.enumerated() { #expect(scene.edges.count >= 2 && scene.edges.allSatisfy { $0.line == special }, "scene \(index)") }
    }

    @Test func svgHasDashesWidthAndColor() throws {
        let svg = try SVGExporter().svg(pair(special))
        #expect(svg.contains("stroke=\"#c6283c\" stroke-width=\"3.75\" stroke-dasharray=\"15 9.375\"/>"))
        #expect(svg.contains("Z\" fill=\"#c6283c\"/>"), "the arrowhead has the color of its line")
        #expect(try SVGExporter().svg(pair(.dotted)).contains("stroke-dasharray=\"0 3\" stroke-linecap=\"round\"/>"))
    }

    @Test func withoutALineNothingChanges() throws {
        let plain = try pair(nil)
        #expect(try SVGExporter().svg(plain) == SVGExporter().svg(pair(.solid)))
        #expect(!SVGExporter().svg(plain).contains("dash"))
        #expect(try !String(decoding: JSONEncoder().encode(plain), as: UTF8.self).contains("\"line\":{}"))
        #expect(try String(decoding: JSONEncoder().encode(pair(.solid)), as: UTF8.self).contains("\"line\":{}"))
        // A caller with a thick line for all edges keeps the arrowheads it has.
        var bold = GraphStyle.light
        bold.lineWidth = 6
        #expect(try SVGExporter(style: bold).svg(plain).contains("M200,10L191,13.5L191,6.5Z"))
    }

    @Test func thickLinesHaveLargerArrowheadsInsideTheCanvas() throws {
        let drawing = try GraphDrawing(pair(GraphLine(width: 10)), style: .light)
        let marker = drawing.items.compactMap { if case .marker(_, let a, let b) = $0.shape { abs(a.y - b.y) } else { nil } }
        #expect(marker == [35])
        #expect(drawing.canvas.y <= 10 - 17.5)
    }

    @Test(arguments: [0, -1, 10.5, .nan, .infinity]) func rejectsUnusableWidths(width: Double) throws {
        #expect(throws: GraphIssue.invalidGeometry) { _ = try pair(GraphLine(width: width)) }
        #expect(throws: GraphIssue.invalidGeometry) {
            _ = try MeasuredGraph(nodes: [node("a"), node("b")], edges: [.init(id: "e", source: .node("a"), target: .node("b"), line: GraphLine(width: width))])
        }
    }

    @Test func roundTripsThroughJSON() throws {
        for line in [GraphLine.solid, .dashed, .dotted, .thick, special] {
            #expect(try JSONDecoder().decode(GraphLine.self, from: JSONEncoder().encode(line)) == line)
            let scene = try pair(line)
            #expect(try JSONDecoder().decode(GraphScene.self, from: JSONEncoder().encode(scene)) == scene)
        }
        #expect(try JSONDecoder().decode(GraphLine.self, from: Data("{\"pattern\":\"dotted\"}".utf8)) == .dotted)
    }
}
