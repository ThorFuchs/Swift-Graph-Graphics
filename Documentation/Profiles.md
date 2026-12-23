# Supported profiles

Six profiles are ready for use. Each one is chosen explicitly; no provider replaces another.

| Profile | Input and its checks | Placement | Routing | Example |
| --- | --- | --- | --- | --- |
| `prepared-directed-network` | `GraphScene`: IDs, references, finite geometry, limits | by the caller | by the caller | [JSON](../Examples/prepared-directed-network.json), [image](images/prepared-directed-network.svg) |
| `indented-tree` | `[TreeItem]`: one root, one parent, no cycle | `IndentedTreeLayout` | right angles | [JSON](../Examples/tree.json), [image](images/indented-tree.svg) |
| `tidy-tree` | same | `TidyTreeLayout`, four directions | curves or right angles | same, [image](images/tidy-tree.svg) |
| `radial-node-tree` | same | `RadialTreeLayout` | radial | same, [image](images/radial-node-tree.svg) |
| `mindmap` | same, plus a side for each branch | `MindMapLayout` | curves or right angles | same, [image](images/mindmap.svg) |
| `control-flow` | `MeasuredGraph`: IDs, references, ports, groups | `GraphvizGraphLayout(.dot)`, **not released** | Graphviz splines | [plain](../Examples/control-flow.json), [image](images/control-flow.svg); [groups, ports, labels](../Examples/grouped-control-flow.json), [image](images/control-flow-groups.svg) |

All six end in a `GraphScene` and share one drawing:

| Output | Product | Platforms |
| --- | --- | --- |
| SVG | GraphGraphicsCore | all, tested on Linux |
| SwiftUI view, interaction, accessibility | GraphGraphicsSwiftUI | macOS 15, iOS 18 |
| PDF, bitmap | GraphGraphicsPDF | macOS 15, iOS 18 |
| PDF and PNG from the SVG | GraphGraphicsVectorKit with the trait `VectorKit` | macOS 15, iOS 18 |

For documents, prefer GraphGraphicsPDF: it draws with the font that measured the labels. Through Swift-VectorKit 0.3, Chinese and Japanese labels get a thin face, and combined emoji such as families can become boxes.

## Graphviz engines

The provider is in [Integrations/Graphviz](../Integrations/Graphviz) until a version of Swift-GraphViz with layout geometry is published. The bridge itself is released, so no Rust is needed.

| Engine | Groups and group endpoints | Ports, edge labels, loops, parallel edges | Direction, constraints |
| --- | --- | --- | --- |
| dot | yes | yes | yes |
| fdp | yes | yes | no |
| neato, sfdp, twopi, circo | rejected | yes | no |

- A feature marked "rejected" throws `GraphIssue.unsupported` with the first element that needs it. Constraints are rejected outside of dot. Only dot has a direction; the other engines report that they ignored it.
- osage and patchwork aren't offered: osage ignores edges while placing, patchwork changes node sizes and draws no edges.
- An edge between a group and its own content has no route in any engine. It stays in the scene with a `missingRoute` diagnostic.
- Choose dot for control flow with groups. fdp draws only straight lines as soon as one edge ends at a group, and they may cross other nodes.
- circo often places nodes of dense graphs on top of each other, as Graphviz itself does, and some routes then end beside their node. Both are listed in the diagnostics. Use it for cycles.
- circo can place a loop over a neighboring edge. dot may cross a group title with an edge.
- Graphviz never sees text. Labels in any language keep the size the caller measured.
- A layout is at most 100,000 points per side, because Graphviz writes coordinates with five digits. dot places a flowchart with 5,000 nodes in about half a second; fdp and twopi took about 8 seconds for 500.
- A running layout can't be stopped, and other Graphviz calls wait for it.

## Not supported

Matrix, icicle and sunburst charts, circle packing, treemaps, swimlanes, sequence diagrams, complete UML notation, and parsing of DOT, Mermaid or PlantUML. Boxes and arrows alone don't make these. [ElkSwift](ElkComparison.md) was compared and isn't used.

## Use in Swift Diagram Engine

1. Measure all text with `GraphText`, with the font that will draw it, off the main actor.
2. Build `[TreeItem]` or `MeasuredGraph` and choose the provider by profile. Show the error if it throws, don't try another provider.
3. Keep one `GraphLayoutSession` per view. It runs layouts in the background, reuses results by content and provider, and returns `nil` for a request that was overtaken.
4. Show `GraphScene.diagnostics`. A missing route is part of the result.
5. For static output, no view is needed: `SVGExporter(style:).svg(scene)` on every platform, `GraphRenderer(scene, style:).pdf()` on Apple platforms.
6. Take colors from Swift-Styles with `GraphStyle(tokens:)`. A new color never needs a new layout.

Trees, prepared scenes and all exports can be adopted now without a dependency. The Graphviz provider needs a Swift-GraphViz release first, and the engine shouldn't depend on this branch.

## Run the examples

Trees and SVG need only this package. For Graphviz, check out both repositories side by side:

```sh
cd Swift-Graph-Graphics/Integrations/Graphviz
swift test
swift run graph-example                           # app with all profiles
swift run graph-gallery images /tmp/gallery       # SVG, light and dark
swift run -c release graph-gallery measure
```

`graph-example` runs on macOS. Its view also builds for iOS; to run it on a device, add `ExampleView` to an app target.

## Placement times

Milliseconds, median and 95th percentile of 30 runs after three to warm up. Linux x86_64, 4 cores, Swift 6.4.2, release build, 2026-12-23. CI measures Apple silicon in the artifact `gallery`.

| Nodes | Indented | Tidy | Radial | Mind map | SVG export |
| --- | --- | --- | --- | --- | --- |
| 50 | 0.09 / 0.14 | 0.12 / 0.16 | 0.17 / 0.21 | 0.16 / 0.20 | 0.52 / 0.56 |
| 500 | 0.95 / 1.00 | 1.23 / 1.36 | 1.56 / 1.74 | 1.38 / 1.46 | 5.18 / 5.50 |
| 5,000 | 9.24 / 9.52 | 9.77 / 11.85 | 12.38 / 16.10 | 9.24 / 11.71 | 39.70 / 53.03 |

A hundred times the nodes take about a hundred times as long or less, for every tree layout. dot needs 1.1 ms for the control flow with 5 nodes and 3.6 ms for the one with groups. Larger graphs are in [the comparison](ElkComparison.md#measurements).

## Check with VoiceOver

Tests cover the text, order and frames of the accessible elements, and what keys, taps, drags and pinches do. A person still has to hear them. In `graph-example`:

- [ ] VoiceOver reads nodes, edges and groups in reading order, each with its connections.
- [ ] Constraints are never read.
- [ ] "Select" moves the outline and keeps the focus; the selected element is announced as selected.
- [ ] Arrow keys, `n`, `p`, Return and Escape work with VoiceOver off; Tab leaves the graph.
- [ ] After zooming and panning, the focus ring sits on the element.
- [ ] Arabic, Japanese and German labels are pronounced and drawn completely.
