// SPDX-License-Identifier: Apache-2.0
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import GraphGraphicsCore
import Testing

@Suite struct DrawingTests {
    @Test func itemsFollowTheDocumentedOrder() throws {
        let scene = try GraphScene(
            nodes: [.init(node("a", 40, 20, group: "g"), origin: .init(x: 10, y: 20)), .init(node("b", 40, 20), origin: .init(x: 100, y: 20))],
            groups: [.init(id: "g", frame: .init(x: 0, y: 0, width: 60, height: 50), label: .init("G", frame: .init(x: 5, y: 2, width: 10, height: 12)))],
            edges: [
                .init(id: "e", source: .node("a"), target: .node("b"), arrows: .both, sections: [GraphSection(polyline: [.init(x: 50, y: 30), .init(x: 100, y: 30)])!],
                      label: .init("L", frame: .init(x: 70, y: 10, width: 10, height: 12))),
                .init(id: "c", source: .node("a"), target: .node("b"), arrows: .forward, sections: [], isConstraint: true),
            ])
        let drawing = GraphDrawing(scene, style: .light)
        let kinds = drawing.items.map { item in
            switch item.shape {
            case .box: "box \(item.element)"
            case .outline: "outline \(item.element)"
            case .route: "route"
            case .marker: "marker"
            case .text(let text, _, _): text
            }
        }
        #expect(kinds == ["box group g", "route", "marker", "marker", "box node a", "box node b", "G", "L", "a", "b"])
        guard case .route(let route) = drawing.items[1].shape, case .marker(let start, _, _) = drawing.items[2].shape,
              case .marker(let end, _, _) = drawing.items[3].shape else { return #expect(Bool(false)) }
        #expect(route.start == .init(x: 59, y: 30) && route.end == .init(x: 91, y: 30), "the line ends below the arrowheads")
        #expect(start == .init(x: 50, y: 30) && end == .init(x: 100, y: 30))
    }

    @Test func providerTipsAreKeptAndCurvesAreShortened() throws {
        let nodes: [GraphScene.Node] = [.init(try node("a"), origin: .init(x: 0, y: 0))]
        func route(_ section: GraphSection) throws -> GraphSection? {
            let scene = try GraphScene(nodes: nodes, edges: [.init(id: "e", source: .node("a"), target: .node("a"), arrows: .forward, sections: [section])])
            for item in GraphDrawing(scene, style: .light).items { if case .route(let section) = item.shape { return section } }
            return nil
        }
        let given = GraphSection(start: .init(x: 0, y: 0), segments: [.line(to: .init(x: 30, y: 0))], endTip: .init(x: 40, y: 0))
        #expect(try route(given) == given)
        let curve = GraphSection(start: .init(x: 0, y: 0), segments: [.cubic(.init(x: 0, y: 50), .init(x: 100, y: 50), to: .init(x: 100, y: 0))])
        let short = try #require(try route(curve))
        #expect(short.endTip == .init(x: 100, y: 0))
        let dx = short.end.x - 100, dy = short.end.y
        #expect(abs((dx * dx + dy * dy).squareRoot() - GraphStyle.light.markerLength) < 0.01)
    }

    @Test func paintDoesNotTouchGeometry() throws {
        let scene = try Example.scene("prepared-directed-network.json")
        #expect(GraphDrawing(scene, style: .light).items == GraphDrawing(scene, style: .dark).items)
    }

    @Test func tokensResolveOrFail() throws {
        let style = try GraphStyle { $0 == "component.edge.color" ? .init(hex: 0x123456) : .init(hex: 0xFFFFFF) }
        #expect(style.edge == .init(hex: 0x123456))
        #expect(throws: GraphIssue.provider("tokens", message: "Unresolved color component.nodeLabel.color")) { _ = try GraphStyle { _ in nil } }
    }
}

@Suite struct SVGTests {
    private final class Reader: NSObject, XMLParserDelegate {
        var ids: [String: [String]] = [:]
        var texts: [String] = []
        private var inText = false
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            if let kind = attributes["class"], let id = attributes["data-id"] { ids[kind, default: []].append(id) }
            inText = name == "text"
            if inText { texts.append("") }
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { inText = false }
        func parser(_ parser: XMLParser, foundCharacters string: String) { if inText { texts[texts.count - 1] += string } }
    }

