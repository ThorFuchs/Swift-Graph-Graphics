// SPDX-License-Identifier: Apache-2.0

/// A cause-and-effect diagram after Ishikawa: the effect at the right end of a spine, a slanted bone for each group of
/// causes, and the causes at the bones.
///
/// The root is the effect, its children are the groups, and what is below them are causes and their reasons.
/// Groups alternate between the upper and the lower side, two at each joint, in reading direction. Reasons stand
/// to the left of their cause.
public struct CauseEffectLayout: GraphLayoutProvider {
    public let causeGap, boneGap, twig: Double
    /// How far a bone leans to the left, as a share of its height.
    public let slant: Double

    public init(causeGap: Double = 10, boneGap: Double = 24, twig: Double = 18, slant: Double = 0.4) {
        self.causeGap = causeGap
        self.boneGap = boneGap
        self.twig = twig
        self.slant = slant
    }

    public var identity: GraphLayoutIdentity {
        .init(name: "cause-effect", version: "1", options: "causeGap=\(causeGap);boneGap=\(boneGap);twig=\(twig);slant=\(slant)")
    }

    public var capabilities: Set<GraphFeature> { [.measuredSizes] }

    /// A bone with its boxes, relative to its joint. `y` grows away from the spine.
    private struct Bone {
        var height = 0.0
        var group = GraphRect(x: 0, y: 0, width: 0, height: 0)
        var boxes: [(node: Int, frame: GraphRect)] = []
        /// The ways between causes and their reasons, and from each cause to the bone.
        var routes: [(node: Int, points: [GraphPoint])] = []
        var frames: [GraphRect] { [group] + boxes.map(\.frame) }
    }

    public func layout(_ input: [TreeItem]) throws -> GraphScene {
        guard [causeGap, boneGap, twig, slant].allSatisfy({ $0.isFinite && $0 >= 0 }), twig > 0, boneGap > 0, slant <= 2 else { throw GraphIssue.invalidGeometry }
        let tree = try OrderedTree(input), effect = tree.nodes[0], groups = tree.children[0]
        let bones = try groups.map { try bone(for: $0, in: tree) }

        // Both bones of a joint start at the same place, as far left as the bones before them allow.
        var joints: [Double] = []
        for first in stride(from: 0, to: bones.count, by: 2) {
            var joint = joints.last.map { $0 + boneGap } ?? 0
            for bone in first..<min(first + 2, bones.count) {
                for earlier in stride(from: bone % 2, to: first, by: 2) {
                    joint = max(joint, joints[earlier / 2] + distance(bones[earlier], bones[bone]))
                }
            }
            joints.append(joint)
        }
        // The effect stands behind everything, also behind a wide group name at the last bone.
        let end = zip(bones.indices, bones).reduce((joints.last ?? 0) + boneGap + 12) { end, bone in
            max(end, joints[bone.0 / 2] + (bone.1.frames.map(\.maxX).max() ?? 0) + boneGap / 2)
        }
        var nodes = [GraphScene.Node(effect, origin: .init(x: end, y: -effect.height / 2))]
        var sections = [Int: GraphSection]()
        for (position, bone) in bones.enumerated() {
            let joint = joints[position / 2], sign = position % 2 == 0 ? -1.0 : 1.0
            func point(_ p: GraphPoint) -> GraphPoint { .init(x: joint + p.x, y: sign * p.y) }
            for (index, frame) in [(groups[position], bone.group)] + bone.boxes {
                let center = point(frame.center)
                nodes.append(.init(tree.nodes[index], origin: .init(x: center.x - frame.width / 2, y: center.y - frame.height / 2)))
            }
            for route in bone.routes { sections[route.node] = GraphSection(polyline: route.points.map(point)) }
            var line = [point(.init(x: -bone.height * slant, y: bone.height)), GraphPoint(x: joint, y: 0)]
            // The upper bone of a joint also carries the spine up to the next joint.
            if position % 2 == 0 { line.append(.init(x: position / 2 + 1 < joints.count ? joints[position / 2 + 1] : end, y: 0)) }
            sections[groups[position]] = GraphSection(polyline: line)
        }
        let order = Dictionary(uniqueKeysWithValues: tree.nodes.enumerated().map { ($1.id, $0) })
        nodes.sort { order[$0.id] ?? 0 < order[$1.id] ?? 0 }
        let last = joints.isEmpty ? -1 : groups[(joints.count - 1) * 2]
        return try GraphScene(nodes: nodes, edges: tree.nodes.indices.dropFirst().map { index in
            let edge = tree.edge(to: index, sections: sections[index].map { [$0] } ?? [])
            // Causes point to the effect. Only the end of the spine shows it.
            return .init(id: edge.id, source: edge.source, target: edge.target, arrows: index == last ? .forward : .none, sections: edge.sections, line: edge.line)
        }).movedToOrigin()
    }

    private func bone(for group: Int, in tree: OrderedTree) throws -> Bone {
        var bone = Bone(), y = 0.0
        let reasons = TidyTreeLayout(direction: .left, siblingGap: causeGap, subtreeGap: causeGap, levelGap: 2 * twig, levels: .compact, connector: .elbow)
        // The first cause is the farthest one, next to the name of its group.
        for cause in tree.children[group].reversed() {
            let part = tree.subtree(at: cause), placed = try reasons.place(part.tree)
            let low = placed.frames.map(\.y).min() ?? 0, high = placed.frames.map(\.maxY).max() ?? 0
            // Seen from the spine: `y` grows upward, so the first reason of a cause is the farthest too.
            let center = y + causeGap + high
            func moved(_ p: GraphPoint) -> GraphPoint { .init(x: p.x - center * slant - twig, y: center - p.y) }
            for (local, index) in part.indices.enumerated() {
                let frame = placed.frames[local]
                bone.boxes.append((index, .init(center: moved(frame.center), width: frame.width, height: frame.height)))
                if let route = placed.routes[local] { bone.routes.append((index, ([route.start] + route.segments.map(\.end)).map(moved))) }
            }
            bone.routes.append((cause, [.init(x: -center * slant - twig, y: center), .init(x: -center * slant, y: center)]))
            y = center - low
        }
        let node = tree.nodes[group]
        bone.height = y + max(causeGap, 6) + 8
        bone.group = .init(x: -bone.height * slant - node.width / 2, y: bone.height, width: node.width, height: node.height)
        return bone
    }

    /// How far the joint of a bone has to be behind the joint of an earlier one on the same side.
    private func distance(_ a: Bone, _ b: Bone) -> Double {
        var result = boneGap
        for box in b.frames {
            // The earlier bone leans to the left, so it is closest at the lower end of the box.
            if box.y < a.height { result = max(result, boneGap / 2 - box.x - max(box.y, 0) * slant) }
        }
        for box in a.frames {
            if box.y < b.height { result = max(result, boneGap / 2 + box.maxX + min(box.maxY, b.height) * slant) }
            for other in b.frames where min(box.maxY, other.maxY) - max(box.y, other.y) > -causeGap / 2 {
                result = max(result, box.maxX - other.x + boneGap / 2)
            }
        }
        return result
    }
}
