// SPDX-License-Identifier: Apache-2.0
#if VectorKit && canImport(VectorKit)
import CoreText
import Foundation
import GraphGraphicsCore
import VectorKit

/// PDF and PNG from the same SVG that is exported, for hosts that treat every diagram as SVG.
///
/// Swift-VectorKit draws without WebKit and with the system's fonts. `GraphRenderer` in
/// GraphGraphicsPDF doesn't take the way through SVG and uses the font that measured the labels.
///
/// Prefer `GraphRenderer` for labels in Chinese or Japanese and for combined emoji: Swift-VectorKit 0.3
/// draws the former with a thin face and can show boxes for the latter.
extension SVGExporter {
    /// A one-page vector PDF with searchable text. One scene point is one PDF point.
    ///
    /// Without a `renderer`, the fonts include those the system uses for the scripts in the labels.
    public func pdf(_ scene: GraphScene, renderer: VectorRenderer? = nil) throws -> VectorPDF {
        try (renderer ?? Self.renderer(for: scene)).pdf(from: svg(scene))
    }

    /// A PNG with `scale` pixels per scene point.
    public func png(_ scene: GraphScene, scale: Double = 2, renderer: VectorRenderer? = nil) throws -> VectorImage {
        try (renderer ?? Self.renderer(for: scene)).png(from: svg(scene), scale: scale)
    }

    /// `VectorFontSet.system` holds Latin families only and draws boxes for Japanese or emoji.
    static func renderer(for scene: GraphScene) -> VectorRenderer {
        let labels = scene.nodes.map(\.value.label) + scene.edges.compactMap(\.label?.text) + scene.groups.compactMap(\.label?.text)
        let families = fallbackFamilies(for: labels)
        return families.isEmpty ? VectorRenderer() : VectorRenderer(fonts: .coreText(families: VectorFontSet.commonFamilies + families))
    }

    /// The families Core Text switches to for characters outside of Helvetica Neue. That font, unlike
    /// the system font, falls back to families that can be looked up by name.
    static func fallbackFamilies(for labels: [String]) -> [String] {
        let base = CTFontCreateWithName("Helvetica Neue" as CFString, 12, nil)
        var families = Set<String>()
        for character in Set(labels.joined()) where !character.isASCII {
            let text = String(character) as CFString
            let font = CTFontCreateForString(base, text, CFRange(location: 0, length: CFStringGetLength(text)))
            let family = CTFontCopyFamilyName(font) as String
            // PingFang keeps its outlines in a table that Swift-VectorKit 0.3 can't read: the text would be empty.
            families.formUnion(family.hasPrefix("PingFang") ? ["Hiragino Sans", "Hiragino Sans GB"] : [family])
        }
        return families.subtracting(VectorFontSet.commonFamilies).sorted()
    }
}
#endif