    @Test func nodesCanHaveTheirOwnBorder() throws {
        let scene = try GraphScene(nodes: [.init(.init(id: "a", label: "A", width: 90, height: 20), origin: .init(x: 0, y: 0))], edges: [])
        var style = GraphStyle.light
        let before = SVGExporter(style: style).svg(scene)
        #expect(before.contains("stroke-width=\"1.25\""))
        style.nodeBorderWidth = 3
        #expect(SVGExporter(style: style).svg(scene) == before.replacingOccurrences(of: "stroke-width=\"1.25\"", with: "stroke-width=\"3\""))
        style.nodeBorderWidth = 0
        #expect(!SVGExporter(style: style).svg(scene).contains("stroke="))
        #expect(style.borderWidth(.node, selected: true) == 2.5 && style.borderWidth(.group) == 1.25)
        for value in [Double.nan, .infinity] {
            style.nodeBorderWidth = value
            #expect(SVGExporter(style: style).svg(scene) == before)
        }
        // A style stored by an older version has no such value.
        let stored = String(decoding: try JSONEncoder().encode(GraphStyle.light), as: UTF8.self)
        #expect(!stored.contains("nodeBorderWidth"))
        #expect(try JSONDecoder().decode(GraphStyle.self, from: Data(stored.utf8)) == .light)
    }

    private func read(_ svg: String) throws -> Reader {
        let reader = Reader(), parser = XMLParser(data: Data(svg.utf8))
        parser.delegate = reader
        #expect(parser.parse(), "\(String(describing: parser.parserError))")
        return reader
    }

    @Test func keepsTextAndSemanticIDs() throws {
        let scene = try Example.scene("prepared-directed-network.json")
        let reader = try read(SVGExporter(title: "Control <flow>").svg(scene))
        #expect(reader.ids["node"] == scene.nodes.map(\.id.rawValue))
        #expect(Set(reader.ids["edge"] ?? []) == Set(scene.edges.map(\.id.rawValue)))
        #expect(reader.texts == ["Input", "Prüfung", "Draw", "Save", "Isolated"])
    }

    @Test func hostileTextStaysText() throws {
        let label = "<script>alert(\"1\")</script> & \u{1}\u{202E}日本"
        let scene = try GraphScene(nodes: [.init(.init(id: "\"/><x", label: label, width: 90, height: 20), origin: .init(x: -10, y: 0))], edges: [])
        var style = GraphStyle.light
        style.font.name = "A'\"><b"
        let svg = SVGExporter(style: style).svg(scene)
        #expect(!svg.contains("<script") && !svg.contains("<x") && !svg.contains("<b"))
        let reader = try read(svg)
        #expect(reader.texts == [label.replacingOccurrences(of: "\u{1}", with: "")])
        #expect(reader.ids["node"] == ["\"/><x"])
        #expect(svg.contains("viewBox=\"-18 -8 106 36\""))
    }

    @Test func unusableStyleValuesDontReachTheDrawing() throws {
        let scene = try Example.scene("prepared-directed-network.json")
        let metrics: [WritableKeyPath<GraphStyle, Double>] = [\.lineWidth, \.cornerRadius, \.markerLength, \.markerWidth, \.font.size, \.nodePadding, \.margin, \.edge.red, \.nodeFill.alpha]
        for path in metrics {
            for value in [Double.nan, .infinity, -.infinity, -1, 1e300] {
                var style = GraphStyle.light
                style[keyPath: path] = value
                let svg = SVGExporter(style: style).svg(scene)
                _ = try read(svg)
                #expect(!svg.contains("nan") && !svg.contains("inf"))
            }
            // A metric that isn't a number means the default.
            var style = GraphStyle.light
            style[keyPath: path] = .nan
            if path != \.edge.red, path != \.nodeFill.alpha { #expect(SVGExporter(style: style).svg(scene) == SVGExporter().svg(scene)) }
        }
    }
}

@Suite struct InteractionTests {
    @Test func viewportMapsBothWaysAndKeepsTheAnchor() {
        let viewport = GraphViewport(scale: 2, offset: .init(x: 10, y: -4))
        let point = GraphPoint(x: 3, y: 7)
        #expect(viewport.scene(viewport.view(point)) == point)
        let anchor = GraphPoint(x: 50, y: 60), zoomed = viewport.zoomed(by: 1.7, around: anchor)
        let before = viewport.scene(anchor), after = zoomed.scene(anchor)
        #expect(abs(before.x - after.x) < 1e-9 && abs(before.y - after.y) < 1e-9)
        #expect(viewport.zoomed(by: 1e9, around: anchor).scale == 20)
        #expect(viewport.zoomed(by: .nan, around: anchor).scale == 0.05)
        let fit = GraphViewport(fitting: .init(x: -50, y: 0, width: 400, height: 100), width: 200, height: 200)
        #expect(fit.scale == 0.5 && fit.view(.init(x: -50, y: 50)) == .init(x: 0, y: 100))
        let shown = fit.revealing(.init(x: 340, y: 0, width: 100, height: 50), width: 200, height: 200)
        #expect(shown.view(GraphRect(x: 340, y: 0, width: 100, height: 50)).maxX == 184)
        #expect(shown.offset.y == fit.offset.y)
    }

