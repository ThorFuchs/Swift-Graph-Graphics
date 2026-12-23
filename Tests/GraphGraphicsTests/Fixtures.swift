// SPDX-License-Identifier: Apache-2.0
import Foundation
import GraphGraphicsCore

func node(_ id: String, _ width: Double = 100, _ height: Double = 20, ports: [GraphPort] = [], group: GroupID? = nil) throws -> MeasuredNode {
    try MeasuredNode(id: .init(id), label: id, width: width, height: height, ports: ports, group: group)
}

enum Example {
    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Examples")

    static func graph(_ name: String) throws -> MeasuredGraph {
        try JSONDecoder().decode(MeasuredGraph.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
    }

    static func scene(_ name: String) throws -> GraphScene {
        try JSONDecoder().decode(GraphScene.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
    }

    static func tree(_ name: String) throws -> [TreeItem] {
        try JSONDecoder().decode([TreeItem].self, from: Data(contentsOf: directory.appendingPathComponent(name)))
    }
}

/// A small deterministic generator, so failures can be reproduced from the seed.
struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Item `i` hangs below a random earlier item, so siblings keep their numeric order.
func randomTree(_ count: Int, seed: UInt64, reach: Int = .max) throws -> [TreeItem] {
    var random = SplitMix(state: seed)
    return try (0..<count).map { i in
        let parent = i == 0 ? nil : NodeID("n\(Int.random(in: max(0, i - min(reach, i))..<i, using: &random))")
        return TreeItem(try node("n\(i)", Double(Int.random(in: 20...220, using: &random)), Double(Int.random(in: 16...60, using: &random))),
                        parent: parent)
    }
}

func overlaps(_ scene: GraphScene) -> [String] {
    // Sweep along the longer side, so large fixtures stay fast.
    let wide = scene.width >= scene.height
    func span(_ node: GraphScene.Node) -> (start: Double, end: Double) {
        wide ? (node.frame.x, node.frame.maxX) : (node.frame.y, node.frame.maxY)
    }
    var active: [GraphScene.Node] = [], result: [String] = []
    for node in scene.nodes.sorted(by: { span($0).start < span($1).start }) {
        active.removeAll { span($0).end <= span(node).start }
        for other in active where other.frame.intersects(node.frame) { result.append("\(other.id)/\(node.id)") }
        active.append(node)
    }
    return result
}
