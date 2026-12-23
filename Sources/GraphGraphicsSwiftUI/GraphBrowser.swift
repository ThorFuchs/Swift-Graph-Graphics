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
    private let words: GraphVocabulary
    private let onActivate: ((GraphElementID) -> Void)?
    @Binding private var selection: GraphElementID?
    /// Decides what keys and gestures do. The binding owns the selection.
    @State private var navigation = GraphNavigation()
    @FocusState private var isFocused: Bool

    public init(scene: GraphScene, selection: Binding<GraphElementID?>, style: GraphStyle = .light,
                vocabulary: GraphVocabulary = .english, onActivate: ((GraphElementID) -> Void)? = nil) {
        interaction = GraphInteraction(scene)
        renderer = GraphRenderer(scene, style: style)
        elements = interaction.accessibilityElements(vocabulary)
        words = vocabulary
        _selection = selection
        self.onActivate = onActivate
    }

    public var body: some View {
        GeometryReader { geometry in
            let size = GraphNavigation.Size(width: geometry.size.width, height: geometry.size.height)
            let viewport = navigation.viewport(showing: renderer.drawing.canvas, in: size)
            GraphCanvas(renderer: renderer, viewport: viewport, selection: selection.map { [$0] } ?? [])
                .contentShape(Rectangle())
                .gesture(tap(viewport))
                .simultaneousGesture(pan(viewport))
                .simultaneousGesture(magnify(viewport))
                .focusable()
                .focused($isFocused)
                .onKeyPress(phases: [.down, .repeat]) { press in handle(press, viewport: viewport, size: size) }
                .graphAccessibility(elements, words: words, viewport: viewport, selection: selection,
                                    select: { element in navigate { $0.choose(element, in: interaction, viewport: viewport, size: size) } },
                                    activate: onActivate)
        }
        .clipped()
        .onChange(of: interaction.scene) { navigation.fit() }
    }

    @discardableResult private func navigate<Result>(_ change: (inout GraphNavigation) -> Result) -> Result {
        var next = navigation
        next.selection = selection
        let result = change(&next)
        navigation = next
        if next.selection != selection { selection = next.selection }
        return result
    }

    private func tap(_ viewport: GraphViewport) -> some Gesture {
        SpatialTapGesture().onEnded { value in
            isFocused = true
            navigate { $0.tap(at: .init(x: value.location.x, y: value.location.y), in: interaction, viewport: viewport) }
        }
    }

    private func pan(_ viewport: GraphViewport) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in navigate { $0.drag(by: .init(x: value.translation.width, y: value.translation.height), from: viewport) } }
            .onEnded { _ in navigate { $0.endDrag() } }
    }

    private func magnify(_ viewport: GraphViewport) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                navigate { $0.pinch(by: value.magnification, around: .init(x: value.startLocation.x, y: value.startLocation.y), from: viewport) }
            }
            .onEnded { _ in navigate { $0.endPinch() } }
    }

    private func handle(_ press: KeyPress, viewport: GraphViewport, size: GraphNavigation.Size) -> KeyPress.Result {
        guard press.modifiers.subtracting([.shift, .numericPad]).isEmpty else { return .ignored }
        let key: GraphNavigation.Key = switch press.key {
        case .leftArrow: .arrow(.left)
        case .rightArrow: .arrow(.right)
        case .upArrow: .arrow(.up)
        case .downArrow: .arrow(.down)
        case .escape: .escape
        case .return: .enter
        default: .character(press.characters)
        }
        switch navigate({ $0.press(key, in: interaction, viewport: viewport, size: size) }) {
        case .ignored: return .ignored
        case .handled: return .handled
        case .activate(let element):
            guard let onActivate else { return .ignored }
            onActivate(element)
            return .handled
        }
    }
}
#endif
