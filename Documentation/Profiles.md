# Supported profiles

Sixteen profiles are ready for use. Each one is chosen explicitly; no provider replaces another.

| Profile | Input and its checks | Placement | Routing | Example |
| --- | --- | --- | --- | --- |
| `prepared-directed-network` | `GraphScene`: IDs, references, finite geometry, limits | by the caller | by the caller | [JSON](../Examples/prepared-directed-network.json), [image](images/prepared-directed-network.svg) |
| `indented-tree` | `[TreeItem]`: one root, one parent, no cycle | `IndentedTreeLayout` | right angles | [JSON](../Examples/tree.json), [image](images/indented-tree.svg) |
| `tidy-tree` | same | `TidyTreeLayout`, four directions, aligned or compact levels | curves or right angles | same, [image](images/tidy-tree.svg), [compact](images/tidy-tree-compact.svg) |
| `radial-node-tree` | same | `RadialTreeLayout` | radial | same, [image](images/radial-node-tree.svg) |
| `mindmap` | same, plus a side for each branch | `MindMapLayout`, aligned or compact levels | curves or right angles | same, [image](images/mindmap.svg) |
| `work-breakdown` | same | `WorkBreakdownLayout`, one column for each main part | right angles | [JSON](../Examples/work-breakdown.json), [image](images/work-breakdown.svg) |
| `circular-network` | `MeasuredGraph` | `CircularNetworkLayout`, input order on a circle | around boxes | [JSON](../Examples/circular-network.json), [image](images/circular-network.svg) |
| `force-network` | `MeasuredGraph` | `ForceNetworkLayout`, distance follows the edges | around boxes | [JSON](../Examples/force-network.json), [image](images/force-network.svg) |
| `clustered-network` | `MeasuredGraph` with groups | `ClusteredNetworkLayout` | around boxes | [JSON](../Examples/clustered-network.json), [image](images/clustered-network.svg) |
| `network-topology` | same, with a `symbol` for each device | `ClusteredNetworkLayout` | around boxes | [JSON](../Examples/network-topology.json), [image](images/network-topology.svg) |
| `radial-network` | `RootedGraph`: every node reaches the root | `RadialNetworkLayout`, a ring for each distance | around boxes | [JSON](../Examples/radial-network.json), [image](images/radial-network.svg) |
| `rank-constrained-network` | `RankedGraph`: every node on one rank | `RankedNetworkLayout`, four directions | between the nodes of each rank | [JSON](../Examples/rank-constrained-network.json), [image](images/rank-constrained-network.svg) |
| `shaped-control-flow` | same, with a `shape` for each step | same | same | [JSON](../Examples/shaped-control-flow.json), [image](images/shaped-control-flow.svg) |
| `process-chain` | `MeasuredGraph`: one start, no branch, no cycle | `ProcessChainLayout`, in one line or in rows | straight | [JSON](../Examples/process-chain.json), [image](images/process-chain.svg) |
| `swimlane-process` | `MeasuredGraph`: every node in a group, no groups in groups | `SwimlaneLayout`, a lane for each group, four directions | right angles around the steps | [JSON](../Examples/swimlane.json), [image](images/swimlane.svg) |
| `control-flow` | `MeasuredGraph`: IDs, references, ports, groups | `GraphvizGraphLayout(.dot)` with the trait `Graphviz` | Graphviz splines | [plain](../Examples/control-flow.json), [image](images/control-flow.svg); [groups, ports, labels](../Examples/grouped-control-flow.json), [image](images/control-flow-groups.svg) |

All of them end in a `GraphScene` and share one drawing:

| Output | Product | Platforms |
| --- | --- | --- |
| SVG | GraphGraphicsCore | all, tested on Linux |
| SwiftUI view, interaction, accessibility | GraphGraphicsSwiftUI | macOS 15, iOS 18 |
| PDF, bitmap | GraphGraphicsPDF | macOS 15, iOS 18 |
| PDF and PNG from the SVG | GraphGraphicsVectorKit with the trait `VectorKit` | macOS 15, iOS 18 |

