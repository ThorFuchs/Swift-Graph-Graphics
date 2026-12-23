// SPDX-License-Identifier: Apache-2.0
import Foundation
import GraphGraphicsCore

private struct Generator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// What a generated graph contains besides plain nodes and edges.
enum Content: String, CaseIterable {
    case groups, nested, ports, labels, loops, groupEnds
}

/// A repeatable control flow: every node hangs below an earlier one nearby, a third gets a second
/// predecessor, and one in 25 each a way back, a parallel edge and (`loops`) a loop.
///
/// `groups` puts five nodes each into a group and `nested` three of those into another one, `ports`
/// gives every fourth node two ports, `labels` labels every third edge, and `groupEnds` lets every
/// tenth edge end at a group. `extra` appends one node with one edge, as after a small edit.
func flow(_ count: Int, _ content: Set<Content> = [.loops], seed: UInt64 = 0, extra: Bool = false) throws -> MeasuredGraph {
    var random = Generator(state: UInt64(count) &+ seed &* 7_919)
    var nodes: [MeasuredNode] = [], edges: [MeasuredEdge] = [], groups: [MeasuredGroup] = []
    let isGrouped = content.contains(.groups)
    if isGrouped {
        if content.contains(.nested) {
            for index in 0..<((count + 14) / 15) { groups.append(.init(id: .init("outer\(index)"), label: .init("Outer \(index)", width: 48, height: 15))) }
        }
        for index in 0..<((count + 4) / 5) {
            groups.append(.init(id: .init("inner\(index)"), parent: content.contains(.nested) ? .init("outer\(index / 3)") : nil,
                                label: .init("Inner \(index)", width: 46, height: 15)))
        }
    }
    func hasPorts(_ index: Int) -> Bool { content.contains(.ports) && index.isMultiple(of: 4) }
    func connect(_ from: Int, _ to: Int) {
        let label = content.contains(.labels) && edges.count.isMultiple(of: 3) ? MeasuredLabel("e\(edges.count)", width: 24, height: 14) : nil
        var target = GraphEndpoint.node(.init("n\(to)"), port: hasPorts(to) && from != to ? "in" : nil)
        if content.contains(.groupEnds), isGrouped, edges.count % 10 == 5, from / 5 != to / 5 { target = .group(.init("inner\(to / 5)")) }
        edges.append(.init(id: .init("e\(edges.count)"), source: .node(.init("n\(from)"), port: hasPorts(from) && from != to ? "out" : nil),
                           target: target, label: label))
    }
    for index in 0..<count {
        let width = Double(Int.random(in: 60...140, using: &random)), height = Double(Int.random(in: 28...48, using: &random))
        let ports: [GraphPort] = hasPorts(index) ? [.init(id: "in", side: .top, offset: 20), .init(id: "out", side: .bottom, offset: width - 20)] : []
        nodes.append(try .init(id: .init("n\(index)"), label: "Step \(index)", width: width, height: height, ports: ports, group: isGrouped ? .init("inner\(index / 5)") : nil))
        guard index > 0 else { continue }
        connect(Int.random(in: max(0, index - 8)..<index, using: &random), index)
        if index.isMultiple(of: 3) { connect(Int.random(in: max(0, index - 12)..<index, using: &random), index) }
        if index % 25 == 9 { connect(index, max(0, index - 7)) }
        if index % 25 == 14 { edges.append(.init(id: .init("p\(index)"), source: edges[edges.count - 1].source, target: edges[edges.count - 1].target)) }
        if index % 25 == 19, content.contains(.loops) { connect(index, index) }
    }
    if extra {
        nodes.append(try .init(id: "extra", label: "New", width: 80, height: 32, group: isGrouped ? .init("inner\(count / 10)") : nil))
        edges.append(.init(id: "extra", source: .node(.init("n\(count / 2)")), target: .node("extra")))
    }
    return try MeasuredGraph(name: "flow\(count)", nodes: nodes, groups: groups, edges: edges)
}
