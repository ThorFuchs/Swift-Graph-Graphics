// SPDX-License-Identifier: Apache-2.0
#if VectorKit && canImport(VectorKit)
import GraphGraphicsCore
import VectorKit

/// PDF and PNG from the same SVG that is exported, for hosts that treat every diagram as SVG.
///
/// Swift-VectorKit draws without WebKit and with the system's fonts. `GraphRenderer` in
/// GraphGraphicsPDF doesn't take the way through SVG and uses the font that measured the labels.
extension SVGExporter {
    /// A one-page vector PDF with searchable text. One scene point is one PDF point.
    public func pdf(_ scene: GraphScene, renderer: VectorRenderer = VectorRenderer()) throws -> VectorPDF {
        try renderer.pdf(from: svg(scene))
    }

    /// A PNG with `scale` pixels per scene point.
    public func png(_ scene: GraphScene, scale: Double = 2, renderer: VectorRenderer = VectorRenderer()) throws -> VectorImage {
        try renderer.png(from: svg(scene), scale: scale)
    }
}
#endif
