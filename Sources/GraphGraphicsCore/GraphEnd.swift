// SPDX-License-Identifier: Apache-2.0

/// How many records take part at one end of a relation, drawn in crow's foot notation.
public enum GraphEnd: String, Hashable, Sendable, Codable, CaseIterable {
    case one, many, zeroOrOne, oneOrMany, zeroOrMany

    /// The space that the mark takes on the line, from the border of the box.
    static let length = 18.0

    /// The strokes of the mark at the end of a line that comes from `base`.
    func strokes(at tip: GraphPoint, from base: GraphPoint) -> [GraphSection] {
        let length = base.distance(to: tip)
        guard length > 1e-6 else { return [] }
        let ux = (base.x - tip.x) / length, uy = (base.y - tip.y) / length
        /// A point `out` points away from the box and `aside` points beside the line.
        func p(_ out: Double, _ aside: Double) -> GraphPoint { .init(x: tip.x + ux * out - uy * aside, y: tip.y + uy * out + ux * aside) }
        func line(_ a: GraphPoint, _ b: GraphPoint) -> GraphSection { .init(start: a, segments: [.line(to: b)]) }
        func bar(_ out: Double) -> GraphSection { line(p(out, -5), p(out, 5)) }
        let foot = [line(p(10, 0), p(0, -5)), line(p(10, 0), p(0, 5))]
        func ring(_ out: Double) -> GraphSection {
            let r = 3.5, k = r * 0.5522847498
            return .init(start: p(out + r, 0), segments: [
                .cubic(p(out + r, k), p(out + k, r), to: p(out, r)), .cubic(p(out - k, r), p(out - r, k), to: p(out - r, 0)),
                .cubic(p(out - r, -k), p(out - k, -r), to: p(out, -r)), .cubic(p(out + k, -r), p(out + r, -k), to: p(out + r, 0)),
            ])
        }
        switch self {
        case .one: return [bar(5), bar(9)]
        case .many: return foot
        case .zeroOrOne: return [bar(5), ring(11.5)]
        case .oneOrMany: return foot + [bar(13)]
        case .zeroOrMany: return foot + [ring(13.5)]
        }
    }
}
