// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI) && canImport(PDFKit)
#if VectorKit
import GraphGraphicsVectorKit
#endif
import CoreGraphics
import Foundation
import GraphGraphicsCore
import GraphGraphicsPDF
import GraphGraphicsSwiftUI
import ImageIO
import PDFKit
import SwiftUI
import Testing

/// Scenes with measured labels, one per profile.
@MainActor enum Samples {
    static let text = GraphText(font: .init(size: 12))

    static func tree() throws -> [TreeItem] {
        let labels: [(NodeID, String, NodeID?)] = [
            ("root", "Dokumentation", nil), ("a", "Grüße", "root"), ("b", "日本語テキスト", "root"), ("c", "نص عربي", "root"),
            ("a1", "Installation", "a"), ("a2", "Donaudampfschifffahrt", "a"), ("b1", "👩‍👩‍👧 emoji", "b"),
        ]
        return try labels.map { TreeItem(try text.node(id: $0.0, label: $0.1), parent: $0.2) }
    }

    static func all() throws -> [(String, GraphScene)] {
        let tree = try tree()
        return [
            ("indented-tree", try IndentedTreeLayout().layout(tree)), ("tidy-tree", try TidyTreeLayout().layout(tree)),
            ("radial-node-tree", try RadialTreeLayout().layout(tree)), ("mindmap", try MindMapLayout().layout(tree)),
            ("prepared-directed-network", try network()), ("swimlane", try swimlane()),
            ("line-styles", try lines()),
            ("valued-network", try values()), ("table-graph", try tables()),
        ]
    }

