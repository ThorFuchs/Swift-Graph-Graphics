// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import GraphGraphicsCore
import SwiftUI

/// Intrinsic-size preview. Use a scroll view for large scenes.
/// Connectors use Canvas and labels remain accessible SwiftUI views.
public struct GraphSceneView: View {
    public let scene: GraphScene

    public init(scene: GraphScene) {
        self.scene = scene
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for edge in scene.edges {
                    var path = Path()
                    for (index, point) in edge.points.enumerated() {
                        let p = CGPoint(x: point.x, y: point.y)
                        if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                    context.stroke(path, with: .color(.secondary), lineWidth: 1.5)
                }
            }
            .accessibilityHidden(true)
            ForEach(scene.nodes) { node in
                Text(verbatim: node.value.label)
                    .font(.body)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .frame(width: node.value.width, height: node.value.height, alignment: .leading)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                    .position(x: node.origin.x + node.value.width / 2, y: node.origin.y + node.value.height / 2)
            }
        }
        .frame(width: scene.width, height: scene.height)
    }
}
#endif
