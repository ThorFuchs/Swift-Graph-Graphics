// SPDX-License-Identifier: Apache-2.0
#if canImport(CoreText)
import CoreGraphics
import CoreText
import Foundation
import GraphGraphicsCore

/// Measures and draws labels with Core Text. Use it for both, so that boxes fit their text.
public struct GraphText: Sendable {
    public let font: GraphStyle.Font

    public init(font: GraphStyle.Font) { self.font = font }

    var ctFont: CTFont {
        guard let name = font.name else {
            return CTFontCreateUIFontForLanguage(.system, font.size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, font.size, nil)
        }
        return CTFontCreateWithName(name as CFString, font.size, nil)
    }

    /// Whether Core Text finds the named font. It silently draws another one otherwise.
    public var isAvailable: Bool {
        guard let name = font.name else { return true }
        let found = ctFont
        return [CTFontCopyPostScriptName(found), CTFontCopyFamilyName(found), CTFontCopyFullName(found)].contains { $0 as String == name }
    }

    func line(_ text: String, color: CGColor? = nil) -> CTLine {
        var attributes: [NSAttributedString.Key: Any] = [.init(kCTFontAttributeName as String): ctFont]
        if let color { attributes[.init(kCTForegroundColorAttributeName as String)] = color }
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    /// The width and line height of one line, rounded up to whole points.
    public func measure(_ text: String) -> MeasuredLabel {
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let width = CTLineGetTypographicBounds(line(text.isEmpty ? " " : text), &ascent, &descent, &leading)
        return .init(text, width: max(1, width.rounded(.up)), height: max(1, (ascent + descent + leading).rounded(.up)))
    }

    /// A node that fits its label with padding on every side.
    public func node(id: NodeID, label: String, horizontalPadding: Double = 12, verticalPadding: Double = 7,
                     minimumWidth: Double = 0, ports: [GraphPort] = [], group: GroupID? = nil, symbol: GraphSymbol? = nil,
                     shape: GraphNodeShape = .box, color: GraphColor? = nil) throws -> MeasuredNode {
        let size = measure(label)
        let icon = symbol == nil ? 0 : GraphSymbol.size + (label.isEmpty ? 0 : GraphSymbol.spacing)
        let text = symbol != nil && label.isEmpty ? 0 : size.width
        let height = max(size.height, symbol == nil ? 0 : GraphSymbol.size)
        // A box keeps the given padding. Other outlines need room of their own around the label.
        let outline = shape == .box ? (width: text + icon + 2 * horizontalPadding, height: height + 2 * verticalPadding)
            : shape.size(for: text + icon, height: height, padding: verticalPadding)
        return try MeasuredNode(id: id, label: label, width: max(minimumWidth, outline.width), height: outline.height,
                                ports: ports, group: group, symbol: symbol, shape: shape, color: color)
    }

    /// The size of several lines below each other, for captions.
    public func measure(lines: String) -> MeasuredLabel {
        let parts = lines.split(separator: "\n", omittingEmptySubsequences: false).map { measure(String($0)) }
        return .init(lines, width: parts.map(\.width).max() ?? 1, height: parts.reduce(0) { $0 + $1.height })
    }

    /// Draws one line in a frame of a context whose y axis points down. Text that is wider than
    /// the frame is shortened with an ellipsis.
    func draw(_ text: String, in frame: GraphRect, alignment: GraphStyle.Alignment, color: CGColor, context: CGContext) {
        var line = line(text, color: color)
        var ascent: CGFloat = 0, descent: CGFloat = 0
        var width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        // The measurement is rounded up, so half a point can't cut a label that was measured with this font.
        if width > frame.width + 0.5 {
            line = CTLineCreateTruncatedLine(line, frame.width, .end, self.line("…", color: color)) ?? line
            width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        }
        context.saveGState()
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: alignment == .center ? frame.center.x - width / 2 : frame.x,
                                       y: frame.center.y + (ascent - descent) / 2)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
#endif