    /// The layouts of Documentation/LayoutMatrix.md with their examples, measured again with the font that draws them.
    static func examples() throws -> [(String, GraphScene)] {
        func place<Layout: GraphLayoutProvider>(_ name: String, _ layout: Layout) throws -> (String, GraphScene) where Layout.Input: Decodable {
            let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Examples")
            let source = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(name + ".json")))
            let input = try JSONDecoder().decode(Layout.Input.self, from: JSONSerialization.data(withJSONObject: measured(source)))
            return (name, try layout.layout(input))
        }
        return [
            try place("tournament-bracket", TournamentBracketLayout()), try place("structured-data", StructuredDataLayout()),
            try place("cause-effect", CauseEffectLayout()), try place("containment", ContainmentLayout()),
            try place("process-cycle", ProcessCycleLayout()), try place("organization-chart", OrganizationChartLayout()),
            try place("family-tree", FamilyTreeLayout()), try place("ring-network", RingNetworkLayout()),
            try place("bipartite-network", BipartiteNetworkLayout()), try place("bundled-network", BundledNetworkLayout()),
            try place("causal-loop", CausalLoopLayout()), try place("decision-tree", DecisionTreeLayout()),
            try place("fault-tree", FaultTreeLayout()), try place("bow-tie", BowTieLayout()),
            try place("entity-relationship", TableGraphLayout()), try place("data-lineage", TableGraphLayout()),
        ]
    }

    /// Boxes that are too narrow for their text on this system become wider, nothing becomes smaller.
    private static func measured(_ value: Any) -> Any {
        if let list = value as? [Any] { return list.map(measured) }
        guard var object = value as? [String: Any] else { return value }
        for (key, part) in object { object[key] = measured(part) }
        guard let width = object["width"] as? Double else { return object }
        if let words = object["text"] as? String {
            object["width"] = max(width, text.measure(lines: words).width)
        } else if let words = object["label"] as? String, !words.isEmpty {
            let symbol = object["symbol"] == nil ? 0 : GraphSymbol.size + GraphSymbol.spacing
            object["width"] = max(width, text.measure(lines: words).width + symbol + 16)
        }
        return object
    }

    /// Every outline a node can have.
    static func swimlane() throws -> GraphScene {
        let nodes = try GraphNodeShape.allCases.enumerated().map { index, shape in
            try text.node(id: .init(shape.rawValue), label: "Prüfung", group: index % 2 == 0 ? "a" : "b", shape: shape)
        }
        return try SwimlaneLayout().layout(MeasuredGraph(direction: .right, nodes: nodes, groups: [
            .init(id: "a", label: text.measure("Büro")), .init(id: "b", label: text.measure("Lager")),
        ], edges: zip(nodes, nodes.dropFirst()).map { .init(id: .init("to-" + $1.id.rawValue), source: .node($0.id), target: .node($1.id), label: text.measure("ja")) }))
    }

    /// Dashed, dotted, thick and colored lines, and a solid one after them that must not inherit anything.
    /// They are long, so that the comparison is about the lines and not about the text in the boxes.
    static func lines() throws -> GraphScene {
        let ids = ["a", "b", "c", "d", "e", "f"], nodes = try ids.map { try text.node(id: .init($0), label: "Schritt \($0)") }
        let lines: [GraphLine?] = [.dashed, .dotted, .thick, GraphLine(.dashed, width: 2, color: .init(hex: 0xC6283C)), nil]
        return try ProcessChainLayout(stepGap: 160).layout(MeasuredGraph(direction: .right, nodes: nodes, edges: zip(ids, ids.dropFirst()).enumerated().map {
            .init(id: .init("e\($0)"), source: .node(.init($1.0)), target: .node(.init($1.1)), arrows: $0 % 2 == 0 ? .forward : .both, line: lines[$0])
        }))
    }

    /// Colored circles with captions, hulls, widths of lines and a legend.
    static func values() throws -> GraphScene {
        let colors = [GraphColor(hex: 0x2F6FB7), .init(hex: 0xD9822B)], names = ["Köln", "Bonn", "Mainz", "Trier"]
        let nodes = try names.enumerated().map { index, name in
            let side = GraphValueScale.side(Double(4 - index), maximum: 4)
            return try MeasuredNode(id: .init(name), label: "\(4 - index)", width: side, height: side, group: index < 2 ? "a" : "b", shape: .circle,
                                    color: colors[index / 2], caption: text.measure(lines: name + "\nam Fluss"))
        }
        return try ForceNetworkLayout(edgeLength: 90).layout(MeasuredGraph(nodes: nodes, groups: [
            .init(id: "a", label: text.measure("Norden"), color: colors[0]), .init(id: "b", label: text.measure("Süden"), color: colors[1]),
        ], edges: zip(names, names.dropFirst()).enumerated().map {
            .init(id: .init("e\($0)"), source: .node(.init($1.0)), target: .node(.init($1.1)), arrows: .none, line: .init(width: Double($0 * 2 + 1)))
        })).withLegend([.init(text.measure("Norden"), color: colors[0]), .init(text.measure("Süden"), color: colors[1]), .init(text.measure("geplant"), line: .dashed)])
    }

    /// The marks at the ends of relations.
    static func tables() throws -> GraphScene {
        func table(_ id: String, _ rows: [String]) throws -> TableGraph.Table {
            .init(id: .init(id), title: text.measure(id), rows: try rows.map { try text.node(id: .init("\(id).\($0)"), label: $0, verticalPadding: 3) })
        }
        return try TableGraphLayout(columnGap: 170).layout(.init(tables: [table("Kunde", ["Nummer", "Name"]), table("Auftrag", ["Nummer", "Kunde", "Datum"])], links: [
            .init(id: "e1", source: .node("Kunde.Nummer"), target: .node("Auftrag.Kunde"), sourceEnd: .one, targetEnd: .zeroOrMany, label: text.measure("erteilt")),
            .init(id: "e2", source: .node("Kunde.Name"), target: .node("Auftrag.Datum"), sourceEnd: .zeroOrOne, targetEnd: .oneOrMany),
        ]))
    }

    static func network() throws -> GraphScene {
        let a = try text.node(id: "a", label: "Eingabe", group: "g"), b = try text.node(id: "b", label: "Prüfung")
        let top = 30.0, left = 20.0, right = 220.0
        let y = top + a.height / 2
        return try GraphScene(
            nodes: [.init(a, origin: .init(x: left, y: top)), .init(b, origin: .init(x: right, y: top))],
            groups: [.init(id: "g", frame: .init(x: 0, y: 0, width: left + a.width + 20, height: 80), label: .init("Gruppe", frame: .init(x: 10, y: 4, width: 60, height: 18)))],
            edges: [
                .init(id: "e1", source: "a", target: "b", arrows: .forward, points: [.init(x: left + a.width, y: y), .init(x: right, y: y)]),
                .init(id: "e2", source: .node("b"), target: .node("a"), arrows: .both, sections: [
                    .init(start: .init(x: right + 20, y: top + b.height), segments: [
                        .cubic(.init(x: right + 20, y: 140), .init(x: left + 30, y: 140), to: .init(x: left + 30, y: top + a.height)),
                    ]),
                ], label: .init("zurück", frame: .init(x: 120, y: 130, width: 50, height: 16))),
            ])
    }
}

