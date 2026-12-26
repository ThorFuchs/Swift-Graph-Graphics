// SPDX-License-Identifier: Apache-2.0

/// The kind of a device or service, or the winner of a match, drawn as a small line icon before the label of its node.
///
/// The icons are original and plain. They follow no vendor's stencil. The kind is also announced
/// to assistive technologies, so it is never carried by the icon alone.
public enum GraphSymbol: String, Hashable, Sendable, Codable, CaseIterable {
    case cloud, router, networkSwitch = "switch", firewall, accessPoint, loadBalancer
    case server, database, storage, computer, phone, printer
    case trophy

    /// Side of the square an icon fills, and the space between icon and label.
    public static let size = 18.0, spacing = 7.0

    /// Strokes in a square from 0 to 1.
    var strokes: [GraphSection] {
        func line(_ points: (Double, Double)...) -> GraphSection {
            .init(start: .init(x: points[0].0, y: points[0].1), segments: points.dropFirst().map { .line(to: .init(x: $0.0, y: $0.1)) })
        }
        func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> GraphSection {
            line((x, y), (x + width, y), (x + width, y + height), (x, y + height), (x, y))
        }
        /// An ellipse, or the part of it from `from` to `to` quarter turns, clockwise from the right.
        func arc(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, from: Int = 0, to: Int = 4) -> GraphSection {
            let corners = [(1.0, 0.0), (0.0, 1.0), (-1.0, 0.0), (0.0, -1.0)], k = 0.5522847498
            func at(_ u: Double, _ v: Double) -> GraphPoint { .init(x: x + rx * u, y: y + ry * v) }
            let start = corners[from % 4]
            return .init(start: at(start.0, start.1), segments: (from..<to).map { quarter in
                let a = corners[quarter % 4], b = corners[(quarter + 1) % 4]
                return .cubic(at(a.0 + k * b.0, a.1 + k * b.1), at(b.0 + k * a.0, b.1 + k * a.1), to: at(b.0, b.1))
            })
        }
        func dot(_ x: Double, _ y: Double) -> GraphSection { arc(x, y, 0.025, 0.025) }
        switch self {
        case .cloud:
            func p(_ x: Double, _ y: Double) -> GraphPoint { .init(x: x, y: y) }
            return [.init(start: p(0.25, 0.8), segments: [
                .cubic(p(0.02, 0.8), p(0, 0.47), to: p(0.22, 0.45)), .cubic(p(0.22, 0.12), p(0.66, 0.08), to: p(0.72, 0.38)),
                .cubic(p(1.02, 0.36), p(1.04, 0.8), to: p(0.76, 0.8)), .line(to: p(0.25, 0.8)),
            ])]
        case .router:
            return [arc(0.5, 0.5, 0.45, 0.45), line((0.2, 0.5), (0.42, 0.5)), line((0.34, 0.41), (0.43, 0.5), (0.34, 0.59)),
                    line((0.8, 0.5), (0.58, 0.5)), line((0.66, 0.41), (0.57, 0.5), (0.66, 0.59)),
                    line((0.5, 0.42), (0.5, 0.2)), line((0.41, 0.28), (0.5, 0.19), (0.59, 0.28)),
                    line((0.5, 0.58), (0.5, 0.8)), line((0.41, 0.72), (0.5, 0.81), (0.59, 0.72))]
        case .networkSwitch:
            return [box(0.05, 0.2, 0.9, 0.6), line((0.2, 0.4), (0.8, 0.4)), line((0.7, 0.3), (0.8, 0.4), (0.7, 0.5)),
                    line((0.8, 0.62), (0.2, 0.62)), line((0.3, 0.52), (0.2, 0.62), (0.3, 0.72))]
        case .firewall:
            return [box(0.05, 0.14, 0.9, 0.72), line((0.05, 0.38), (0.95, 0.38)), line((0.05, 0.62), (0.95, 0.62)), line((0.5, 0.14), (0.5, 0.38)),
                    line((0.28, 0.38), (0.28, 0.62)), line((0.72, 0.38), (0.72, 0.62)), line((0.5, 0.62), (0.5, 0.86))]
        case .accessPoint:
            func wave(_ radius: Double) -> GraphSection {
                let side = radius * 0.7071, high = radius * 1.18
                return .init(start: .init(x: 0.5 - side, y: 0.78 - side), segments: [
                    .cubic(.init(x: 0.5 - side * 0.45, y: 0.78 - high), .init(x: 0.5 + side * 0.45, y: 0.78 - high), to: .init(x: 0.5 + side, y: 0.78 - side)),
                ])
            }
            return [arc(0.5, 0.78, 0.05, 0.05), wave(0.25), wave(0.43), wave(0.61)]
        case .loadBalancer:
            return [arc(0.16, 0.5, 0.11, 0.11), line((0.27, 0.5), (0.72, 0.5)), line((0.27, 0.5), (0.5, 0.18), (0.72, 0.18)), line((0.27, 0.5), (0.5, 0.82), (0.72, 0.82)),
                    arc(0.83, 0.18, 0.11, 0.11), arc(0.83, 0.5, 0.11, 0.11), arc(0.83, 0.82, 0.11, 0.11)]
        case .server:
            return [box(0.1, 0.08, 0.8, 0.26), box(0.1, 0.37, 0.8, 0.26), box(0.1, 0.66, 0.8, 0.26), dot(0.24, 0.21), dot(0.24, 0.5), dot(0.24, 0.79),
                    line((0.5, 0.21), (0.76, 0.21)), line((0.5, 0.5), (0.76, 0.5)), line((0.5, 0.79), (0.76, 0.79))]
        case .database:
            return [arc(0.5, 0.2, 0.38, 0.13), line((0.12, 0.2), (0.12, 0.8)), line((0.88, 0.2), (0.88, 0.8)), arc(0.5, 0.8, 0.38, 0.13, from: 0, to: 2),
                    arc(0.5, 0.5, 0.38, 0.13, from: 0, to: 2)]
        case .storage:
            return [box(0.08, 0.3, 0.84, 0.4), line((0.2, 0.5), (0.58, 0.5)), dot(0.78, 0.5)]
        case .computer:
            return [box(0.08, 0.14, 0.84, 0.54), line((0.5, 0.68), (0.5, 0.86)), line((0.28, 0.86), (0.72, 0.86))]
        case .phone:
            return [box(0.27, 0.06, 0.46, 0.88), line((0.42, 0.82), (0.58, 0.82))]
        case .printer:
            return [line((0.25, 0.36), (0.25, 0.1), (0.75, 0.1), (0.75, 0.36)), line((0.25, 0.72), (0.08, 0.72), (0.08, 0.36), (0.92, 0.36), (0.92, 0.72), (0.75, 0.72)),
                    box(0.25, 0.56, 0.5, 0.34)]
        case .trophy:
            func p(_ x: Double, _ y: Double) -> GraphPoint { .init(x: x, y: y) }
            return [.init(start: p(0.28, 0.1), segments: [.line(to: p(0.72, 0.1)), .line(to: p(0.72, 0.36)), .cubic(p(0.72, 0.68), p(0.28, 0.68), to: p(0.28, 0.36)), .line(to: p(0.28, 0.1))]),
                    .init(start: p(0.28, 0.19), segments: [.cubic(p(0.02, 0.15), p(0.04, 0.46), to: p(0.31, 0.47))]),
                    .init(start: p(0.72, 0.19), segments: [.cubic(p(0.98, 0.15), p(0.96, 0.46), to: p(0.69, 0.47))]),
                    line((0.5, 0.6), (0.5, 0.88)), line((0.28, 0.88), (0.72, 0.88))]
        }
    }
}
