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