/// Mean absolute difference of two images per channel, from 0 to 1, on white.
/// `ignored` holds pixel rectangles from the top left that count as equal.
private func difference(_ a: CGImage, _ b: CGImage, ignoring ignored: [CGRect] = []) throws -> Double {
    func pixels(_ image: CGImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: a.width * a.height * 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(data: buffer.baseAddress, width: a.width, height: a.height, bitsPerComponent: 8, bytesPerRow: a.width * 4,
                                                 space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            let box = CGRect(x: 0, y: 0, width: a.width, height: a.height)
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            context.fill(box)
            context.draw(image, in: box)
            // The context counts from the bottom left.
            for rect in ignored { context.fill(CGRect(x: rect.minX, y: Double(a.height) - rect.maxY, width: rect.width, height: rect.height)) }
        }
        return bytes
    }
    let x = try pixels(a), y = try pixels(b)
    return Double(zip(x, y).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(x.count) / 255
}

/// How dark each pixel is on white, from 0 to 1.
private struct Ink {
    let width, height: Int
    private let values: [Float]

    init(_ image: CGImage) throws {
        let width = image.width, height = image.height
        self.width = width
        self.height = height
        var bytes = [UInt8](repeating: 0, count: width * height)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                                 space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            let box = CGRect(x: 0, y: 0, width: width, height: height)
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(box)
            context.draw(image, in: box)
        }
        values = bytes.map { 1 - Float($0) / 255 }
    }

    /// The ink of one pixel, none outside of the image.
    func at(_ x: Int, _ y: Int) -> Double {
        x >= 0 && y >= 0 && x < width && y < height ? Double(values[y * width + x]) : 0
    }

    /// The pixels of a box in scene coordinates.
    func pixels(in frame: GraphRect, canvas: GraphRect, scale: Double) -> [(x: Int, y: Int)] {
        let left = max(0, Int(((frame.x - canvas.x) * scale).rounded(.down))), right = min(width, Int(((frame.maxX - canvas.x) * scale).rounded(.up)))
        let top = max(0, Int(((frame.y - canvas.y) * scale).rounded(.down))), bottom = min(height, Int(((frame.maxY - canvas.y) * scale).rounded(.up)))
        return (top..<max(top, bottom)).flatMap { y in (left..<max(left, right)).map { (x: $0, y: y) } }
    }

    func amount(at pixels: [(x: Int, y: Int)]) -> Double { pixels.reduce(0) { $0 + at($1.x, $1.y) } }

    func amount(in frame: GraphRect, canvas: GraphRect, scale: Double) -> Double {
        amount(at: pixels(in: frame, canvas: canvas, scale: scale))
    }
}

/// A label or route of a scene, and the same scene without it.
private struct Part {
    let name: String
    let frame: GraphRect
    let without: GraphScene
    var isRoute = false

