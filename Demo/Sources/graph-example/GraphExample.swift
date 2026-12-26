// SPDX-License-Identifier: Apache-2.0
// A small app with every supported profile: swift run graph-example
#if canImport(SwiftUI)
import GraphGraphicsCore
import GraphGraphicsGraphviz
import GraphGraphicsPDF
import GraphGraphicsSwiftUI
import SwiftUI
import UniformTypeIdentifiers

@main struct GraphExample: App {
    #if os(macOS)
    init() {
        // Started with `swift run` there is no app bundle. Without this, keys and VoiceOver don't reach the window.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
    }
    #endif

    var body: some Scene {
        WindowGroup("Graphs") { ExampleView() }
    }
}

enum Profile: String, CaseIterable, Identifiable {
    case controlFlow = "Control flow (dot)", network = "Network (force)", topology = "Network topology"
    case indented = "Indented tree", tidy = "Tidy tree", radial = "Radial tree", mindMap = "Mind map"
    case values = "Network with values", decision = "Decision tree", tables = "Entity relationship"
    case organization = "Organization chart", family = "Family tree"
    var id: Self { self }

    /// Measures the text, then places it. The app chooses the layout, nothing falls back to another one.
    @concurrent func scene(font: GraphStyle.Font) async throws -> GraphScene {
        let text = GraphText(font: font)
        switch self {
        case .controlFlow:
            let nodes = [("input", "Eingabe", nil), ("check", "Prüfung", "service"), ("draw", "描画 Draw", "service"), ("save", "Save", nil)] as [(String, String, GroupID?)]
            return try GraphvizGraphLayout(.dot).layout(MeasuredGraph(
                direction: .right, nodes: nodes.map { try text.node(id: .init($0.0), label: $0.1, group: $0.2) },
                groups: [.init(id: "service", label: text.measure("Dienst"))],
                edges: [.init(id: "read", source: .node("input"), target: .node("check"), label: text.measure("read")),
                        .init(id: "valid", source: .node("check"), target: .node("draw"), label: text.measure("gültig")),
                        .init(id: "retry", source: .node("draw"), target: .node("check"), label: text.measure("retry")),
                        .init(id: "loop", source: .node("draw"), target: .node("draw")),
                        .init(id: "write", source: .node("draw"), target: .node("save"))]))
        case .network:
            let names = ["Berlin", "Hamburg", "Köln", "München", "Leipzig"]
            return try ForceNetworkLayout().layout(MeasuredGraph(
                nodes: names.map { try text.node(id: .init($0), label: $0) },
                edges: [(0, 1), (1, 2), (2, 3), (3, 4), (4, 0), (0, 3)].map {
                    .init(id: .init("\($0)-\($1)"), source: .node(.init(names[$0])), target: .node(.init(names[$1])), arrows: .none)
                }))
        case .topology:
            let devices = [("net", "Internet", .cloud), ("wall", "Firewall", .firewall), ("switch", "Switch", .networkSwitch), ("nas", "Backup", .storage),
                           ("pc", "Arbeitsplatz", .computer)] as [(String, String, GraphSymbol)]
            return try ForceNetworkLayout().layout(MeasuredGraph(
                nodes: devices.map { try text.node(id: .init($0.0), label: $0.1, symbol: $0.2) },
                edges: [("net", "wall"), ("wall", "switch"), ("switch", "nas"), ("switch", "pc")].map {
                    .init(id: .init($0.0 + $0.1), source: .node(.init($0.0)), target: .node(.init($0.1)), arrows: .none)
                }))
        case .indented: return try IndentedTreeLayout().layout(Self.tree(text))
        case .tidy: return try TidyTreeLayout().layout(Self.tree(text))
        case .radial: return try RadialTreeLayout().layout(Self.tree(text))
        case .mindMap: return try MindMapLayout().layout(Self.tree(text))
        case .values:
            let cities = [("Berlin", 37, 0), ("Hamburg", 19, 0), ("Leipzig", 6, 0), ("München", 15, 1), ("Nürnberg", 5, 1), ("Stuttgart", 6, 1)] as [(String, Double, Int)]
            let colors = [GraphColor(hex: 0x2F6FB7), .init(hex: 0xD9822B)], names = ["North", "South"]
            return try ForceNetworkLayout().layout(MeasuredGraph(nodes: cities.map { city in
                let side = GraphValueScale.side(city.1, maximum: 37)
                return try .init(id: .init(city.0), label: "", width: side, height: side, group: .init(names[city.2]), shape: .circle, color: colors[city.2], caption: text.measure(city.0))
            }, groups: zip(names, colors).map { .init(id: .init($0), label: text.measure($0), color: $1) }, edges: [(0, 1, 9), (0, 2, 5), (3, 4, 6), (3, 5, 4), (0, 3, 7), (2, 4, 2)].map { a, b, weight in
                .init(id: .init("\(a)-\(b)"), source: .node(.init(cities[a].0)), target: .node(.init(cities[b].0)), arrows: .none, line: .init(width: GraphValueScale.width(weight, maximum: 9)))
            })).withLegend(zip(names, colors).map { .init(text.measure($0), color: $1) })
        case .decision:
            func point(_ id: NodeID, _ kind: DecisionPoint.Kind, _ parent: NodeID? = nil, _ branch: String = "", _ share: Double? = nil, _ value: Double? = nil) throws -> DecisionPoint {
                .init(try .init(id: id, label: "", width: 22, height: 22), kind: kind, parent: parent, branch: branch.isEmpty ? nil : text.measure(branch), probability: share, value: value)
            }
            let points = try [point("start", .decision), point("new", .chance, "start", "New product, −40", nil, -40), point("good", .result, "new", "strong demand 60 %", 0.6, 150),
                              point("bad", .result, "new", "weak demand 40 %", 0.4, 10), point("keep", .result, "start", "Keep the old one", nil, 30)]
            // Compute first, then write the numbers down and draw the best way thicker.
            let values = try DecisionValues(points)
            return try DecisionTreeLayout().layout(points.map { point in
                let worth = (values.expected[point.node.id] ?? 0).formatted(.number.precision(.fractionLength(0)))
                return .init(try .init(id: point.node.id, label: "", width: 22, height: 22, caption: text.measure(worth), spokenName: "\(point.kind.rawValue), worth \(worth)"), kind: point.kind,
                             parent: point.parent, branch: point.branch, line: values.best.contains(point.node.id) ? .thick : nil)
            })
        case .tables:
            func table(_ id: String, _ rows: [String]) throws -> TableGraph.Table {
                .init(id: .init(id), title: text.measure(id), rows: try rows.map { try text.node(id: .init("\(id).\($0)"), label: $0, verticalPadding: 3) })
            }
            return try TableGraphLayout().layout(.init(tables: [table("Customer", ["id", "name"]), table("Order", ["id", "customer", "date"]), table("Item", ["order", "amount"])], links: [
                .init(id: "places", source: .node("Customer.id"), target: .node("Order.customer"), sourceEnd: .one, targetEnd: .zeroOrMany, label: text.measure("places")),
                .init(id: "contains", source: .node("Order.id"), target: .node("Item.order"), sourceEnd: .one, targetEnd: .oneOrMany, label: text.measure("contains")),
            ]))
        case .organization:
            let people = [("Mira", nil, false), ("Ole", "Mira", true), ("Jon", "Mira", false), ("Lea", "Mira", false), ("Ana", "Jon", false), ("Max", "Lea", false),
                          ("Eva", "Lea", false)] as [(String, String?, Bool)]
            return try OrganizationChartLayout().layout(.init(
                people.map { .init(try text.node(id: .init($0.0), label: $0.0), manager: $0.1.map { NodeID($0) }, isAssistant: $0.2) },
                secondLines: [.init(id: "second", source: .node("Lea"), target: .node("Ana"), arrows: .none)]))
        case .family:
            let names = ["Karl", "Greta", "Hans", "Lotte", "Paul", "Anna", "Ruth", "Mia", "Tim"]
            func union(_ id: NodeID, _ year: String) throws -> MeasuredNode { try text.node(id: id, label: year, shape: .capsule) }
            return try FamilyTreeLayout().layout(.init(people: names.map { try text.node(id: .init($0), label: $0) }, families: [
                .init("Karl", "Greta", union: union("u1", "1956"), children: ["Paul", "Ruth"]),
                .init("Hans", "Lotte", union: union("u2", "1955"), children: ["Anna"]),
                .init("Paul", "Anna", union: union("u3", "1984"), children: ["Mia", "Tim"]),
            ]))
        }
    }

