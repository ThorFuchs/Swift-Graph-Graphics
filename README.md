# Swift-Graph-Graphics

Draws graphs and ordered trees from measured data, natively in SwiftUI, PDF and SVG. Early development, Swift 6.4, macOS 15 and iOS 18. The core also runs on Linux.

![A control flow with groups, ports and labels](Documentation/images/control-flow-groups.svg)

| Product | Contents |
| --- | --- |
| **GraphGraphicsCore** | Validated graphs and scenes, tree layouts (indented, tidy, radial, mind map, work breakdown, cause and effect, containment, structured data, tournament, organization, family, decision, fault tree, bow-tie), tables with rows (entity relationship, data lineage), network layouts (circular, force, clustered, radial, rings, two columns, bundled, causal loop, ranked, process chain, process cycle, swimlanes), SVG export, hit testing and keyboard navigation. No dependencies. |
| **GraphGraphicsPDF** | Text measurement with Core Text, PDF and bitmaps |
| **GraphGraphicsSwiftUI** | `GraphSceneView` and the interactive `GraphBrowser` with accessibility |
| **GraphGraphicsGraphviz** | Automatic layout of graphs with [Swift-GraphViz](https://github.com/ThorFuchs/Swift-GraphViz) 0.3 or later. Needs the package trait `Graphviz`. |
| **GraphGraphicsVectorKit** | PDF and PNG from the exported SVG with [Swift-VectorKit](https://github.com/ThorFuchs/Swift-VectorKit). Needs the package trait `VectorKit`. |
| **GraphGraphicsScene** | Hands a graph to the shared `DiagramScene` of [Swift-DiagramKit](https://github.com/ThorFuchs/Swift-DiagramKit), with its SVG and its SwiftUI view with selection and context menus. Needs the package trait `DiagramScene`. |

```swift
import GraphGraphicsCore
import GraphGraphicsPDF
import GraphGraphicsSwiftUI

func example() throws -> GraphSceneView {
    let text = GraphText(font: GraphStyle.light.font)
    let root = try text.node(id: "docs", label: "Documents")
    let leaf = try text.node(id: "trees", label: "Trees")
    let scene = try TidyTreeLayout().layout([TreeItem(root), TreeItem(leaf, parent: root.id)])
    return GraphSceneView(scene: scene)
}
```

The caller measures, a provider places, and one immutable `GraphScene` feeds every output. Selection, colors and zoom never start a layout. Problems such as a missing route are listed in `scene.diagnostics`.

Networks are placed without any dependency:

![An office network with device icons](Documentation/images/network-topology.svg)

```swift
let scene = try ClusteredNetworkLayout().layout(graph)   // a MeasuredGraph
```

Size, color and line width can carry values, groups become hulls, and a legend can stand below:

![Authors in three groups, with circles as large as their number of papers](Documentation/images/valued-network.svg)

Processes run through the lanes of the people who do the work:

![An order that passes customer, sales, finance and warehouse](Documentation/images/swimlane.svg)

```swift
let scene = try SwimlaneLayout().layout(graph)   // a MeasuredGraph whose groups are the lanes
```

Organizations have assistants and second reporting lines, and families have two parents for a child:

![An organization with two assistants and a dashed second line](Documentation/images/organization-chart.svg)

![Four generations of a family](Documentation/images/family-tree.svg)

Decision trees compute their expected values, and tables link row to row:

![A decision tree with probabilities, values and a thick best branch](Documentation/images/decision-tree.svg)

![An entity-relationship diagram in crow's foot notation](Documentation/images/entity-relationship.svg)

A control flow with the usual shapes for start, decision and data needs no Graphviz either, if you say which rank a step is on:

![A control flow with two decisions](Documentation/images/shaped-control-flow.svg)

Control flows with groups, ports, constraints and free ranks are placed by Graphviz, which runs inside the app. Graphviz only computes places and routes; this package draws them:

![A flowchart with nested groups, decisions, a thick main path and a dashed way back](Documentation/images/grouped-flowchart.svg)

Enable the trait where you add the package:

```swift
.package(url: "https://github.com/ThorFuchs/Swift-Graph-Graphics.git", from: "0.6.0", traits: ["Graphviz"])
```

```swift
import GraphGraphicsGraphviz

let scene = try GraphvizGraphLayout(.dot).layout(graph)   // a MeasuredGraph
```

Without a trait, the package has no dependencies and downloads nothing.

- [Supported profiles, limits and examples](Documentation/Profiles.md)
- [Matrix of the layouts since 0.4.0](Documentation/LayoutMatrix.md): expected geometry, tests, catalogue keys
- [Comparison with ElkSwift](Documentation/ElkComparison.md)
- [Plan and status](Documentation/Plan.md) · [Work in both repositories](Documentation/Codex.md)

Run `swift test` from the package root.