    /// Everything visible, one part at a time. An invisible part keeps its place, so that the page stays the same.
    static func all(_ scene: GraphScene) throws -> [Part] {
        func with(nodes: [GraphScene.Node]? = nil, groups: [GraphScene.Group]? = nil, edges: [GraphScene.Edge]? = nil, legend: [GraphScene.LegendItem]? = nil) throws -> GraphScene {
            try GraphScene(nodes: nodes ?? scene.nodes, groups: groups ?? scene.groups, edges: edges ?? scene.edges, legend: legend ?? scene.legend)
        }
        func node(_ node: GraphScene.Node, label: String, caption: MeasuredLabel?) throws -> GraphScene.Node {
            let value = node.value
            let changed = try MeasuredNode(id: node.id, label: label, width: value.width, height: value.height, group: value.group, symbol: label.isEmpty ? nil : value.symbol, shape: value.shape,
                                           detailLines: label.isEmpty ? 0 : value.detailLines, color: value.color, caption: caption)
            return .init(changed, origin: node.origin, captionCenter: node.caption?.frame.center)
        }
        func edge(_ edge: GraphScene.Edge, label: GraphScene.Label?, line: GraphLine?) -> GraphScene.Edge {
            .init(id: edge.id, source: edge.source, target: edge.target, arrows: edge.arrows, sections: edge.sections, label: label, line: line, sourceEnd: edge.sourceEnd, targetEnd: edge.targetEnd)
        }
        func blank(_ label: GraphScene.Label) -> GraphScene.Label { .init(" ", frame: label.frame) }
        var parts: [Part] = []
        for (index, value) in scene.nodes.enumerated() {
            var nodes = scene.nodes
            if !value.value.label.isEmpty {
                nodes[index] = try node(value, label: "", caption: value.value.caption)
                parts.append(.init(name: "label \(value.id)", frame: value.frame, without: try with(nodes: nodes)))
            }
            if let caption = value.caption {
                nodes[index] = try node(value, label: value.value.label, caption: .init(" ", width: caption.frame.width, height: caption.frame.height))
                parts.append(.init(name: "caption \(value.id)", frame: caption.frame, without: try with(nodes: nodes)))
            }
        }
        for (index, group) in scene.groups.enumerated() {
            guard let label = group.label else { continue }
            var groups = scene.groups
            groups[index] = .init(id: group.id, parent: group.parent, frame: group.frame, label: blank(label), outline: group.outline, color: group.color)
            parts.append(.init(name: "label \(group.id)", frame: label.frame, without: try with(groups: groups)))
        }
        for (index, item) in scene.legend.enumerated() {
            var legend = scene.legend
            let label = MeasuredLabel(" ", width: item.entry.label.width, height: item.entry.label.height)
            let entry: GraphLegendEntry = if let line = item.entry.line { .init(label, line: line) } else { .init(label, color: item.entry.color, shape: item.entry.shape) }
            legend[index] = .init(entry, origin: item.origin)
            parts.append(.init(name: "legend \(item.entry.label.text)", frame: item.frame, without: try with(legend: legend)))
        }
        let interaction = GraphInteraction(scene)
        for (index, value) in scene.edges.enumerated() where !value.isConstraint {
            var edges = scene.edges
            if let label = value.label {
                edges[index] = edge(value, label: blank(label), line: value.line)
                parts.append(.init(name: "label \(value.id)", frame: label.frame, without: try with(edges: edges)))
            }
            let clear = GraphColor(red: 0, green: 0, blue: 0, alpha: 0)
            edges[index] = edge(value, label: value.label, line: .init(value.line?.pattern ?? .solid, width: value.line?.width ?? 1, color: clear))
            // Room for the pen, for marks at the ends, and for a line that is exactly horizontal.
            let bounds = try #require(interaction.frame(of: .edge(value.id)))
            parts.append(.init(name: "route \(value.id)", frame: bounds.insetBy(-6), without: try with(edges: edges), isRoute: true))
        }
        return parts
    }
}

/// How much of the ink of every part an image shows, compared with the reference: 1 is the same, 0 is missing.
///
/// A mean over the page misses small parts: all labels together are less than one percent of it.
/// The box around a route also holds other nodes and lines, and routes of an indented tree share a
/// trunk. So for routes only the pixels count that clearly change without it, and their neighbors.
/// For words it is the box around such pixels: SwiftUI blends the border of a node differently, and
/// around a short word in a wide row that is as much as a quarter of its ink.
/// White words on a dark node take ink away, so the amount of a part can be negative.
private struct Reference {
    struct Share {
        let part: Part
        let pixels: [(x: Int, y: Int)]
        let background, expected: Double
    }

    let shares: [Share]

