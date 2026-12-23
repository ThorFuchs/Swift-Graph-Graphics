// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import GraphGraphicsCore
import GraphGraphicsPDF
import SwiftUI

/// A scene at its natural size, without interaction. The canvas uses the code that writes the PDF.
public struct GraphSceneView: View {
    private let interaction: GraphInteraction
    private let renderer: GraphRenderer
    private let words: GraphVocabulary

    public init(scene: GraphScene, style: GraphStyle = .light, vocabulary: GraphVocabulary = .english) {
        interaction = GraphInteraction(scene)
        renderer = GraphRenderer(scene, style: style)
        words = vocabulary
    }

    public var body: some View {
        let canvas = renderer.drawing.canvas
        GraphCanvas(renderer: renderer, viewport: .init(offset: .init(x: -canvas.x, y: -canvas.y)), selection: [])
            .frame(width: canvas.width, height: canvas.height)
            .graphAccessibility(interaction.accessibilityElements(words), words: words, viewport: .init(offset: .init(x: -canvas.x, y: -canvas.y)),
                                selection: nil, select: nil, activate: nil)
    }
}

/// Draws visible content only. Never runs a layout.
struct GraphCanvas: View {
    let renderer: GraphRenderer
    let viewport: GraphViewport
    let selection: Set<GraphElementID>

    var body: some View {
        Canvas { context, size in
            if let background = renderer.style.background {
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(cgColor: background.cgColor)))
            }
            context.withCGContext { cg in
                cg.translateBy(x: viewport.offset.x, y: viewport.offset.y)
                cg.scaleBy(x: viewport.scale, y: viewport.scale)
                renderer.draw(in: cg, selection: selection)
            }
        }
    }
}

extension View {
    /// Replaces the drawing by one accessible element per node, edge and group, in reading order.
    func graphAccessibility(_ elements: [GraphAccessibilityElement], words: GraphVocabulary, viewport: GraphViewport, selection: GraphElementID?,
                            select: ((GraphElementID) -> Void)?, activate: ((GraphElementID) -> Void)?) -> some View {
        accessibilityRepresentation {
            ZStack(alignment: .topLeading) {
                ForEach(Array(elements.enumerated()), id: \.element.id) { index, element in
                    let frame = viewport.view(element.frame)
                    Color.clear
                        .frame(width: max(frame.width, 1), height: max(frame.height, 1))
                        .accessibilityElement()
                        .accessibilityLabel(Text(verbatim: element.label))
                        .accessibilityValue(Text(verbatim: element.value))
                        .accessibilityAddTraits(element.id == selection ? .isSelected : [])
                        .accessibilitySortPriority(Double(elements.count - index))
                        .accessibilityActions {
                            if let select { Button { select(element.id) } label: { Text(verbatim: words.select) } }
                            if let activate { Button { activate(element.id) } label: { Text(verbatim: words.open) } }
                        }
                        .position(x: frame.center.x, y: frame.center.y)
                }
            }
        }
    }
}
#endif
