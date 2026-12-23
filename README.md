# Swift-Graph-Graphics

A Swift package for drawing graphs and ordered trees from measured data. Early development, Swift 6.4, macOS 15 and iOS 18.

- **GraphGraphicsCore** validates prepared polylines and places ordered trees in indented rows. It has no package dependencies.
- **GraphGraphicsSwiftUI** draws those connectors in a Canvas and uses SwiftUI text for the labels. The caller supplies node sizes in points including padding.

```swift
import GraphGraphicsCore
import GraphGraphicsSwiftUI

func example() throws -> GraphSceneView {
    let root = try MeasuredNode(id: "docs", label: "Documents", width: 160, height: 36)
    let leaf = try MeasuredNode(id: "trees", label: "Trees", width: 120, height: 32)
    let scene = try IndentedTreeLayout().layout([TreeItem(root), TreeItem(leaf, parent: root.id)])
    return GraphSceneView(scene: scene)
}
```

Run `swift test` from the package root. The preview uses single-line labels and plain connectors. Directed markers, automatic text measurement, tidy and radial layouts, vector export, Graphviz and the ElkSwift experiment are [planned work](Documentation/Plan.md).

[Cross-repository implementation guide](Documentation/Codex.md) · [Graphviz geometry plan](https://github.com/ThorFuchs/Swift-GraphViz/blob/main/Documentation/LayoutPlan.md)