    init(_ scene: GraphScene, scale: Double) throws {
        let renderer = GraphRenderer(scene), canvas = renderer.drawing.canvas
        let reference = try Ink(renderer.image(scale: scale))
        var result: [Share] = []
        for part in try Part.all(scene) {
            let other = GraphRenderer(part.without)
            try #require(other.drawing.canvas == canvas, "\(part.name)")
            let without = try Ink(other.image(scale: scale))
            var pixels = reference.pixels(in: part.frame, canvas: canvas, scale: scale)
            func changes(_ x: Int, _ y: Int) -> Bool { abs(reference.at(x, y) - without.at(x, y)) > 0.2 }
            if part.isRoute {
                pixels = pixels.filter { p in (-1...1).contains { dy in (-1...1).contains { dx in changes(p.x + dx, p.y + dy) } } }
            } else {
                // The box around the words. Letters may move a little inside of it.
                let words = pixels.filter { changes($0.x, $0.y) }, room = Int((1.5 * scale).rounded(.up))
                let left = (words.map(\.x).min() ?? 0) - room, right = (words.map(\.x).max() ?? 0) + room
                let top = (words.map(\.y).min() ?? 0) - room, bottom = (words.map(\.y).max() ?? 0) + room
                pixels = pixels.filter { $0.x >= left && $0.x <= right && $0.y >= top && $0.y <= bottom }
            }
            let background = without.amount(at: pixels), expected = reference.amount(at: pixels) - background
            #expect(abs(expected) > 1, "\(part.name) has ink")
            result.append(.init(part: part, pixels: pixels, background: background, expected: expected))
        }
        shares = result
    }

    func compare(_ image: CGImage) throws -> [(part: Part, share: Double)] {
        let candidate = try Ink(image)
        return shares.map { ($0.part, (candidate.amount(at: $0.pixels) - $0.background) / $0.expected) }
    }

    /// Several tests compare with the same scene.
    @MainActor private static var known: [String: Reference] = [:]

    @MainActor static func of(_ name: String, _ scene: GraphScene, scale: Double) throws -> Reference {
        let key = "\(name)@\(scale)"
        if let reference = known[key] { return reference }
        let reference = try Reference(scene, scale: scale)
        known[key] = reference
        return reference
    }
}

private func rasterize(_ pdf: Data, scale: Double) throws -> CGImage {
    let provider = try #require(CGDataProvider(data: pdf as CFData))
    let page = try #require(CGPDFDocument(provider)?.page(at: 1))
    let box = page.getBoxRect(.mediaBox)
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let width = Int((box.width * scale).rounded(.up)), height = Int((box.height * scale).rounded(.up))
    let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    // Fits the page to the pixel grid from the top, as the bitmap renderer does.
    context.translateBy(x: 0, y: Double(context.height) - box.height * scale)
    context.scaleBy(x: scale, y: scale)
    context.drawPDFPage(page)
    return try #require(context.makeImage())
}

/// Set GRAPH_IMAGES to a folder to keep the images and documents of a run.
private func keep(_ name: String, _ image: CGImage) {
    guard let folder = ProcessInfo.processInfo.environment["GRAPH_IMAGES"] else { return }
    let url = URL(fileURLWithPath: folder).appendingPathComponent(name + ".png")
    if let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }
}

private func keep(_ name: String, pdf: Data) {
    guard let folder = ProcessInfo.processInfo.environment["GRAPH_IMAGES"] else { return }
    try? pdf.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".pdf"))
}

@MainActor @Suite struct RenderingTests {
    /// A width of 0 means no border, not a hairline. The selection stays visible.
    @Test func borderlessNodesShowTheirSelection() throws {
        let scene = try GraphScene(nodes: [.init(.init(id: "a", label: "", width: 60, height: 30), origin: .init(x: 0, y: 0))], edges: [])
        var style = GraphStyle.light
        (style.nodeFill, style.nodeStroke, style.selection) = (.init(hex: 0xFFFFFF), .init(hex: 0), .init(hex: 0))
        func ink(_ selection: Set<GraphElementID> = []) throws -> Double {
            let renderer = GraphRenderer(scene, style: style), canvas = renderer.drawing.canvas
            return try Ink(renderer.image(scale: 2, selection: selection)).amount(in: canvas, canvas: canvas, scale: 2)
        }
        #expect(try ink() > 100)
        style.nodeBorderWidth = 0
        #expect(try ink() < 1)
        #expect(try ink([.node("a")]) > 100)
    }

