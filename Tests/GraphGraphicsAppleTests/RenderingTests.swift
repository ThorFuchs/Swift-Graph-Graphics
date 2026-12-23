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
@MainActor private enum Samples {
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
            ("prepared-directed-network", try network()),
        ]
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
private func difference(_ a: CGImage, _ b: CGImage) throws -> Double {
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
        }
        return bytes
    }
    let x = try pixels(a), y = try pixels(b)
    return Double(zip(x, y).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(x.count) / 255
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

@MainActor @Suite struct RenderingTests {
    @Test func canvasBitmapAndPDFShowTheSameDrawing() throws {
        for (name, scene) in try Samples.all() {
            for scale in [1.0, 2.0, 3.0] {
                let renderer = GraphRenderer(scene)
                let bitmap = try renderer.image(scale: scale)
                let document = try rasterize(renderer.pdf(), scale: scale)
                let snapshot = ImageRenderer(content: GraphSceneView(scene: scene))
                snapshot.scale = scale
                let canvas = try #require(snapshot.cgImage)
                #expect(abs(canvas.width - bitmap.width) <= 1 && abs(canvas.height - bitmap.height) <= 1)
                let pdfDifference = try difference(bitmap, document), canvasDifference = try difference(bitmap, canvas)
                print("image comparison \(name) @\(Int(scale))x: PDF \(pdfDifference), Canvas \(canvasDifference)")
                #expect(pdfDifference < 0.02, "\(name) PDF")
                #expect(canvasDifference < 0.02, "\(name) Canvas")
                if scale == 2 {
                    keep("\(name)-canvas", canvas)
                    keep("\(name)-pdf", document)
                }
            }
            // The comparison notices a missing drawing.
            let empty = try GraphRenderer(GraphScene(nodes: scene.nodes.map { .init(try .init(id: $0.id, label: "", width: $0.value.width, height: $0.value.height), origin: $0.origin) }, edges: [])).image(scale: 1)
            #expect(try difference(GraphRenderer(scene).image(scale: 1), empty) > 0.002)
        }
    }

#if VectorKit
    /// The SVG goes through a second engine, so a mistake in the export can't hide behind the native renderer.
    @Test func svgThroughVectorKitShowsTheSameDrawing() throws {
        for (name, scene) in try Samples.all() {
            let bitmap = try GraphRenderer(scene).image(scale: 2)
            let exporter = SVGExporter(title: name)
            let png = try exporter.png(scene, scale: 2)
            let source = try #require(CGImageSourceCreateWithData(png.data as CFData, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(abs(image.width - bitmap.width) <= 1 && abs(image.height - bitmap.height) <= 1, "one SVG unit is one point")
            let svgDifference = try difference(bitmap, image)
            let pdf = try exporter.pdf(scene)
            let pdfDifference = try difference(bitmap, rasterize(pdf.data, scale: 2))
            print("image comparison \(name) @2x: SVG PNG \(svgDifference), SVG PDF \(pdfDifference)")
            #expect(svgDifference < 0.03 && pdfDifference < 0.03, "\(name)")
            let text = try #require(PDFDocument(data: pdf.data)?.string)
            #expect(text.contains(scene.nodes[0].value.label), "searchable text")
            keep("\(name)-svg", image)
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
        for (a, b) in [("日本", "図木"), ("한국", "나무"), ("شجرة", "رسم"), ("עץ", "גן"), ("Größe", "Grüße")] {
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
