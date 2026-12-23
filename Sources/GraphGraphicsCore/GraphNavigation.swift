// SPDX-License-Identifier: Apache-2.0

/// What `GraphBrowser` does with keys and gestures, without a view. All points are in view coordinates.
package struct GraphNavigation: Hashable, Sendable {
    package enum Key: Hashable, Sendable {
        case arrow(GraphDirection), escape, enter
        case character(String)
    }

    package enum Outcome: Hashable, Sendable {
        case ignored, handled
        case activate(GraphElementID)
    }

    /// The visible part of the window.
    package struct Size: Hashable, Sendable {
        package let width, height: Double
        package init(width: Double, height: Double) {
            self.width = width
            self.height = height
        }
    }

    private struct Gesture: Hashable, Sendable {
        var start: GraphViewport
        var translation: GraphPoint?
        var pinch: Pinch?
        struct Pinch: Hashable, Sendable { let factor: Double, anchor: GraphPoint }

        var viewport: GraphViewport {
            let zoomed = pinch.map { start.zoomed(by: $0.factor, around: $0.anchor) } ?? start
            return translation.map { zoomed.panned(x: $0.x, y: $0.y) } ?? zoomed
        }
    }

    package var selection: GraphElementID?
    /// `nil` until the person moves the scene. Until then it always fits.
    package private(set) var moved: GraphViewport?
    private var gesture: Gesture?

    package init(selection: GraphElementID? = nil) { self.selection = selection }

    package func viewport(showing canvas: GraphRect, in size: Size) -> GraphViewport {
        moved ?? GraphViewport(fitting: canvas, width: size.width, height: size.height)
    }

    /// Shows the whole scene again.
    package mutating func fit() {
        moved = nil
        gesture = nil
    }

    package mutating func tap(at point: GraphPoint, in interaction: GraphInteraction, viewport: GraphViewport) {
        selection = interaction.element(at: viewport.scene(point), tolerance: 8 / viewport.scale)
    }

    /// Selects an element and moves the smallest distance that shows it.
    package mutating func choose(_ element: GraphElementID, in interaction: GraphInteraction, viewport: GraphViewport, size: Size) {
        selection = element
        guard let frame = interaction.frame(of: element) else { return }
        let revealed = viewport.revealing(frame, width: size.width, height: size.height)
        if revealed != viewport { moved = revealed }
    }

    // A drag and a pinch can run at the same time and end one after the other. Both report their
    // total since they began.

    package mutating func drag(by translation: GraphPoint, from viewport: GraphViewport) {
        update(from: viewport) { $0.translation = translation }
    }

    package mutating func pinch(by factor: Double, around anchor: GraphPoint, from viewport: GraphViewport) {
        update(from: viewport) { $0.pinch = .init(factor: factor, anchor: anchor) }
    }

    package mutating func endDrag() {
        guard var current = gesture, let translation = current.translation else { return }
        // The pinch goes on from here, and scales what was dragged so far.
        let growth = current.viewport.scale / current.start.scale
        current.start = current.start.panned(x: translation.x / growth, y: translation.y / growth)
        current.translation = nil
        gesture = current.pinch == nil ? nil : current
    }

    package mutating func endPinch() {
        guard var current = gesture, let pinch = current.pinch else { return }
        current.start = current.start.zoomed(by: pinch.factor, around: pinch.anchor)
        current.pinch = nil
        gesture = current.translation == nil ? nil : current
    }

    private mutating func update(from viewport: GraphViewport, _ change: (inout Gesture) -> Void) {
        var current = gesture ?? Gesture(start: viewport)
        change(&current)
        gesture = current
        moved = current.viewport
    }

    package mutating func press(_ key: Key, in interaction: GraphInteraction, viewport: GraphViewport, size: Size) -> Outcome {
        func choose(_ element: GraphElementID?) -> Outcome {
            guard let element else { return .ignored }
            self.choose(element, in: interaction, viewport: viewport, size: size)
            return .handled
        }
        let center = GraphPoint(x: size.width / 2, y: size.height / 2)
        switch key {
        case .arrow(let direction):
            guard case .node(let id) = selection else { return choose(interaction.element(following: nil)) }
            return choose(interaction.node(from: id, towards: direction).map { .node($0) })
        case .escape:
            guard selection != nil else { return .ignored }
            selection = nil
        case .enter:
            return selection.map { .activate($0) } ?? .ignored
        case .character("+"), .character("="): moved = viewport.zoomed(by: 1.25, around: center)
        case .character("-"): moved = viewport.zoomed(by: 0.8, around: center)
        case .character("0"): fit()
        case .character("n"): return choose(interaction.element(following: selection))
        case .character("p"): return choose(interaction.element(following: selection, backward: true))
        case .character: return .ignored
        }
        return .handled
    }
}