    /// The left upper quarter of each cell is dark, and the gradient of a group gets darker downwards, in bitmap and PDF.
    @Test func nodesHaveTheirPattern() throws {
        let scene = try GraphScene(nodes: [.init(.init(id: "a", label: "", width: 80, height: 64), origin: .init(x: 0, y: 0))], edges: [])
        var style = GraphStyle.light
        (style.nodeBorderWidth, style.cornerRadius, style.margin, style.lineWidth, style.markerWidth, style.background) = (0, 0, 0, 0, 0, .init(hex: 0xFFFFFF))
        func colors(_ fill: GraphFill, at points: [(Int, Int)]) throws -> [[Int]] {
            style.nodePattern = fill
            let renderer = GraphRenderer(scene, style: style)
            return try [renderer.image(scale: 1), rasterize(renderer.pdf(), scale: 1)].map { image in
                let context = try #require(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                                     space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
                return points.map { Int(bytes[($0.1 * image.width + $0.0) * 4]) }
            }
        }
        let pale = GraphColor(hex: 0xFFFFFF), quiet = GraphColor(hex: 0xC0E0FF)
        let tile = GraphFill.tile(.init(width: 16, height: 16, background: pale, shapes: [.init(.rectangle(x: 0, y: 0, width: 8, height: 8), color: quiet)]))
        for drawn in try colors(tile, at: [(4, 4), (12, 4), (4, 12), (36, 36)]) {
            #expect(zip(drawn, [0xC0, 0xFF, 0xFF, 0xC0]).allSatisfy { abs($0 - $1) <= 8 }, "\(drawn)")
        }
        for drawn in try colors(.gradient(angle: 90, stops: [.init(offset: 0, color: pale), .init(offset: 1, color: quiet)]), at: [(40, 2), (40, 32), (40, 61)]) {
            #expect(zip(drawn, [0xFF, 0xE0, 0xC0]).allSatisfy { abs($0 - $1) <= 8 }, "\(drawn)")
        }
    }

    @Test func canvasBitmapAndPDFShowTheSameDrawing() throws {
        for (name, scene) in try Samples.all() { for scale in [1.0, 2.0, 3.0] { try compare(name, scene, scale: scale) } }
    }

    /// The same for each of the layouts in Documentation/LayoutMatrix.md.
    @Test func examplesLookTheSameInCanvasBitmapAndPDF() throws {
        for (name, scene) in try Samples.examples() { try compare(name, scene, scale: 2) }
    }