    private static func tree(_ text: GraphText) throws -> [TreeItem] {
        let items = [("Documentation", nil), ("Guides", "Documentation"), ("Trees", "Guides"), ("Gruppen und Ports", "Guides"),
                     ("Reference", "Documentation"), ("Limits", "Reference"), ("多言語ラベル", "Documentation"), ("تسميات عربية", "多言語ラベル")] as [(String, String?)]
        return try items.map { .init(try text.node(id: .init($0.0), label: $0.0), parent: $0.1.map { NodeID($0) }) }
    }
}

struct ExampleView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var profile = Profile.controlFlow
    @State private var scene: GraphScene?
    @State private var message = ""
    @State private var selection: GraphElementID?
    @State private var export: PDFFile?

    private var style: GraphStyle { colorScheme == .dark ? .dark : .light }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Profile", selection: $profile) {
                    ForEach(Profile.allCases) { Text(verbatim: $0.rawValue).tag($0) }
                }
                .fixedSize()
                Spacer()
                Text(verbatim: selection?.description ?? message).foregroundStyle(.secondary)
                Button("Export PDF…") {
                    guard let scene else { return }
                    // Paper is white, whatever the app looks like.
                    do { export = PDFFile(data: try GraphRenderer(scene).pdf(title: profile.rawValue)) } catch { message = "\(error)" }
                }
                .disabled(scene == nil)
            }
            .padding()
            if let scene { GraphBrowser(scene: scene, selection: $selection, style: style) } else { Spacer() }
        }
        .frame(minWidth: 480, minHeight: 360)
        .task(id: profile) {
            selection = nil
            do {
                let placed = try await profile.scene(font: style.font)
                // A profile chosen meanwhile has its own task.
                guard !Task.isCancelled else { return }
                scene = placed
                message = placed.diagnostics.map(\.message).joined(separator: ", ")
            } catch {
                scene = nil
                message = "\(error)"
            }
        }
        .fileExporter(isPresented: Binding(get: { export != nil }, set: { if !$0 { export = nil } }), document: export,
                      contentType: .pdf, defaultFilename: profile.rawValue) { result in
            if case .failure(let error) = result { message = error.localizedDescription }
        }
    }
}

struct PDFFile: FileDocument {
    static let readableContentTypes = [UTType.pdf]
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { .init(regularFileWithContents: data) }
}
#else
@main enum GraphExample {
    static func main() { print("The example app needs macOS or iOS. Try graph-gallery.") }
}
#endif