    @Test func hitsFollowTheDrawingOrder() throws {
        let interaction = GraphInteraction(try Example.scene("prepared-directed-network.json"))
        #expect(interaction.element(at: .init(x: 10, y: 110)) == .node("entry"))
        #expect(interaction.element(at: .init(x: 400, y: 107)) == .edge("e2"))
        #expect(interaction.element(at: .init(x: 400, y: 117)) == .edge("e3"))
        #expect(interaction.element(at: .init(x: 512, y: 70)) == .edge("e5"), "the loop is hit on its curve")
        #expect(interaction.element(at: .init(x: 300, y: 20)) == nil)
        let box = GraphRect(x: 0, y: 0, width: 100, height: 100)
        let scene = try GraphScene(nodes: [], groups: [.init(id: "outer", frame: box), .init(id: "inner", parent: "outer", frame: box.insetBy(20))], edges: [])
        #expect(GraphInteraction(scene).element(at: .init(x: 50, y: 50)) == .group("inner"))
        #expect(GraphInteraction(scene).element(at: .init(x: 5, y: 50)) == .group("outer"))
    }

    @Test func keyboardOrderAndArrows() throws {
        let interaction = GraphInteraction(try Example.scene("prepared-directed-network.json"))
        #expect(interaction.element(following: nil) == .node("entry"))
        #expect(interaction.element(following: .node("idle")) == .edge("e1"))
        #expect(interaction.element(following: .node("entry"), backward: true) == nil)
        #expect(interaction.node(from: "entry", towards: .right) == "review")
        #expect(interaction.node(from: "entry", towards: .up) == "idle")
        #expect(interaction.node(from: "idle", towards: .up) == nil)
    }

    @Test func accessibilityNamesConnections() throws {
        let elements = GraphInteraction(try Example.scene("prepared-directed-network.json")).accessibilityElements()
        #expect(elements.prefix(5).map(\.label) == ["Input", "Prüfung", "Draw", "Save", "Isolated"])
        #expect(elements[1].value == "Connects to Draw, Draw")
        #expect(elements[5].label == "Input to Prüfung")
        #expect(elements.count == 11)
        #expect(GraphVocabulary.german.select == "Auswählen" && GraphVocabulary.english.open == "Open")
    }

    @Test func framesCoverEverySection() throws {
        func line(_ x: Double) -> GraphSection { GraphSection(polyline: [.init(x: x, y: 0), .init(x: x + 10, y: 5)])! }
        let scene = try GraphScene(nodes: [.init(node("a"), origin: .init(x: 0, y: 50))], groups: [.init(id: "g", frame: .init(x: 1, y: 2, width: 3, height: 4))],
                                   edges: [.init(id: "e", source: .node("a"), target: .node("a"), sections: [line(0), line(40)])])
        let interaction = GraphInteraction(scene)
        #expect(interaction.frame(of: .edge("e")) == .init(x: 0, y: 0, width: 50, height: 5))
        #expect(interaction.frame(of: .group("g")) == .init(x: 1, y: 2, width: 3, height: 4))
        #expect(interaction.frame(of: .node("a"))?.y == 50 && interaction.frame(of: .edge("none")) == nil)
    }
}

/// The behavior of `GraphBrowser`, without its view.
@Suite struct NavigationTests {
    private let size = GraphNavigation.Size(width: 300, height: 200)

    private func network() throws -> (GraphInteraction, GraphRect) {
        let scene = try Example.scene("prepared-directed-network.json")
        return (GraphInteraction(scene), GraphDrawing(scene, style: .light).canvas)
    }

    private func isClose(_ a: GraphViewport, _ b: GraphViewport) -> Bool {
        abs(a.scale - b.scale) < 1e-9 && abs(a.offset.x - b.offset.x) < 1e-6 && abs(a.offset.y - b.offset.y) < 1e-6
    }

    @Test func fitsUntilThePersonMovesTheScene() throws {
        let (interaction, canvas) = try network()
        var navigation = GraphNavigation()
        let fitted = navigation.viewport(showing: canvas, in: size)
        #expect(fitted == GraphViewport(fitting: canvas, width: 300, height: 200))
        #expect(navigation.viewport(showing: canvas, in: .init(width: 150, height: 100)).scale < fitted.scale, "follows the window")
        #expect(navigation.press(.character("+"), in: interaction, viewport: fitted, size: size) == .handled)
        let zoomed = navigation.viewport(showing: canvas, in: size), center = GraphPoint(x: 150, y: 100)
        #expect(abs(zoomed.scale / fitted.scale - 1.25) < 1e-9)
        #expect(isClose(GraphViewport(offset: zoomed.scene(center)), GraphViewport(offset: fitted.scene(center))), "zooms around the middle")
        #expect(navigation.viewport(showing: canvas, in: .init(width: 150, height: 100)) == zoomed, "stays put now")
        _ = navigation.press(.character("-"), in: interaction, viewport: zoomed, size: size)
        #expect(isClose(navigation.viewport(showing: canvas, in: size), fitted))
        _ = navigation.press(.character("0"), in: interaction, viewport: zoomed, size: size)
        #expect(navigation.moved == nil)
        #expect(navigation.press(.character("x"), in: interaction, viewport: fitted, size: size) == .ignored && navigation.moved == nil)
    }

