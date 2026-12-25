// SPDX-License-Identifier: Apache-2.0
import Foundation
@testable import GraphGraphicsCore
import Testing

private func measured(_ text: String) -> MeasuredLabel { .init(text, width: Double(text.count) * 6, height: 15) }

@Test func longLabelsBreakBetweenWords() {
    let lines = LabelLines("Road maintenance and street lighting", limit: 110, measure: measured)
    #expect(lines.text == "Road maintenance\nand street\nlighting")
    #expect(lines.width == 96)
    #expect(lines.height == 45)
    #expect(LabelLines("Donaudampfschifffahrt", limit: 90, measure: measured).text == "Donaudampf-\nschifffahrt")
    #expect(LabelLines("", limit: 90, measure: measured).text == "")
}

@Test func aBroadTreeTurnsToTheRight() throws {
    let root = TreeItem(try MeasuredNode(id: "root", label: "Root", width: 60, height: 30), parent: nil)
    let children = try (0..<12).map { TreeItem(try MeasuredNode(id: .init("n\($0)"), label: "Child", width: 90, height: 24), parent: "root") }
    let scene = try TidyTreeLayout().layout([root] + children, fitting: 640, 500)
    #expect(scene.bounds.height > scene.bounds.width)
    let small = try TidyTreeLayout().layout([root] + children.prefix(3), fitting: 640, 500)
    #expect(small.bounds.width > small.bounds.height)
}

@Test func everyLineOfALabelIsDrawn() throws {
    let node = TreeItem(try MeasuredNode(id: "a", label: "One\nTwo", width: 60, height: 44), parent: nil)
    let drawing = GraphDrawing(try TidyTreeLayout().layout([node]), style: .light)
    let texts = drawing.items.compactMap { item -> String? in if case .text(let text, _, _) = item.shape { text } else { nil } }
    #expect(texts == ["One", "Two"])
}

@Test func quietLinesAndBorderlessGroups() throws {
    let step = try MeasuredNode(id: "a", label: "Order food\nTom", width: 90, height: 44, detailLines: 1)
    #expect(try JSONDecoder().decode(MeasuredNode.self, from: JSONEncoder().encode(step)) == step)
    let scene = try GraphScene(nodes: [.init(step, origin: .init(x: 10, y: 10))], groups: [.init(id: "g", frame: .init(x: 0, y: 0, width: 120, height: 70))], edges: [])
    var style = GraphStyle.light
    #expect(GraphDrawing(scene, style: style).items.filter(\.isDetail).count == 1)
    (style.groupBorderWidth, style.nodeBorderWidth, style.nodeDetail) = (0, 0, .init(hex: 0x123456))
    let svg = SVGExporter(style: style).svg(scene)
    #expect(!svg.contains("stroke=") && svg.contains("#123456") && svg.components(separatedBy: "#123456").count == 2)
}

@Test func cornersOfLinesAreRounded() throws {
    let a = try node("a"), b = try node("b")
    let scene = try GraphScene(nodes: [.init(a, origin: .init(x: 0, y: 0)), .init(b, origin: .init(x: 200, y: 100))],
                               edges: [.init(id: "e", source: "a", target: "b", arrows: .forward, points: [.init(x: 100, y: 10), .init(x: 250, y: 10), .init(x: 250, y: 100)])])
    func route(_ radius: Double?) -> [GraphSegment] {
        var style = GraphStyle.light
        style.lineRadius = radius
        return GraphDrawing(scene, style: style).items.compactMap { if case .route(let section) = $0.shape { section.segments } else { nil } }.first ?? []
    }
    #expect(route(nil).count == 2 && route(0).count == 2)
    let round = route(8)
    #expect(round.count == 3 && round[0].end == .init(x: 242, y: 10) && round[1].end == .init(x: 250, y: 18) && round[2].end == route(nil)[1].end)
}

@Test(arguments: 0..<30) func radialCurvesPassNoOtherBox(seed: Int) throws {
    let scene = try RadialTreeLayout(connector: .curve).layout(randomTree(40, seed: UInt64(seed)))
    for edge in scene.edges {
        for section in edge.sections {
            var from = section.start
            for segment in section.segments {
                for step in 1...40 {
                    let t = Double(step) / 40, end = segment.end
                    let point: GraphPoint
                    switch segment {
                    case .line: point = .init(x: from.x + (end.x - from.x) * t, y: from.y + (end.y - from.y) * t)
                    case .cubic(let a, let b, _):
                        let u = 1 - t, w = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
                        point = .init(x: w.0 * from.x + w.1 * a.x + w.2 * b.x + w.3 * end.x, y: w.0 * from.y + w.1 * a.y + w.2 * b.y + w.3 * end.y)
                    }
                    for node in scene.nodes where edge.source != .node(node.id) && edge.target != .node(node.id) {
                        #expect(!node.frame.insetBy(1).contains(point), "\(edge.id) \(node.id)")
                    }
                }
                from = segment.end
            }
        }
    }
}