    private func compare(_ name: String, _ scene: GraphScene, scale: Double) throws {
        let renderer = GraphRenderer(scene)
        let bitmap = try renderer.image(scale: scale)
        let document = try rasterize(renderer.pdf(), scale: scale)
        let snapshot = ImageRenderer(content: GraphSceneView(scene: scene))
        snapshot.scale = scale
        let canvas = try #require(snapshot.cgImage)
        #expect(abs(canvas.width - bitmap.width) <= 1 && abs(canvas.height - bitmap.height) <= 1)
        let pdfDifference = try difference(bitmap, document), canvasDifference = try difference(bitmap, canvas)
        print("image comparison \(name) @\(Int(scale))x: PDF \(pdfDifference), Canvas \(canvasDifference)")
        #expect(pdfDifference < 0.005, "\(name) PDF")
        #expect(canvasDifference < 0.005, "\(name) Canvas")
        let reference = try Reference.of(name, scene, scale: scale)
        for (output, image) in [("PDF", document), ("Canvas", canvas)] {
            let shares = try reference.compare(image)
            print("ink \(name) @\(Int(scale))x \(output): \(shares.map { $0.share }.min() ?? 1) to \(shares.map { $0.share }.max() ?? 1)")
            for (part, share) in shares { #expect((0.75...1.25).contains(share), "\(name) \(output) @\(scale)x: \(part.name) has \(share) of its ink") }
        }
        if scale == 2 {
            keep("\(name)-canvas", canvas)
            keep("\(name)-pdf", document)
        }
    }

    /// The comparison above has to fail for every single label or line that is missing.
    @Test func comparisonNoticesEveryMissingPart() throws {
        for (name, scene) in try Samples.all() + Samples.examples() {
            let reference = try Reference.of(name, scene, scale: 2)
            #expect(reference.shares.count >= scene.edges.count, "\(name)")
            for (index, share) in reference.shares.enumerated() {
                let broken = try reference.compare(GraphRenderer(share.part.without).image(scale: 2))[index]
                #expect(abs(broken.share) < 0.01, "\(name): \(share.part.name)")
            }
        }
    }

    /// `GraphBrowser` fits the scene. In a window of the natural size that is the static drawing.
    @Test func browserShowsTheSceneAndTheSelection() throws {
        func image(_ view: some View, width: Double, height: Double) throws -> CGImage {
            let renderer = ImageRenderer(content: view.frame(width: width, height: height))
            renderer.scale = 2
            return try #require(renderer.cgImage)
        }
        for (name, scene) in try Samples.all() + Samples.examples() {
            let canvas = GraphRenderer(scene).drawing.canvas
            let browser = try image(GraphBrowser(scene: scene, selection: .constant(nil)), width: canvas.width, height: canvas.height)
            for (part, share) in try Reference.of(name, scene, scale: 2).compare(browser) { #expect((0.75...1.25).contains(share), "\(name): \(part.name) has \(share) of its ink") }
            let selected = try image(GraphBrowser(scene: scene, selection: .constant(GraphElementID.node(scene.nodes[0].id))), width: canvas.width, height: canvas.height)
            #expect(try difference(browser, selected) > 0, "\(name): the selection is visible")
            // A smaller window shows all of it, smaller.
            let small = try Ink(image(GraphBrowser(scene: scene, selection: .constant(nil)), width: canvas.width / 2, height: canvas.height / 2))
            let window = GraphRect(x: 0, y: 0, width: canvas.width / 2, height: canvas.height / 2)
            for node in scene.nodes {
                let frame = GraphRect(x: (node.frame.x - canvas.x) / 2, y: (node.frame.y - canvas.y) / 2, width: node.frame.width / 2, height: node.frame.height / 2)
                #expect(small.amount(in: frame, canvas: window, scale: 2) > 0, "\(name): \(node.id)")
            }
            keep("\(name)-browser", selected)
        }
    }

#if VectorKit
    /// The SVG goes through a second engine, so a mistake in the export can't hide behind the native renderer.
    @Test func svgThroughVectorKitShowsTheSameDrawing() throws {
        // Swift-VectorKit draws Japanese and emoji a little smaller than Core Text, so the letters are a few
        // pixels apart. The comparison leaves this text out, but its ink has to match like any other.
        let smaller: Set<String> = ["日本語テキスト", "👩‍👩‍👧 emoji"]
        let samples = try Samples.all(), examples = try Samples.examples()
        for (index, (name, scene)) in (samples + examples).enumerated() {
            let bitmap = try GraphRenderer(scene).image(scale: 2)
            let canvas = GraphRenderer(scene).drawing.canvas
            let ignored = scene.nodes.filter { smaller.contains($0.value.label) }.map { node in
                CGRect(x: (node.frame.x - canvas.x) * 2, y: (node.frame.y - canvas.y) * 2, width: node.frame.width * 2, height: node.frame.height * 2)
                    .insetBy(dx: 6, dy: 6)
            }
            let exporter = SVGExporter(title: name)
            let png = try exporter.png(scene, scale: 2)
            let source = try #require(CGImageSourceCreateWithData(png.data as CFData, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(abs(image.width - bitmap.width) <= 1 && abs(image.height - bitmap.height) <= 1, "one SVG unit is one point")
            let svgDifference = try difference(bitmap, image, ignoring: ignored)
            let pdf = try exporter.pdf(scene)
            let pdfDifference = try difference(bitmap, rasterize(pdf.data, scale: 2), ignoring: ignored)
            print("image comparison \(name) @2x: SVG PNG \(svgDifference), SVG PDF \(pdfDifference)")
            // Core Text sets letters on whole pixels, the other engine doesn't, and its letters are lighter. This adds up
            // with the number of words: the tables of the examples are full of them. The ink of each part is checked below.
            #expect(svgDifference < (index < samples.count ? 0.01 : 0.012), "\(name)")
            #expect(pdfDifference < 0.01, "\(name)")
            let shares = try Reference.of(name, scene, scale: 2).compare(image)
            print("ink \(name) @2x SVG: \(shares.map { "\($0.part.name) \(($0.share * 100).rounded() / 100)" }.joined(separator: ", "))")
            for (part, share) in shares {
                #expect((0.6...1.4).contains(share), "\(name): \(part.name) has \(share) of its ink")
            }
            let text = try #require(PDFDocument(data: pdf.data)?.string)
            // The nodes of a ring have their words beside them.
            let words = scene.nodes.map(\.value.label) + scene.nodes.compactMap(\.value.caption?.text)
            let first = try #require(words.first { !$0.isEmpty })
            // PDFKit returns underscores apart from their words, also for the native PDF, so "customer_no" isn't found as a whole.
            for part in first.split(whereSeparator: { $0 == "\n" || $0 == "_" }) { #expect(text.contains(part), "searchable text") }
            let native = try GraphRenderer(scene).pdf()
            let nativeText = PDFDocument(data: native)?.string ?? ""
            for line in Set(words.flatMap { $0.split(separator: "\n") }).sorted() where !text.contains(line) || !nativeText.contains(line) {
                print("search \(name): \(line), SVG PDF \(text.contains(line)), PDF \(nativeText.contains(line))")
            }
            keep("\(name)-svg", image)
            keep("\(name)-svg", pdf: pdf.data)
            keep("\(name)-pdf", pdf: native)
        }
    }

    /// Characters without a font all become the same box, so two different words would look alike.
    @Test func vectorKitHasGlyphsForEveryScript() throws {
        func image(_ label: String) throws -> CGImage {
            let node = try MeasuredNode(id: "a", label: label, width: 80, height: 28)
            let png = try SVGExporter().png(GraphScene(nodes: [.init(node, origin: .init(x: 0, y: 0))], edges: []), scale: 2)
            let source = try #require(CGImageSourceCreateWithData(png.data as CFData, nil))
            return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        }
        for (a, b) in [("日本", "図木"), ("한국", "나무"), ("شجرة", "رسم"), ("עץ", "גן"), ("Größe", "Grüße"), ("👩‍👩‍👧 a", "👨‍👦 a")] {
            let first = try image(a), second = try image(b)
            keep("script-\(a)", first)
            #expect(try difference(first, second) > 0.001, "\(a) and \(b)")
        }
        keep("script-emoji", try image("🌳 🎯"))
    }
#endif

    @Test func darkStyleAndSelectionKeepTheGeometry() throws {
        let scene = try Samples.network()
        var dark = GraphStyle.dark
        dark.background = .init(hex: 0x1C1C1E)
        let light = GraphRenderer(scene), night = GraphRenderer(scene, style: dark)
        #expect(light.drawing.items == night.drawing.items && light.drawing.canvas == night.drawing.canvas)
        let plain = try night.image(), selected = try night.image(selection: [.edge("e2"), .node("a")])
        #expect(plain.width == selected.width)
        #expect(try difference(plain, selected) > 0)
        keep("prepared-directed-network-dark", selected)
    }

    @Test func pdfKeepsSearchableTextAndSize() throws {
        let scene = try Samples.network()
        let renderer = GraphRenderer(scene)
        for scale in [0.5, 1, 2] {
            let document = try #require(PDFDocument(data: renderer.pdf(scale: scale, title: "Netz")))
            let page = try #require(document.page(at: 0))
            #expect(abs(page.bounds(for: .mediaBox).width - renderer.drawing.canvas.width * scale) < 0.01)
            for label in ["Eingabe", "Prüfung", "Gruppe", "zurück"] { #expect(page.string?.contains(label) == true, "\(label)") }
            #expect(document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == "Netz")
        }
        // Vector content stays small, whatever the scale.
        #expect(try renderer.pdf(scale: 20).count < 200_000)
        #expect(throws: GraphIssue.invalidGeometry) { _ = try renderer.pdf(scale: 0) }
    }

    @Test func measuredBoxesHoldTheirText() throws {
        for label in ["Grüße", "日本語テキスト", "نص عربي", "👩‍👩‍👧 emoji", "Donaudampfschifffahrtsgesellschaft", ""] {
            let size = Samples.text.measure(label), node = try Samples.text.node(id: "x", label: label)
            #expect(size.width >= 1 && size.height >= 10)
            #expect(node.width == size.width + 24 && node.height == size.height + 14)
        }
        #expect(GraphText(font: .init(name: "Helvetica", size: 12)).isAvailable)
        #expect(!GraphText(font: .init(name: "No Such Font 7", size: 12)).isAvailable)
    }
}
#endif
