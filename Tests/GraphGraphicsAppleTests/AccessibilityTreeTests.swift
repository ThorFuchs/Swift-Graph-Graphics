// SPDX-License-Identifier: Apache-2.0
#if canImport(AppKit) && canImport(SwiftUI)
import AppKit
import GraphGraphicsCore
import GraphGraphicsPDF
import GraphGraphicsSwiftUI
import SwiftUI
import Testing

/// Reads the live view the way VoiceOver does, through AppKit's accessibility tree.
@MainActor @Suite struct AccessibilityTreeTests {
    @MainActor @Observable final class Model {
        var selection: GraphElementID?
        var opened: [GraphElementID] = []
    }

    struct Host: View {
        let scene: GraphScene
        @Bindable var model: Model
        var body: some View {
            GraphBrowser(scene: scene, selection: $model.selection, vocabulary: .german) { model.opened.append($0) }
        }
    }

    /// An element of the tree. SwiftUI's nodes answer the methods of `NSAccessibilityProtocol` but don't declare it,
    /// so a cast to the protocol drops them.
    @MainActor struct Element {
        let object: NSObject

        private func read(_ key: String, getter: String? = nil) -> Any? {
            object.responds(to: NSSelectorFromString(getter ?? key)) ? object.value(forKey: key) : nil
        }

        var children: [Element] { (read("accessibilityChildren") as? [Any] ?? []).compactMap { $0 as? NSObject }.map(Element.init) }
        var label: String { read("accessibilityLabel") as? String ?? "" }
        /// SwiftUI gives the value of an element without a specific role as the description of its value.
        var value: String { (read("accessibilityValue") ?? read("accessibilityValueDescription")) as? String ?? "" }
        var actions: [NSAccessibilityCustomAction] { read("accessibilityCustomActions") as? [NSAccessibilityCustomAction] ?? [] }
        var isSelected: Bool { read("accessibilitySelected", getter: "isAccessibilitySelected") as? Bool ?? false }
        var frame: NSRect { read("accessibilityFrame") as? NSRect ?? .null }
    }

    /// A window that is never shown.
    @MainActor final class Screen {
        let window: NSWindow
        let view: NSView

        init(_ content: some View, width: Double, height: Double) {
            // SwiftUI builds the tree only for an assistive app. VoiceOver announces itself with this attribute.
            NSApplication.shared.setValue(true, forKey: "accessibilityEnhancedUserInterface")
            view = NSHostingView(rootView: content)
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            view.layoutSubtreeIfNeeded()
        }

        /// The labelled elements, in the order they are read.
        var elements: [Element] {
            view.layoutSubtreeIfNeeded()
            func visit(_ element: Element) -> [Element] {
                let children = element.children
                return children.isEmpty ? [element] : children.flatMap(visit)
            }
            return visit(Element(object: view)).filter { !$0.label.isEmpty }
        }

        /// The frame from the upper left of the view.
        func frame(_ element: Element) -> CGRect {
            let inWindow = window.convertFromScreen(element.frame)
            return CGRect(x: inWindow.minX, y: view.bounds.height - inWindow.maxY, width: inWindow.width, height: inWindow.height)
        }
    }

    private func network() throws -> GraphScene {
        let text = GraphText(font: .init(size: 12))
        let a = try text.node(id: "a", label: "Eingabe", group: "g"), b = try text.node(id: "b", label: "日本語"), c = try text.node(id: "c", label: "نص عربي")
        func line(_ y: Double) -> [GraphPoint] { [.init(x: 20 + a.width, y: y), .init(x: 220, y: y)] }
        return try GraphScene(
            nodes: [.init(a, origin: .init(x: 20, y: 30)), .init(b, origin: .init(x: 220, y: 30)), .init(c, origin: .init(x: 220, y: 100))],
            groups: [.init(id: "g", frame: .init(x: 0, y: 0, width: a.width + 40, height: 80), label: .init("Dienst", frame: .init(x: 10, y: 4, width: 60, height: 18)))],
            edges: [
                .init(id: "e", source: "a", target: "b", arrows: .forward, points: line(40)),
                .init(id: "hidden", source: .node("a"), target: .node("c"), sections: [], isConstraint: true),
            ])
    }

