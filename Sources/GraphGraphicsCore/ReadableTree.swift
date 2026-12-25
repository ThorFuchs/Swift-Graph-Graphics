// SPDX-License-Identifier: Apache-2.0

/// Long labels in several lines, so that one long name doesn't widen a whole level of a tree.
public struct LabelLines: Hashable, Sendable {
    /// The lines, separated by line feeds.
    public let text: String
    public let width: Double
    public let height: Double

    /// Breaks between words. A word that is wider than `limit` gets a hyphen, at the joint of a compound or between syllables if there is one.
    public init(_ label: String, limit: Double, measure: (String) -> MeasuredLabel) {
        var lines: [String] = [], line = ""
        for word in label.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init) {
            let joined = line.isEmpty ? word : line + " " + word
            if measure(joined).width <= limit {
                line = joined
                continue
            }
            if !line.isEmpty { lines.append(line) }
            line = word
            while measure(line).width > limit, line.count > 4 {
                // At least three letters stay on both sides of the hyphen.
                var head = line.count - 3
                while head > 3, measure(line.prefix(head) + "-").width > limit { head -= 1 }
                head = Hyphenation.place(in: line, upTo: head) ?? head
                lines.append(line.prefix(head) + "-")
                line = String(line.dropFirst(head))
            }
        }
        if !line.isEmpty || lines.isEmpty { lines.append(line) }
        let sizes = lines.map(measure)
        text = lines.joined(separator: "\n")
        width = sizes.map(\.width).max() ?? 0
        height = sizes.reduce(0) { $0 + $1.height }
    }
}

extension TidyTreeLayout {
    /// The tree downward or to the right, whichever can be drawn larger in a frame.
    /// A tie, such as two trees that both fit, goes to the direction of this layout.
    public func layout(_ input: [TreeItem], fitting width: Double, _ height: Double) throws -> GraphScene {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { throw GraphIssue.invalidGeometry }
        func turned(_ direction: GraphDirection) -> TidyTreeLayout {
            TidyTreeLayout(direction: direction, siblingGap: siblingGap, subtreeGap: subtreeGap, levelGap: levelGap, levels: levels, connector: connector)
        }
        func scale(_ scene: GraphScene) -> Double {
            min(1, width / max(1, scene.bounds.width), height / max(1, scene.bounds.height))
        }
        let own = try layout(input)
        let other = try turned(direction == .right || direction == .left ? .down : .right).layout(input)
        return scale(other) > scale(own) ? other : own
    }
}
