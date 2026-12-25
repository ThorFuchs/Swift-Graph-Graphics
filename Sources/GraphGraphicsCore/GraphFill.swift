// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A gradient or a pattern in place of the plain color of nodes or groups.
public enum GraphFill: Hashable, Sendable, Codable {
    /// A straight gradient across the box of each shape. `angle` in degrees: 0 from left to right, 90 from top to bottom.
    case gradient(angle: Double, stops: [Stop])
    /// A tile repeated from the origin of the scene, so that neighboring shapes continue it.
    case tile(GraphTile)

    /// A color of a gradient at `offset`, from 0 to 1. The offsets of a gradient rise.
    public struct Stop: Hashable, Sendable, Codable {
        public var offset: Double
        public var color: GraphColor

        public init(offset: Double, color: GraphColor) {
            self.offset = offset
            self.color = color
        }
    }

    /// Whether it can be drawn. Decoded values can be anything.
    var isDrawable: Bool {
        switch self {
        case .gradient(let angle, let stops):
            angle.isFinite && stops.count >= 2 && stops.allSatisfy { (0...1).contains($0.offset) && $0.color.isFinite }
                && zip(stops, stops.dropFirst()).allSatisfy { $0.offset <= $1.offset }
        case .tile(let tile):
            (1...1000).contains(tile.width) && (1...1000).contains(tile.height) && tile.background.isFinite
                && tile.shapes.allSatisfy { $0.color.isFinite && $0.outline.numbers.allSatisfy { abs($0) <= 1000 } }
        }
    }

    /// Every color that can lie behind a word, opaque on `paper`.
    func colors(on paper: GraphColor) -> [GraphColor] {
        switch self {
        case .gradient(_, let stops): return stops.map { $0.color.over(paper) }
        case .tile(let tile):
            let ground = tile.background.over(paper)
            return [ground] + tile.shapes.map { $0.color.over(ground) }
        }
    }

    /// Both ends of a gradient in a box of 1 × 1, from edge to edge at every angle.
    package static func ends(angle: Double) -> (start: GraphPoint, end: GraphPoint) {
        let x = cos(angle * .pi / 180), y = sin(angle * .pi / 180), reach = 0.5 / max(abs(x), abs(y))
        return (.init(x: 0.5 - x * reach, y: 0.5 - y * reach), .init(x: 0.5 + x * reach, y: 0.5 + y * reach))
    }
}

/// The cell of a pattern: shapes on a ground, in points, y down.
///
/// A shape that crosses an edge has to come again at the opposite one, because each cell is clipped. No shape is
/// larger than the cell.
public struct GraphTile: Hashable, Sendable, Codable {
    /// One shape in one color.
    public struct Shape: Hashable, Sendable, Codable {
        public enum Outline: Hashable, Sendable, Codable {
            case rectangle(x: Double, y: Double, width: Double, height: Double)
            case ellipse(centerX: Double, centerY: Double, radiusX: Double, radiusY: Double)
            /// Corners as x, y, x, y, …; inside by the even-odd rule.
            case polygon([Double])

            var numbers: [Double] {
                switch self {
                case .rectangle(let a, let b, let c, let d), .ellipse(let a, let b, let c, let d): [a, b, c, d]
                case .polygon(let values): values
                }
            }
        }
        public var outline: Outline
        public var color: GraphColor

        public init(_ outline: Outline, color: GraphColor) {
            self.outline = outline
            self.color = color
        }
    }

    /// The size of the cell, from 1 to 1,000 each.
    public var width, height: Double
    public var background: GraphColor
    /// Back to front.
    public var shapes: [Shape]

    public init(width: Double, height: Double, background: GraphColor, shapes: [Shape]) {
        self.width = width
        self.height = height
        self.background = background
        self.shapes = shapes
    }
}

extension GraphColor {
    var isFinite: Bool { red.isFinite && green.isFinite && blue.isFinite && alpha.isFinite }

    /// The opaque color that this one gives on `paper`.
    func over(_ paper: GraphColor) -> GraphColor {
        func mix(_ top: Double, _ bottom: Double) -> Double { bottom + (top - bottom) * alpha }
        return GraphColor(red: mix(red, paper.red), green: mix(green, paper.green), blue: mix(blue, paper.blue))
    }

    /// The contrast of two opaque colors, from 1 to 21 (WCAG).
    func contrast(with other: GraphColor) -> Double {
        func luminance(_ c: GraphColor) -> Double {
            func channel(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * channel(c.red) + 0.7152 * channel(c.green) + 0.0722 * channel(c.blue)
        }
        let a = luminance(self), b = luminance(other)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

extension GraphStyle {
    /// `fill`, unless it can't be drawn or makes one of the words on it harder to read than the plain color does.
    func readable(_ fill: GraphFill?, plain: GraphColor, words: [GraphColor]) -> GraphFill? {
        guard let fill, fill.isDrawable else { return nil }
        // Without a background the page is unknown. Dark words stand on a light one.
        let white = GraphColor(hex: 0xFFFFFF), black = GraphColor(hex: 0)
        let paper = background.map { $0.over(white) } ?? (nodeLabel.contrast(with: white) > nodeLabel.contrast(with: black) ? white : black)
        let ground = plain.over(paper), colors = fill.colors(on: paper)
        return words.allSatisfy { word in
            let least = min(4.5, word.contrast(with: ground)) - 0.01
            return colors.allSatisfy { word.contrast(with: $0) >= least }
        } ? fill : nil
    }
}
