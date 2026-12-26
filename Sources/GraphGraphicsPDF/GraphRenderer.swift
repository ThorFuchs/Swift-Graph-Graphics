// SPDX-License-Identifier: Apache-2.0
#if canImport(CoreText)
import CoreGraphics
import CoreText
import Foundation
import GraphGraphicsCore

public extension GraphColor {
    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
}

/// Draws a ``GraphDrawing`` with Core Graphics. The SwiftUI view, the PDF and bitmaps all use this code.
public struct GraphRenderer: Sendable {
    public let drawing: GraphDrawing
    public let style: GraphStyle
    private let text: GraphText

    public init(_ scene: GraphScene, style: GraphStyle = .light) {
        drawing = GraphDrawing(scene, style: style)
        self.style = style.usable
        text = GraphText(font: self.style.font)
    }

    /// Draws in scene coordinates. The context's y axis must point down.
    /// - Parameter selection: Elements to emphasize. Selection changes paint only.
    public func draw(in context: CGContext, selection: Set<GraphElementID> = []) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineJoin(.round)
        for item in drawing.items {
            let selected = selection.contains(item.element)
            context.setLineWidth(style.lineWidth * (selected ? 2 : 1))
            switch item.shape {
            case .box(let frame):
                let rect = CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
                let radius = min(style.cornerRadius, frame.width / 2, frame.height / 2)
                let group = item.role == .group
                let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
                context.setStrokeColor((selected ? style.selection : item.stroke ?? (group ? style.groupStroke : style.nodeStroke)).cgColor)
                // Core Graphics draws a hairline for the width 0.
                let width = style.borderWidth(item.role, selected: selected)
                context.setLineWidth(width)
                draw(path, fill: item.color ?? (group ? style.groupFill : style.nodeFill), pattern: item.color != nil ? nil : group ? style.groupPattern : style.nodePattern, stroked: width > 0, in: context)
            case .outline(let section):
                let path = CGMutablePath()
                path.addPath(section.cgPath)
                path.closeSubpath()
                let group = item.role == .group
                context.setStrokeColor((selected ? style.selection : item.stroke ?? (group ? style.groupStroke : style.nodeStroke)).cgColor)
                let width = style.borderWidth(item.role, selected: selected)
                context.setLineWidth(width)
                draw(path, fill: item.color ?? (group ? style.groupFill : style.nodeFill), pattern: item.color != nil ? nil : group ? style.groupPattern : style.nodePattern, stroked: width > 0, in: context)
            case .route(let section):
                let symbol = item.role == .node
                let width = symbol ? min(style.lineWidth, 1.1) : style.lineWidth * (item.line?.width ?? 1) * (selected ? 2 : 1)
                let dashes = item.line?.dashes(width: width) ?? []
                context.setLineWidth(width)
                context.setStrokeColor((symbol ? item.color ?? style.nodeLabel : selected ? style.selection : item.line?.color ?? style.edge).cgColor)
                if !dashes.isEmpty {
                    context.setLineDash(phase: 0, lengths: dashes.map { CGFloat($0) })
                    context.setLineCap(dashes.first == 0 ? .round : .butt)
                }
                context.addPath(section.cgPath)
                context.strokePath()
                if !dashes.isEmpty {
                    context.setLineDash(phase: 0, lengths: [])
                    context.setLineCap(.butt)
                }
            case .marker(let a, let b, let c):
                context.setFillColor((selected ? style.selection : item.line?.color ?? style.edge).cgColor)
                context.addLines(between: [a, b, c].map { CGPoint(x: $0.x, y: $0.y) })
                context.closePath()
                context.fillPath()
            case .text(let string, let frame, let alignment):
                let color = item.color ?? (item.role == .node ? (item.isDetail ? style.nodeDetail ?? style.nodeLabel : style.nodeLabel)
                    : item.role == .edge ? style.edgeLabel : style.groupLabel)
                text.draw(string, in: frame, alignment: alignment, color: color.cgColor, context: context)
            }
        }
    }

    private func draw(_ path: CGPath, fill: GraphColor, pattern: GraphFill?, stroked: Bool, in context: CGContext) {
        guard let pattern else {
            context.addPath(path)
            context.setFillColor(fill.cgColor)
            context.drawPath(using: stroked ? .fillStroke : .fill)
            return
        }
        let box = path.boundingBoxOfPath
        context.saveGState()
        context.addPath(path)
        context.clip()
        switch pattern {
        case .gradient(let angle, let stops):
            let (a, b) = GraphFill.ends(angle: angle)
            if let space = CGColorSpace(name: CGColorSpace.sRGB),
               let gradient = CGGradient(colorsSpace: space, colors: stops.map(\.color.cgColor) as CFArray, locations: stops.map { CGFloat($0.offset) }) {
                // In a box of 1 × 1, as SVG does.
                context.translateBy(x: box.minX, y: box.minY)
                context.scaleBy(x: box.width, y: box.height)
                context.drawLinearGradient(gradient, start: CGPoint(x: a.x, y: a.y), end: CGPoint(x: b.x, y: b.y), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        case .tile(let tile):
            // Paths instead of a pattern of Core Graphics, which would ignore the zoom and offset of a canvas.
            context.setFillColor(tile.background.cgColor)
            context.fill(box.insetBy(dx: -1, dy: -1))
            let columns = Int((box.minX / tile.width).rounded(.down))...Int((box.maxX / tile.width).rounded(.down))
            let rows = Int((box.minY / tile.height).rounded(.down))...Int((box.maxY / tile.height).rounded(.down))
            // One path for all copies of a shape, so that neighbors meet without a seam.
            for shape in tile.shapes {
                context.beginPath()
                for row in rows {
                    for column in columns {
                        let dx = Double(column) * tile.width, dy = Double(row) * tile.height
                        switch shape.outline {
                        case .rectangle(let x, let y, let width, let height): context.addRect(CGRect(x: x + dx, y: y + dy, width: width, height: height))
                        case .ellipse(let x, let y, let rx, let ry): context.addEllipse(in: CGRect(x: x + dx - rx, y: y + dy - ry, width: 2 * rx, height: 2 * ry))
                        case .polygon(let v):
                            context.addLines(between: stride(from: 0, to: v.count - 1, by: 2).map { CGPoint(x: v[$0] + dx, y: v[$0 + 1] + dy) })
                            context.closePath()
                        }
                    }
                }
                context.setFillColor(shape.color.cgColor)
                context.fillPath(using: .evenOdd)
            }
        }
        context.restoreGState()
        guard stroked else { return }
        context.addPath(path)
        context.strokePath()
    }

    /// The scene as a one-page vector PDF with real text. Core Graphics embeds the glyphs it used.
    /// - Parameter scale: Page points per scene point.
    public func pdf(scale: Double = 1, title: String? = nil) throws -> Data {
        guard scale.isFinite, scale > 0 else { throw GraphIssue.invalidGeometry }
        let canvas = drawing.canvas
        var page = CGRect(x: 0, y: 0, width: canvas.width * scale, height: canvas.height * scale)
        let data = NSMutableData()
        let info = title.map { [kCGPDFContextTitle: $0] as CFDictionary }
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &page, info) else {
            throw GraphIssue.provider("pdf", message: "Core Graphics can't create a PDF")
        }
        context.beginPDFPage(nil)
        paint(in: context, height: page.height, scale: scale, selection: [])
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    /// The scene as an sRGB bitmap with `scale` pixels per point.
    public func image(scale: Double = 2, selection: Set<GraphElementID> = []) throws -> CGImage {
        let canvas = drawing.canvas
        let width = (canvas.width * scale).rounded(.up), height = (canvas.height * scale).rounded(.up)
        guard scale.isFinite, scale > 0, width >= 1, height >= 1, width * height <= 100_000_000 else { throw GraphIssue.tooLarge }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw GraphIssue.provider("image", message: "Core Graphics can't create a bitmap")
        }
        paint(in: context, height: height, scale: scale, selection: selection)
        guard let image = context.makeImage() else { throw GraphIssue.provider("image", message: "Core Graphics can't create an image") }
        return image
    }

    private func paint(in context: CGContext, height: Double, scale: Double, selection: Set<GraphElementID>) {
        let canvas = drawing.canvas
        context.translateBy(x: 0, y: height)
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -canvas.x, y: -canvas.y)
        if let background = style.background {
            context.setFillColor(background.cgColor)
            context.fill(CGRect(x: canvas.x, y: canvas.y, width: canvas.width, height: canvas.height))
        }
        draw(in: context, selection: selection)
    }
}

private extension GraphSection {
    var cgPath: CGPath {
        func point(_ p: GraphPoint) -> CGPoint { .init(x: p.x, y: p.y) }
        let path = CGMutablePath()
        path.move(to: point(start))
        for segment in segments {
            switch segment {
            case .line(let end): path.addLine(to: point(end))
            case .cubic(let a, let b, let end): path.addCurve(to: point(end), control1: point(a), control2: point(b))
            }
        }
        return path
    }
}
#endif
