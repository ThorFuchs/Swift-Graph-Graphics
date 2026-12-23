// SPDX-License-Identifier: Apache-2.0
// Compares Graphviz dot with ElkSwift on the same measured graphs:
//   swift run -c release elk-comparison            the table as Markdown
//   swift run -c release elk-comparison robust     how many of 20 random graphs work, per feature
//   swift run -c release elk-comparison images <folder>
// Every configuration runs in its own process, so a crash is a result and peak memory is its own.
import ElkGraphLayout
import Foundation
import GraphGraphicsCore
import GraphGraphicsGraphviz

func provider(_ name: String) -> any GraphLayoutProvider<MeasuredGraph> {
    if name == "dot" { GraphvizGraphLayout() } else { ElkGraphLayout(timeout: 60, triesPorts: true) }
}

func peakMegabytes() -> Double {
    var usage = rusage()
    #if canImport(Darwin)
    getrusage(RUSAGE_SELF, &usage)
    return Double(usage.ru_maxrss) / 1_048_576
    #else
    getrusage(RUSAGE_SELF.rawValue, &usage)
    return Double(usage.ru_maxrss) / 1_024
    #endif
}

struct Row: Codable {
    var cells: [String]
    var digest: String
}

/// FNV-1a over the exact geometry, to compare processes.
func digest(_ scene: GraphScene) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return String(try encoder.encode(scene).reduce(UInt64(0xcbf2_9ce4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }, radix: 16)
}

/// The graphs of the comparison table.
let families: [(title: String, content: Set<Content>)] = [
    ("flow", [.loops]), ("groups", [.loops, .groups, .nested, .labels]), ("groups, ports", [.loops, .groups, .nested, .labels, .ports]),
]

func measure(_ name: String, _ count: Int, family: Int) throws -> Row {
    let (title, content) = families[family]
    let layout = provider(name), graph = try flow(count, content)
    let baseline = peakMegabytes()
    let scene = try layout.layout(graph)
    let peak = peakMegabytes() - baseline
    let samples = count > 100 ? 10 : 30
    var times: [Double] = [], isStable = true
    for index in 0..<(samples + 2) {
        var repeated: GraphScene?
        let duration = try ContinuousClock().measure { repeated = try layout.layout(graph) }
        isStable = isStable && repeated == scene
        if index >= 2 { times.append(Double(duration.components.seconds) * 1e3 + Double(duration.components.attoseconds) / 1e15) }
    }
    times.sort()
    let p95 = times[Int((Double(samples) * 0.95).rounded(.up)) - 1]
    let quality = Quality(scene)
    let moved = displacement(scene, try layout.layout(flow(count, content, extra: true)))
    func text(_ value: Double, _ digits: Int = 0) -> String { String(format: "%.\(digits)f", value) }
    return .init(cells: [
        title, "\(count)", name, text(times[samples / 2], 1), text(p95, 1), text(peak, 1),
        "\(quality.missingRoutes) / \(quality.looseEnds)", "\(quality.nodeOverlaps)", "\(quality.edgesThroughNodes)", "\(quality.labelOverlaps)", "\(quality.crossings)",
        text(quality.turns / Double(graph.edges.count), 2), text(quality.length / Double(graph.edges.count)),
        "\(text(quality.width)) × \(text(quality.height))", "\(text(moved.median)) / \(text(moved.maximum))", isStable ? "yes" : "no",
    ], digest: try digest(scene))
}

/// Runs this program again and returns its output, or how it ended.
func child(_ arguments: [String]) throws -> (output: Data, failure: String?) {
    let process = Process(), output = Pipe()
    process.executableURL = Bundle.main.executableURL
    process.arguments = arguments
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    // Swift on Linux would otherwise spend seconds on a backtrace.
    process.environment = ProcessInfo.processInfo.environment.merging(["SWIFT_BACKTRACE": "enable=no"]) { $1 }
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    if process.terminationReason == .uncaughtSignal { return (data, "crash, signal \(process.terminationStatus)") }
    return (data, process.terminationStatus == 0 ? nil : String(decoding: data, as: UTF8.self))
}

let probes: [(String, Set<Content>)] = [
    ("nodes and edges", []), ("+ loops", [.loops]), ("+ ports", [.ports]), ("+ edge labels", [.labels]), ("+ groups", [.groups]),
    ("+ nested groups", [.groups, .nested]), ("+ groups and group endpoints", [.groups, .groupEnds]), ("+ groups and ports", [.groups, .ports]),
    ("+ groups and edge labels", [.groups, .labels]), ("everything", Set(Content.allCases)),
]

