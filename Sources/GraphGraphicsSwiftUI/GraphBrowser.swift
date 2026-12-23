// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import GraphGraphicsCore
import GraphGraphicsPDF
import SwiftUI

/// An interactive scene: select, pan, zoom, and move with the keyboard.
///
/// - Tap or click selects the element under the pointer, or nothing.
/// - Drag pans, pinch zooms around the fingers, `+`, `-` and `0` zoom and fit.
/// - Arrow keys move to the next node on that side. Tab isn't captured. `n` and `p` go through
///   all elements in reading order, Return activates and Escape clears the selection.
///
/// The view keeps the scene it was given. Selection, appearance and zoom never start a layout.
public struct GraphBrowser: View {
    private let interaction: GraphInteraction
    private let renderer: GraphRenderer
    private let elements: [GraphAccessibilityElement]
    private let onActivate: ((GraphElementID) -> Void)?
    @Binding private var selection: GraphElementID?
    /// `nil` until the person moves the scene. Until then it always fits.
    @State private var moved: GraphViewport?
    @State private var gestureStart: GraphViewport?
    @FocusState private var isFocused: Bool

    public init(scene: GraphScene, selection: Binding<GraphElementID?>, style: GraphStyle = .light,
                vocabulary: GraphVocabulary = .english, onActivate: ((GraphElementID) -> Void)? = nil) {
        interaction = GraphInteraction(scene)
        renderer = GraphRenderer(scene, style: style)
        elements = interaction.accessibilityElements(vocabulary)
        _selection = selection
        self.onActivate = onActivate
    }

    public var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let fitted = GraphViewport(fitting: renderer.drawing.canvas, width: size.width, height: size.height)
            let viewport = moved ?? fitted
            GraphCanvas(renderer: renderer, viewport: viewport, selection: selection.map { [$0] } ?? [])
                .contentShape(Rectangle())
                .gesture(tap(viewport))
                .simultaneousGesture(pan(viewport))
                .simultaneousGesture(magnify(viewport))
                .focusable()
                .focused($isFocused)
                .onKeyPress(phases: [.down, .repeat]) { press in handle(press, viewport: viewport, size: size) }
                .graphAccessibility(elements, viewport: viewport, selection: selection,
                                    select: { choose($0, viewport: viewport, size: size) }, activate: onActivate)
        }
        .clipped()
        .onChange(of: interaction.scene) { moved = nil }
    }

    private func tap(_ viewport: GraphViewport) -> some Gesture {
        SpatialTapGesture().onEnded { value in
            isFocused = true
            let point = viewport.scene(.init(x: value.location.x, y: value.location.y))
            selection = interaction.element(at: point, tolerance: 8 / viewport.scale)
        }
    }

    private func pan(_ viewport: GraphViewport) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let start = gestureStart ?? viewport
                gestureStart = start
                moved = start.panned(x: value.translation.width, y: value.translation.height)
            }
            .onEnded { _ in gestureStart = nil }
    }

    private func magnify(_ viewport: GraphViewport) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = gestureStart ?? viewport
                gestureStart = start
                moved = start.zoomed(by: value.magnification, around: .init(x: value.startLocation.x, y: value.startLocation.y))
            }
            .onEnded { _ in gestureStart = nil }
    }

    private func choose(_ element: GraphElementID?, viewport: GraphViewport, size: CGSize) {
        selection = element
        if let frame = element.flatMap(interaction.frame(of:)) {
            let revealed = viewport.revealing(frame, width: size.width, height: size.height)
            if revealed != viewport { moved = revealed }
        }
    }

    private func handle(_ press: KeyPress, viewport: GraphViewport, size: CGSize) -> KeyPress.Result {
        guard press.modifiers.subtracting([.shift, .numericPad]).isEmpty else { return .ignored }
        let center = GraphPoint(x: size.width / 2, y: size.height / 2)
        func move(_ direction: GraphDirection) -> KeyPress.Result {
            guard case .node(let id) = selection else {
                choose(interaction.element(following: nil), viewport: viewport, size: size)
                return .handled
            }
            guard let next = interaction.node(from: id, towards: direction) else { return .ignored }
            choose(.node(next), viewport: viewport, size: size)
            return .handled
        }
        switch press.key {
        case .leftArrow: return move(.left)
        case .rightArrow: return move(.right)
        case .upArrow: return move(.up)
        case .downArrow: return move(.down)
        case .escape:
            guard selection != nil else { return .ignored }
            selection = nil
        case .return:
            guard let selection, let onActivate else { return .ignored }
            onActivate(selection)
        default:
            switch press.characters {
            case "+", "=": moved = viewport.zoomed(by: 1.25, around: center)
            case "-": moved = viewport.zoomed(by: 0.8, around: center)
            case "0": moved = nil
            case "n", "p":
                guard let next = interaction.element(following: selection, backward: press.characters == "p") else { return .ignored }
                choose(next, viewport: viewport, size: size)
            default: return .ignored
            }
        }
        return .handled
    }
}
#endif