    /// The state of a view changes with the next pass of the run loop.
    private func wait(for condition: @MainActor () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func everyElementIsReadInOrderWithItsConnections() throws {
        let scene = try network(), screen = Screen(Host(scene: scene, model: Model()), width: 600, height: 400)
        let expected = GraphInteraction(scene).accessibilityElements(.german)
        let elements = screen.elements
        #expect(elements.map { $0.label } == ["Eingabe", "日本語", "نص عربي", "Eingabe nach 日本語", "Gruppe Dienst"], "constraints are never read")
        #expect(elements.map { $0.value } == expected.map { $0.value })
        #expect(elements.first?.value == "In Gruppe Dienst. Verbunden mit 日本語")
        // SwiftUI lists the actions of every view from last to first, so their order isn't checked.
        for element in elements { #expect(element.actions.map { $0.name }.sorted() == ["Auswählen", "Öffnen"]) }
    }

    /// Values, signs, rows and barriers are read with their names in every layout of Documentation/LayoutMatrix.md.
    @Test func examplesAreReadCompletely() throws {
        for (name, scene) in try Samples.examples() {
            let screen = Screen(Host(scene: scene, model: Model()), width: 1000, height: 800)
            let expected = GraphInteraction(scene).accessibilityElements(.german), elements = screen.elements
            // A label can have several lines. How the system joins them doesn't matter here.
            func words(_ text: String) -> [Substring] { text.split { $0.isWhitespace } }
            #expect(elements.map { words($0.label) } == expected.map { words($0.label) }, "\(name)")
            #expect(elements.map { words($0.value) } == expected.map { words($0.value) }, "\(name)")
        }
    }

    @Test func actionsSelectAndOpen() async throws {
        let model = Model(), screen = Screen(Host(scene: try network(), model: model), width: 600, height: 400)
        #expect(screen.elements.count == 5 && screen.elements.allSatisfy { !$0.isSelected })
        func action(_ name: String, of index: Int) throws -> NSAccessibilityCustomAction {
            let elements = screen.elements
            let element = try #require(elements.indices.contains(index) ? elements[index] : nil)
            return try #require(element.actions.first { $0.name == name })
        }
        let select = try #require(action("Auswählen", of: 1).handler)
        _ = select()
        try await wait { screen.elements.map { $0.isSelected } == [false, true, false, false, false] }
        #expect(model.selection == .node("b"))
        #expect(screen.elements.map { $0.isSelected } == [false, true, false, false, false], "the selected element is announced as selected")
        let open = try #require(action("Öffnen", of: 0).handler)
        _ = open()
        #expect(model.opened == [.node("a")] && model.selection == .node("b"))
    }

    @Test func framesFollowTheDrawing() async throws {
        let scene = try network(), screen = Screen(Host(scene: scene, model: Model()), width: 600, height: 400)
        /// Where the element would be if the whole drawing fits the window.
        func expected() -> [CGRect] {
            var navigation = GraphNavigation()
            navigation.fit()
            let viewport = navigation.viewport(showing: GraphRenderer(scene).drawing.canvas, in: .init(width: screen.view.bounds.width, height: screen.view.bounds.height))
            return scene.nodes.map { node in
                let frame = viewport.view(node.frame)
                return CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
            }
        }
        func matches() -> Bool {
            zip(screen.elements.map(screen.frame), expected()).allSatisfy {
                abs($0.minX - $1.minX) < 1 && abs($0.minY - $1.minY) < 1 && abs($0.width - $1.width) < 1 && abs($0.height - $1.height) < 1
            }
        }
        #expect(screen.elements.count == 5 && matches())
        let before = expected()
        screen.window.setContentSize(NSSize(width: 200, height: 120))
        try await wait(for: matches)
        #expect(expected() != before && matches(), "a smaller window has a smaller drawing")
    }
}
#endif