/// One random graph: `ok`, `defects` for a scene that breaks the input, or an error.
func probe(_ name: String, _ content: Set<Content>, seed: UInt64) -> String {
    do {
        let quality = Quality(try provider(name).layout(flow(25, content, seed: seed)))
        return quality.looseEnds + quality.missingRoutes + quality.nodeOverlaps == 0 ? "ok" : "defects"
    } catch { return "error" }
}

func robust() throws {
    print("| 20 graphs with 25 nodes | dot | elk |\n| --- | --- | --- |")
    for (index, (title, _)) in probes.enumerated() {
        var cells: [String] = []
        for name in ["dot", "elk"] {
            var counts: [String: Int] = [:]
            for seed in 1...20 {
                let result = try child(["probe", name, "\(index)", "\(seed)"])
                counts[result.failure ?? String(decoding: result.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines), default: 0] += 1
            }
            cells.append(counts.sorted { $0.value > $1.value }.map { "\($0.value) \($0.key)" }.joined(separator: ", "))
        }
        print("| \(title) | \(cells.joined(separator: " | ")) |")
    }
}

func compare() throws {
    let header = ["Graph", "Nodes", "Layout", "Median ms", "p95 ms", "Peak MB", "Missing routes / loose ends", "Node overlaps", "Edges through nodes",
                  "Label overlaps", "Crossings", "Turns per edge", "Length per edge", "Size", "Moved after edit, median / max", "Repeatable"]
    print("| " + header.joined(separator: " | ") + " |\n|" + String(repeating: " --- |", count: header.count))
    for (family, (title, _)) in families.enumerated() {
        for count in [25, 100, 500] {
            for name in ["dot", "elk"] {
                var rows: [Row] = [], failure = ""
                for _ in 0..<2 {
                    let result = try child(["measure", name, "\(count)", "\(family)"])
                    if let row = try? JSONDecoder().decode(Row.self, from: result.output) { rows.append(row) } else { failure = result.failure ?? "no result" }
                }
                if var row = rows.first, rows.count == 2 {
                    if rows[1].digest != row.digest { row.cells[row.cells.count - 1] = "not across processes" }
                    print("| " + row.cells.joined(separator: " | ") + " |")
                } else {
                    print("| \(title) | \(count) | \(name) | failed: \(failure) |")
                }
            }
        }
    }
}

func images(in folder: URL, only: (Int, String)? = nil) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let examples = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }.appendingPathComponent("Examples")
    var graphs = try ["control-flow", "grouped-control-flow"].map { name in
        (name, try JSONDecoder().decode(MeasuredGraph.self, from: Data(contentsOf: examples.appendingPathComponent(name + ".json"))))
    }
    graphs.append(("flow-25", try flow(25)))
    graphs.append(("groups-25", try flow(25, [.groups])))
    for (index, (title, graph)) in graphs.enumerated() {
        for name in ["dot", "elk"] where only == nil || only! == (index, name) {
            if only == nil {
                // Its own process, because ElkSwift may crash.
                if let failure = try child(["image", folder.path, "\(index)", name]).failure { print("\(title), \(name): \(failure)") }
                continue
            }
            let scene = try provider(name).layout(graph)
            try Data(SVGExporter(title: "\(title), \(name)").svg(scene).utf8).write(to: folder.appendingPathComponent("\(title)-\(name).svg"))
        }
    }
}

let arguments = CommandLine.arguments
switch arguments.count {
case 1: try compare()
case 2 where arguments[1] == "robust": try robust()
case 3 where arguments[1] == "images": try images(in: URL(fileURLWithPath: arguments[2]))
case 5 where arguments[1] == "image": try images(in: URL(fileURLWithPath: arguments[2]), only: (Int(arguments[3])!, arguments[4]))
case 5 where arguments[1] == "probe": print(probe(arguments[2], probes[Int(arguments[3])!].1, seed: UInt64(arguments[4])!))
case 5 where arguments[1] == "measure":
    do {
        FileHandle.standardOutput.write(try JSONEncoder().encode(measure(arguments[2], Int(arguments[3])!, family: Int(arguments[4])!)))
    } catch {
        // The parent prints this. Only a crash ends with a signal.
        if case .provider(_, let message)? = error as? GraphIssue { print(message, terminator: "") } else { print(error, terminator: "") }
        exit(1)
    }
default:
    print("usage: elk-comparison | elk-comparison robust | elk-comparison images <folder>")
    exit(2)
}
