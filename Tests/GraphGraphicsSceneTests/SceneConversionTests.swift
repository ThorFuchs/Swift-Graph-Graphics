// SPDX-License-Identifier: Apache-2.0
#if DiagramScene && canImport(DiagramKit)
import DiagramKit
import Foundation
import GraphGraphicsCore
import GraphGraphicsScene
import Testing

private let web = GraphColor(hex: 0x0A5CC2), dashed = GraphLine(.dashed)

/// Two nodes in a group with a connection, a third one outside, and a legend.
private func graph() throws -> GraphScene {
    func node(_ id: String, _ label: String, group: GroupID? = nil, color: GraphColor? = nil) throws -> MeasuredNode {
        try .init(id: .init(id), label: label, width: 60, height: 30, group: group, color: color)
    }
    return try GraphScene(nodes: [
        .init(node("a", "Web", group: "g", color: web), origin: .init(x: -20, y: 10)),
        .init(node("b", "Database server", group: "g"), origin: .init(x: 120, y: 10)),
        .init(node("c", "Log"), origin: .init(x: 120, y: 100)),
    ], groups: [.init(id: "g", frame: .init(x: -30, y: -10, width: 220, height: 60), label: .init("Zone", frame: .init(x: -25, y: -8, width: 40, height: 14)))], edges: [
        .init(id: "e", source: "a", target: "b", arrows: .forward, points: [.init(x: 40, y: 25), .init(x: 120, y: 25)], line: dashed),
        .init(id: "f", source: "b", target: "c", arrows: .forward, points: [.init(x: 150, y: 40), .init(x: 150, y: 100)]),
    ]).withLegend([.init(.init("Front end", width: 50, height: 14), color: web), .init(.init("Encrypted", width: 50, height: 14), line: dashed)])
}

@Test func theSceneStartsAtTheOriginAndKeepsTheOrder() throws {
    let graph = try graph(), scene = DiagramScene(graph), drawing = GraphDrawing(graph, style: .light)
    #expect(scene.size == .init(width: drawing.canvas.width, height: drawing.canvas.height) && scene.nodes.count == drawing.items.count)
    let hits = SceneHitTester(scene)
    let frame = try #require(hits.frame(of: .init("node", "a")))
    // Half of the border lies outside.
    #expect(frame.x == -20 - drawing.canvas.x - 0.625 && frame.y == 10 - drawing.canvas.y - 0.625 && frame.width == 61.25)
}

@Test func elementsKnowTheirEndsAndGroups() throws {
    let scene = try DiagramScene(graph(), hints: [.node("c"): "Rotates daily"])
    #expect(scene.elements.map(\.id.description) == ["node-a", "node-b", "node-c", "edge-e", "edge-f", "group-g", "legend-0", "legend-1"])
    let a = try #require(scene[.init("node", "a")])
    #expect(a.label == "Web" && a.parent == .init("group", "g") && a.details == "Front end. In group Zone. Connects to Database server")
    #expect(a.pointerText == "Web" && a.copyText == "Web" && scene[.init("node", "c")]?.pointerText == "Rotates daily")
    #expect(scene[.init("edge", "e")]?.related == [.init("node", "a"), .init("node", "b")])
    #expect(scene[.init("legend", "0")]?.related == [.init("node", "a")] && scene[.init("legend", "1")]?.related == [.init("edge", "e")])
    #expect(GraphElementID(.init("edge", "e")) == .edge("e") && GraphElementID(.init("mark", "e")) == nil)
}

@Test func theHitTestFindsWhatTheGraphFinds() throws {
    let graph = try graph(), hits = SceneHitTester(DiagramScene(graph)), graphs = GraphInteraction(graph), canvas = GraphDrawing(graph, style: .light).canvas
    for (x, y) in [(10.0, 25.0), (80, 26), (150, 25), (150, 70), (60, 0), (150, 115), (-100, -100), (10, 80)] {
        let expected = graphs.element(at: .init(x: x, y: y), tolerance: 4).map { DiagramElementID($0) }
        #expect(hits.element(at: .init(x: x - canvas.x, y: y - canvas.y), tolerance: 4) == expected, "\(x), \(y)")
    }
}

@Test func aLongTextIsShortenedOnlyWithAMeasure() throws {
    func texts(_ scene: DiagramScene) -> [String] { scene.nodes.compactMap { if case .text(let text) = $0 { text.string } else { nil } } }
    #expect(texts(DiagramScene(try graph())).contains("Database server"))
    // 60 points hold ten characters of 6 points.
    let scene = DiagramScene(try graph()) { Double($0.count) * 6 }
    #expect(texts(scene).contains("Database…") && texts(scene).contains("Web"))
    #expect(scene.elements.contains { $0.label == "Database server" })
}

@Test func fillsAndLinesArrive() throws {
    var style = GraphStyle.light
    style.nodePattern = .gradient(angle: 90, stops: [.init(offset: 0, color: .init(hex: 0xFFFFFF)), .init(offset: 1, color: .init(hex: 0xE0E8FF))])
    style.groupPattern = .tile(.init(width: 8, height: 8, background: .init(hex: 0xFFFFFF), shapes: [.init(.ellipse(centerX: 4, centerY: 4, radiusX: 1, radiusY: 1), color: .init(hex: 0xE0E0E0))]))
    let scene = try DiagramScene(graph(), style: style), svg = scene.svg()
    #expect(scene.resources.tiles.keys.sorted() == ["group"] && svg.contains("<pattern") && svg.contains("<linearGradient"))
    #expect(svg.contains("stroke-dasharray") && svg.contains("data-element=\"edge-e\""))
}

/// Every prepared input of the examples passes through, with the same texts as in the package's own SVG.
@Test(arguments: ["prepared-directed-network"])
func examplesConvert(name: String) throws {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Examples/\(name).json")
    let graph = try JSONDecoder().decode(GraphScene.self, from: Data(contentsOf: file))
    let old = SVGExporter().svg(graph), new = DiagramScene(graph).svg()
    #expect(old.components(separatedBy: "<text").count == new.components(separatedBy: "<text").count)
}
#endif
