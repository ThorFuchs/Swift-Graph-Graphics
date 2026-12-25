// SPDX-License-Identifier: Apache-2.0
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import GraphGraphicsCore
import Testing

@Suite struct FillTests {
    static let soft = GraphColor(hex: 0xCCE7FF), pale = GraphColor(hex: 0xEBF5FF)
    static let dots = GraphFill.tile(.init(width: 8, height: 6, background: pale, shapes: [
        .init(.ellipse(centerX: 4, centerY: 3, radiusX: 1, radiusY: 1), color: soft), .init(.polygon([0, 0, 2, 0, 0, 2]), color: soft)]))
    static let fade = GraphFill.gradient(angle: 90, stops: [.init(offset: 0, color: pale), .init(offset: 1, color: soft.opacity(0.5))])

    func scene() throws -> GraphScene {
        try GraphScene(nodes: [.init(.init(id: "a", label: "A", width: 60, height: 30), origin: .init(x: 10, y: 10)),
                               .init(.init(id: "b", label: "B", width: 60, height: 30), origin: .init(x: 90, y: 10))], edges: [])
    }

    @Test func nodesShareOneDefinition() throws {
        var style = GraphStyle.light
        let plain = SVGExporter(style: style).svg(try scene())
        #expect(!plain.contains("<defs>"))
        style.nodePattern = Self.dots
        let svg = SVGExporter(style: style, idPrefix: "x-").svg(try scene())
        #expect(svg.components(separatedBy: "<pattern id=\"x-node-fill\" patternUnits=\"userSpaceOnUse\" width=\"8\" height=\"6\">").count == 2)
        #expect(svg.components(separatedBy: "fill=\"url(#x-node-fill)\"").count == 3)
        style.nodePattern = Self.fade
        let gradient = SVGExporter(style: style).svg(try scene())
        #expect(gradient.contains("<linearGradient id=\"node-fill\" x1=\"0.5\" y1=\"0\" x2=\"0.5\" y2=\"1\">") && gradient.contains("stop-opacity=\"0.5\""))
        #expect(XMLParser(data: Data(svg.utf8)).parse() && XMLParser(data: Data(gradient.utf8)).parse())
        // A group's fill does not touch nodes.
        style.nodePattern = nil
        style.groupPattern = Self.dots
        #expect(!SVGExporter(style: style).svg(try scene()).contains("fill=\"url("))
    }

    /// The label is almost black, so a dark fill would hide it. On a dark page the label is light.
    @Test func wordsStayReadable() throws {
        let plain = SVGExporter().svg(try scene()), night = SVGExporter(style: .dark).svg(try scene())
        let dark = GraphFill.gradient(angle: 0, stops: [.init(offset: 0, color: Self.pale), .init(offset: 1, color: .init(hex: 0x0A2A55))])
        for (fill, style, expected) in [(dark, GraphStyle.light, plain), (Self.dots, .dark, night)] {
            var style = style
            style.nodePattern = fill
            #expect(SVGExporter(style: style).svg(try scene()) == expected)
        }
    }

    @Test func brokenFillsKeepTheColor() throws {
        var hole = Self.pale
        hole.red = .nan
        let stop = GraphFill.Stop(offset: 0, color: Self.pale)
        let broken: [GraphFill] = [.gradient(angle: .nan, stops: [stop, stop]), .gradient(angle: 0, stops: [stop]), .gradient(angle: 0, stops: [stop, .init(offset: 1, color: hole)]),
                                   .tile(.init(width: 0, height: 4, background: Self.pale, shapes: [])),
                                   .tile(.init(width: 4, height: 4, background: Self.pale, shapes: [.init(.polygon([0, .infinity]), color: Self.soft)]))]
        for fill in broken {
            var style = GraphStyle.light
            style.nodePattern = fill
            #expect(SVGExporter(style: style).svg(try scene()) == SVGExporter().svg(try scene()))
        }
    }

    @Test func stylesWithoutFillsStillDecode() throws {
        var style = GraphStyle.light
        #expect(try JSONDecoder().decode(GraphStyle.self, from: JSONEncoder().encode(style)) == style)
        style.nodePattern = Self.dots
        style.groupPattern = Self.fade
        #expect(try JSONDecoder().decode(GraphStyle.self, from: JSONEncoder().encode(style)) == style)
    }
}