    @Test func keysSelectRevealActivateAndClear() throws {
        let (interaction, _) = try network()
        // Large enough that most of the scene is outside of the window.
        let start = GraphViewport(scale: 1.2)
        var navigation = GraphNavigation()
        func press(_ key: GraphNavigation.Key) -> GraphNavigation.Outcome {
            navigation.press(key, in: interaction, viewport: navigation.moved ?? start, size: size)
        }
        #expect(press(.escape) == .ignored && press(.enter) == .ignored, "nothing is selected")
        #expect(press(.arrow(.right)) == .handled && navigation.selection == .node("entry"), "starts with the first element")
        #expect(press(.arrow(.right)) == .handled && navigation.selection == .node("review"))
        let frame = try #require(interaction.frame(of: .node("review"))), shown = try #require(navigation.moved).view(frame)
        #expect(shown.x >= 0 && shown.y >= 0 && shown.maxX <= 300 && shown.maxY <= 200, "the selection moves into view: \(shown)")
        #expect(press(.enter) == .activate(.node("review")))
        #expect(press(.character("p")) == .handled && navigation.selection == .node("entry"))
        #expect(press(.character("p")) == .ignored && navigation.selection == .node("entry"), "stops at the first")
        var visited: [GraphElementID] = [.node("entry")]
        while press(.character("n")) == .handled, let next = navigation.selection { visited.append(next) }
        #expect(visited == interaction.readingOrder)
        #expect(press(.escape) == .handled && navigation.selection == nil)
        navigation.selection = .node("idle")
        #expect(press(.arrow(.up)) == .ignored && navigation.selection == .node("idle"), "nothing on that side")
    }

    @Test func tapsSelectAtEveryZoom() throws {
        let (interaction, _) = try network()
        for scale in [0.25, 1, 4] {
            let viewport = GraphViewport(scale: scale, offset: .init(x: 30, y: -12))
            var navigation = GraphNavigation()
            navigation.tap(at: viewport.view(GraphPoint(x: 10, y: 110)), in: interaction, viewport: viewport)
            #expect(navigation.selection == .node("entry"))
            // A route is hit up to eight points beside it on the screen.
            let route = viewport.view(GraphPoint(x: 512, y: 70))
            navigation.tap(at: route, in: interaction, viewport: viewport)
            #expect(navigation.selection == .edge("e5"))
            navigation.tap(at: viewport.view(GraphPoint(x: 300, y: -400)), in: interaction, viewport: viewport)
            #expect(navigation.selection == nil && navigation.moved == nil)
        }
    }

    @Test func dragAndPinchCombine() {
        let start = GraphViewport(scale: 1, offset: .init(x: 5, y: 5)), anchor = GraphPoint(x: 100, y: 50)
        var navigation = GraphNavigation()
        navigation.drag(by: .init(x: 10, y: 0), from: start)
        navigation.drag(by: .init(x: 30, y: -8), from: navigation.moved!)
        #expect(navigation.moved == start.panned(x: 30, y: -8), "translations are totals, not steps")
        navigation.pinch(by: 2, around: anchor, from: navigation.moved!)
        let both = navigation.moved!
        #expect(both.scale == 2)
        // Ending one keeps the picture still, and the other goes on from there.
        var dragEndsFirst = navigation, pinchEndsFirst = navigation
        dragEndsFirst.endDrag()
        dragEndsFirst.pinch(by: 2, around: anchor, from: both)
        #expect(isClose(dragEndsFirst.moved!, both))
        pinchEndsFirst.endPinch()
        pinchEndsFirst.drag(by: .init(x: 30, y: -8), from: both)
        #expect(isClose(pinchEndsFirst.moved!, both))
        pinchEndsFirst.drag(by: .init(x: 31, y: -8), from: both)
        #expect(isClose(pinchEndsFirst.moved!, both.panned(x: 1, y: 0)))
        pinchEndsFirst.endDrag()
        pinchEndsFirst.drag(by: .init(x: 1, y: 1), from: both)
        #expect(isClose(pinchEndsFirst.moved!, both.panned(x: 1, y: 1)), "a new gesture starts fresh")
    }
}