For documents, prefer GraphGraphicsPDF: it draws with the font that measured the labels. Swift-VectorKit draws Japanese and emoji a little smaller.

## Tree layouts

`TidyTreeLayout` and `MindMapLayout` use the contour algorithm of [van der Ploeg 2014](https://doi.org/10.1002/spe.2213), which extends Reingold–Tilford and Buchheim to nodes of any size and runs in linear time. Order, gaps, centered parents and mirror symmetry always hold, and equal subtrees look the same.

- `levels: .aligned` (default) puts all nodes of one depth on one line. Choose it when depth has a meaning.
- `levels: .compact` starts children directly after their own parent. Choose it for mind maps and trees that grow sideways with labels of different lengths. In 200 random trees growing to the right, the drawing got 25 % shorter, 16 % broader and 14 % smaller in area (medians).
- Against the exact minimum breadth from a linear program with the same order, gaps and centering, the median tree is optimal in both modes; the 90th percentile is 5 % (aligned) and 2 % (compact) above it, the worst case 22 % and 18 %. The program may draw equal subtrees differently, the layout doesn't. Trees built against the algorithm can be much wider than the minimum.
- The order of siblings is part of the input and never changes to save space.
- `RadialTreeLayout` moves all rings outward by the same distance when a ring is full, so the distance between rings stays the same.

## Networks

These layouts are part of `GraphGraphicsCore`. They need no Graphviz and run on every platform.

- They have no random numbers. Equal input gives an equal drawing.
- Boxes never overlap. A line that has a box in its way bows around it. If no bow is free, the edge stays and is reported as `approximated`.
- Parallel edges, both directions between two nodes and loops have lines of their own. Labels stand beside their line, away from boxes.
- `ForceNetworkLayout` and `ClusteredNetworkLayout` use stress majorization ([Gansner, Koren and North 2004](https://doi.org/10.1007/978-3-540-31843-9_25)). Position on the page means nothing beyond "a short way apart".
- `ClusteredNetworkLayout` places every group for itself, so a node stands where its own group needs it. Edges may end at a group.
- `RankedNetworkLayout` never guesses a rank. It changes the order inside a rank to save crossings, or keeps it with `order: .input`. Only this layout, the process chain and the swimlanes use the direction of the graph.
- `RadialNetworkLayout` counts edges without their direction. A node that can't reach the root is an error.
- Ports and constraints are rejected. Use dot for them.
- A network has at most 1,000 nodes, because the work grows with the square of their number. The process chain and the work breakdown take 5,000. The force layout takes 0.1 s for 200 nodes and 3 s for 1,000, measured like the [placement times](#placement-times). A ranked network with many edges across many ranks can reach its limit of 20,000 passing places earlier; both throw `GraphIssue.tooLarge`.

`GraphSymbol` puts a small icon before the label of a node: cloud, router, switch, firewall, access point, load balancer, server, database, storage, computer, phone or printer. `GraphText.node(…, symbol:)` makes room for it. VoiceOver reads the kind of device, with names from `GraphVocabulary`.

`SwimlaneLayout` puts every step after the steps before it and in the lane of its group. The lanes follow the order of the input.

- Lines have right angles, cross no step and never lie on each other. Parallel lines keep a distance, and lines that go straight ahead are placed first.
- Ways back, loops and parallel edges are allowed. A label stands beside the start of its line, because that is where a decision is read.
- Ways are chosen one after the other, by bends, crossings and length. That is no minimum for the whole drawing.

`GraphNodeShape` gives a step the usual outline of a flowchart: box, capsule (start or end), diamond (decision) or parallelogram (data). `GraphNodeShape.size(for:height:padding:)` and `GraphText.node(…, shape:)` give the size that a label needs. Lines end at the outline in every layout of this section. Tree layouts and Graphviz throw `GraphIssue.unsupported(.nodeShapes, …)`, because their lines would end beside it.

`WorkBreakdownLayout.codes(for:)` returns the codes 1, 1.1, 1.1.1 and so on. Put them into the labels before measuring.

## Graphviz engines

`GraphvizGraphLayout` is in the product `GraphGraphicsGraphviz` and needs the package trait `Graphviz`, on macOS and iOS. The trait adds Swift-GraphViz 0.3 or later, which downloads its prebuilt bridge, so no Rust is needed.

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

Matrix, icicle and sunburst charts, circle packing, treemaps, sequence diagrams, complete UML notation, and parsing of DOT, Mermaid or PlantUML. Boxes and arrows alone don't make these. [ElkSwift](ElkComparison.md) was compared and isn't used.

## Use in Swift Diagram Engine

1. Measure all text with `GraphText`, with the font that will draw it, off the main actor.
2. Build `[TreeItem]` or `MeasuredGraph` and choose the provider by profile. Show the error if it throws, don't try another provider.
3. Keep one `GraphLayoutSession` per view. It runs layouts in the background, reuses results by content and provider, and returns `nil` for a request that was overtaken.
4. Show `GraphScene.diagnostics`. A missing route is part of the result.
5. For static output, no view is needed: `SVGExporter(style:).svg(scene)` on every platform, `GraphRenderer(scene, style:).pdf()` on Apple platforms.
6. Take colors from Swift-Styles with `GraphStyle(tokens:)`. A new color never needs a new layout. A profile with node boxes, such as `diagram-rounded-v1`, sets `cornerRadius`, `nodeBorderWidth` and `nodeFill` from `DiagramShape.node`.

Trees, networks, prepared scenes and all exports need no dependency. Control flow needs the product `GraphGraphicsGraphviz` and the trait `Graphviz`. Depend on it with `.upToNextMinor(from: "0.2.0")`; the API can change with a minor version before 1.0.

## Run the examples

```sh
cd Demo
swift run graph-example                           # app with all profiles
swift run graph-gallery images /tmp/gallery       # SVG, light and dark
swift run -c release graph-gallery measure
```

`graph-example` runs on macOS. Its view also builds for iOS; to run it on a device, add `ExampleView` to an app target.

## Placement times

Milliseconds, median and 95th percentile of 30 runs after three to warm up. Linux x86_64, 4 cores, Swift 6.4.2, release build, 2026-12-23. CI measures Apple silicon in the artifact `gallery`.

| Nodes | Indented | Tidy | Radial | Mind map | SVG export |
| --- | --- | --- | --- | --- | --- |
| 50 | 0.05 / 0.08 | 0.07 / 0.09 | 0.09 / 0.11 | 0.09 / 0.12 | 0.25 / 0.31 |
| 500 | 0.54 / 0.58 | 0.70 / 0.75 | 0.81 / 0.87 | 0.75 / 0.78 | 2.71 / 2.80 |
| 5,000 | 5.74 / 5.85 | 7.33 / 7.44 | 8.39 / 8.69 | 7.62 / 7.87 | 30.17 / 30.59 |

A hundred times the nodes take about a hundred times as long or less, for every tree layout. dot needs 1.1 ms for the control flow with 5 nodes and 3.6 ms for the one with groups. Larger graphs are in [the comparison](ElkComparison.md#measurements).

## Check with VoiceOver

On macOS, tests read the live view through the accessibility tree that VoiceOver uses. They cover order, labels, connections, the actions "Select" and "Open", the selected state, frames after a change of size, and that constraints are left out. What keys, taps, drags and pinches do is tested without a window.

A person still has to hear and feel it, in about five minutes. Run `swift run graph-example` in `Demo` and turn VoiceOver on with Command-F5:

- [ ] Control-Option-Right Arrow goes through nodes, edges and groups, and each is read with its connections.
- [ ] Control-Option-Command-Space opens the actions. "Select" moves the outline, keeps the focus and is announced.
- [ ] After zooming and dragging, the focus ring sits on the element.
- [ ] In "Tidy tree", the Arabic, Japanese and German labels are pronounced and drawn completely.
- [ ] With VoiceOver off, arrow keys, `n`, `p` and Escape work, and Tab leaves the graph.
