# Supported profiles

Thirty-five profiles are ready for use. Each one is chosen explicitly; no provider replaces another. The [matrix of the layouts since 0.4.0](LayoutMatrix.md) lists what each new one promises, its tests and its catalogue key.

| Profile | Input and its checks | Placement | Routing | Example |
| --- | --- | --- | --- | --- |
| `prepared-directed-network` | `GraphScene`: IDs, references, finite geometry, limits | by the caller | by the caller | [JSON](../Examples/prepared-directed-network.json), [image](images/prepared-directed-network.svg) |
| `indented-tree` | `[TreeItem]`: one root, one parent, no cycle | `IndentedTreeLayout` | right angles | [JSON](../Examples/tree.json), [image](images/indented-tree.svg) |
| `tidy-tree` | same | `TidyTreeLayout`, four directions, aligned or compact levels | curves or right angles | same, [image](images/tidy-tree.svg), [compact](images/tidy-tree-compact.svg) |
| `radial-node-tree` | same | `RadialTreeLayout` | radial | same, [image](images/radial-node-tree.svg) |
| `mindmap` | same, plus a side for each branch | `MindMapLayout`, aligned or compact levels | curves or right angles | same, [image](images/mindmap.svg) |
| `work-breakdown` | same | `WorkBreakdownLayout`, one column for each main part | right angles | [JSON](../Examples/work-breakdown.json), [image](images/work-breakdown.svg) |
| `cause-effect` | same, the root is the effect | `CauseEffectLayout`, a slanted bone for each group of causes | straight | [JSON](../Examples/cause-effect.json), [image](images/cause-effect.svg) |
| `containment` | `[TreeItem]`, several roots allowed | `ContainmentLayout`, boxes in boxes in rows | no lines | [JSON](../Examples/containment.json), [image](images/containment.svg) |
| `structured-data` | `[DataPart]`: one record, one parent, no cycle | `StructuredDataLayout`, a card for each object or list | curves | [JSON](../Examples/structured-data.json), [image](images/structured-data.svg) |
| `tournament-bracket` | `[TournamentMatch]`: one final, at most two matches lead to the same one | `TournamentBracketLayout`, a column for each round | right angles | [JSON](../Examples/tournament-bracket.json), [image](images/tournament-bracket.svg) |
| `organization-chart` | `OrganizationChart`: one head, assistants without reports | `OrganizationChartLayout`, teams side by side or stacked | right angles, second lines around boxes | [JSON](../Examples/organization-chart.json), [image](images/organization-chart.svg), [stacked](images/organization-chart-stacked.svg) |
| `family-tree` | `FamilyTree`: one or two partners in a family, one family of origin, no cycle | `FamilyTreeLayout`, a row for each generation | right angles | [JSON](../Examples/family-tree.json), [image](images/family-tree.svg) |
| `decision-tree` | `[DecisionPoint]`: one first decision, probabilities after a chance add up to 1, results have no branches | `DecisionTreeLayout`, grows to the right | slanted, then level under the text | [JSON](../Examples/decision-tree.json), [image](images/decision-tree.svg) |
| `fault-tree` | `[FaultEvent]`: one top event, a gate for each event with causes | `FaultTreeLayout`, a gate below each event | right angles | [JSON](../Examples/fault-tree.json), [image](images/fault-tree.svg) |
| `bow-tie` | `BowTie`: threats, one event, consequences, barriers on each path | `BowTieLayout`, a row for each path | level, bent beside the event | [JSON](../Examples/bow-tie.json), [image](images/bow-tie.svg) |
| `entity-relationship` | `TableGraph`: tables with rows, links between rows or tables | `TableGraphLayout`, columns from the links or from the caller | curves between the tables | [JSON](../Examples/entity-relationship.json), [image](images/entity-relationship.svg) |
| `data-lineage` | same, with arrows | same | same | [JSON](../Examples/data-lineage.json), [image](images/data-lineage.svg) |
| `circular-network` | `MeasuredGraph` | `CircularNetworkLayout`, input order on a circle | around boxes | [JSON](../Examples/circular-network.json), [image](images/circular-network.svg) |
| `force-network` | `MeasuredGraph` | `ForceNetworkLayout`, distance follows the edges | around boxes | [JSON](../Examples/force-network.json), [image](images/force-network.svg) |
| `clustered-network` | `MeasuredGraph` with groups | `ClusteredNetworkLayout` | around boxes | [JSON](../Examples/clustered-network.json), [image](images/clustered-network.svg) |
| `network-topology` | same, with a `symbol` for each device | `ClusteredNetworkLayout` | around boxes | [JSON](../Examples/network-topology.json), [image](images/network-topology.svg) |
| `radial-network` | `RootedGraph`: every node reaches the root | `RadialNetworkLayout`, a ring for each distance | around boxes | [JSON](../Examples/radial-network.json), [image](images/radial-network.svg) |
| `rank-constrained-network` | `RankedGraph`: every node on one rank | `RankedNetworkLayout`, four directions | between the nodes of each rank | [JSON](../Examples/rank-constrained-network.json), [image](images/rank-constrained-network.svg) |
| `shaped-control-flow` | same, with a `shape` for each step | same | same | [JSON](../Examples/shaped-control-flow.json), [image](images/shaped-control-flow.svg) |
| `valued-network` | `MeasuredGraph`, with values as size, color and line width | `ForceNetworkLayout`, groups as hulls | around nodes | [JSON](../Examples/valued-network.json), [image](images/valued-network.svg) |
| `concept-map` | `MeasuredGraph` with words on the edges | `ForceNetworkLayout` | around boxes | [JSON](../Examples/concept-map.json), [image](images/concept-map.svg) |
| `ring-network` | `RingNetwork`: every node on one ring | `RingNetworkLayout`, the most important nodes in the middle | around nodes | [JSON](../Examples/ring-network.json), [image](images/ring-network.svg) |
| `bipartite-network` | `BipartiteGraph`: every node in one column, no edge inside a column | `BipartiteNetworkLayout`, order with few crossings or as given | curves | [JSON](../Examples/bipartite-network.json), [image](images/bipartite-network.svg) |
| `neural-network` | `RankedGraph`: every node on one rank | `RankedNetworkLayout(line: .straight)` | straight | [JSON](../Examples/neural-network.json), [image](images/neural-network.svg) |
| `bundled-network` | `MeasuredGraph` with groups, also nested | `BundledNetworkLayout`, groups along a circle | bundles along the groups | [JSON](../Examples/bundled-network.json), [image](images/bundled-network.svg) |
| `causal-loop` | `CausalGraph`: links with a direction of effect, loops along links | `CausalLoopLayout` | arcs around the middle of a loop | [JSON](../Examples/causal-loop.json), [image](images/causal-loop.svg) |
| `process-chain` | `MeasuredGraph`: one start, no branch, no cycle | `ProcessChainLayout`, in one line or in rows | straight | [JSON](../Examples/process-chain.json), [image](images/process-chain.svg) |
| `process-cycle` | `MeasuredGraph`: one circle through all nodes | `ProcessCycleLayout`, equal angles, both directions | arcs | [JSON](../Examples/process-cycle.json), [image](images/process-cycle.svg) |
| `swimlane-process` | `MeasuredGraph`: every node in a group, no groups in groups | `SwimlaneLayout`, a lane for each group, four directions | right angles around the steps | [JSON](../Examples/swimlane.json), [image](images/swimlane.svg) |
| `control-flow` | `MeasuredGraph`: IDs, references, ports, groups | `GraphvizGraphLayout(.dot)` with the trait `Graphviz` | Graphviz splines | [plain](../Examples/control-flow.json), [image](images/control-flow.svg); [groups, ports, labels](../Examples/grouped-control-flow.json), [image](images/control-flow-groups.svg); [groups and shapes](../Examples/grouped-flowchart.json), [image](images/grouped-flowchart.svg) |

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

## Charts from trees and families

- `CauseEffectLayout` (Ishikawa, fishbone) puts the groups of causes in turn above and below the spine. Reasons of a cause stand to its left, at any depth.
- `ContainmentLayout` turns every node with children into a group. The size of a box follows from its content and is no value. `aspect` is the shape the rows aim for.
- `StructuredDataLayout` draws JSON, YAML and similar records. It reads no source text: the caller makes a `DataPart` with a label such as `year: 2021` for each field. A card has the ID of its object or list.
- `TournamentBracketLayout` leads the thick line of a decided match from the row of the winner. Mark the winner with `GraphSymbol.trophy`, which is also announced. A side that isn't known yet is a node with a placeholder. There is no loser bracket.
- `StructuredDataLayout` and `TournamentBracketLayout` give all rows of a card the width of the widest one. Set `GraphStyle.nodeAlignment` to `leading` for them.
- `OrganizationChartLayout` puts assistants beside the line below their manager. With `stacksTeams`, a team in which nobody has reports becomes a list. Second reporting lines are dashed, bow around boxes and may cross other lines.
- `FamilyTreeLayout` allows two parents, several partners, ancestors on both sides and partners from different generations. The mark between two partners is a node of its own, for example with the year. People in one row are of one generation, not of one age. The order of siblings changes only to save crossings. At most 1,000 people and families.
- `DecisionTreeLayout` draws squares for decisions, circles for chances and triangles for results. `DecisionValues` computes the expected values and the best branches first, for gains or for costs; the caller writes them into captions and gives the best branches a thick line. A tie goes to the first branch.
- `FaultTreeLayout` has AND and OR gates and no others. `FaultProbabilities` assumes that causes don't depend on each other. An event that stands in the tree twice breaks that assumption, so the result is only an estimate then.
- `BowTieLayout` has one event. Barriers stand on the path that they protect, and a barrier for two paths is drawn twice.

## Tables with rows

`TableGraphLayout` draws entity-relationship diagrams and data lineage. It reads no SQL and no database: the caller measures one node for each row.

- `GraphEnd` marks the ends of a relation in crow's foot notation: one, many, zero or one, one or more, zero or more. Assistive technologies announce it.
- Without `columns`, the links decide the column of a table. Lines run between the tables of a column, not through them.
- Set `GraphStyle.nodeAlignment` to `leading`, so that the names of rows start at one line.

## Lines

`GraphLine` on `MeasuredEdge`, `TreeItem` and `GraphScene.Edge` makes a line dashed, dotted, thicker or colored, in SVG, PDF and SwiftUI ([JSON](../Examples/line-styles.json), [image](images/line-styles.svg)). Every layout keeps it and none depends on it. The width is a multiple of `GraphStyle.lineWidth`, up to 10, and arrowheads grow with thick lines. A color is used in light and dark drawings alike, so choose one that shows on both. Assistive technologies don't announce the line; say in the label of the edge or in the caption what it stands for.

## Values, colors and legends

- `GraphValueScale.side` turns a value into the side of a circle, so that the area is proportional to the value. `GraphValueScale.width` does the same for the width of a line.
- `MeasuredNode.color` and `MeasuredGroup.color` replace the color of the style, in light and dark drawings alike. A label inside a colored node becomes black or white, whichever is easier to read.
- `MeasuredNode.caption` stands beside or below the outline, for circles that are too small for a name. The force and ring networks, decision trees and fault trees make room for it. The other layouts throw `GraphIssue.unsupported(.captions, …)`.
- `GraphScene.withLegend(_:)` adds a legend below a finished scene. Assistive technologies announce the entry with every node and line of the same color or line. If two entries look the same, the first one counts.

## Networks

These layouts are part of `GraphGraphicsCore`. They need no Graphviz and run on every platform.

- They have no random numbers. Equal input gives an equal drawing.
- Boxes never overlap. A line that has a box in its way bows around it. If no bow is free, the edge stays and is reported as `approximated`.
- Parallel edges, both directions between two nodes and loops have lines of their own. Labels stand beside their line, away from boxes.
- `ForceNetworkLayout` and `ClusteredNetworkLayout` use stress majorization ([Gansner, Koren and North 2004](https://doi.org/10.1007/978-3-540-31843-9_25)). Position on the page means nothing beyond "a short way apart".
- `ClusteredNetworkLayout` places every group for itself, so a node stands where its own group needs it. Edges may end at a group.
- `ForceNetworkLayout` draws groups as hulls that hold their nodes. Hulls may overlap, and a node of another group inside of one is reported as `approximated`. Edges can't end at a hull. Take `ClusteredNetworkLayout` where groups must be apart.
- `RingNetworkLayout` gives the ring a meaning, not the angle. The caller sorts the nodes into rings.
- `BundledNetworkLayout` bundles edges after [Holten 2006](https://doi.org/10.1109/TVCG.2006.147). It shows where many relations run. One line can't always be followed inside a bundle, so select or color it.
- `CausalLoopLayout` doesn't search for loops. The caller names them, and `CausalGraph.kind(of:)` says whether one reinforces or balances.
- `RankedNetworkLayout` never guesses a rank. It changes the order inside a rank to save crossings, or keeps it with `order: .input`. Only this layout, the process chain and the swimlanes use the direction of the graph.
- `RadialNetworkLayout` counts edges without their direction. A node that can't reach the root is an error.
- Ports and constraints are rejected. Use dot for them.
- A network has at most 1,000 nodes, because the work grows with the square of their number. The process chain and the work breakdown take 5,000. The force layout takes 0.1 s for 200 nodes and 3 s for 1,000, measured like the [placement times](#placement-times). A ranked network with many edges across many ranks can reach its limit of 20,000 passing places earlier; both throw `GraphIssue.tooLarge`.

`GraphSymbol` puts a small icon before the label of a node: cloud, router, switch, firewall, access point, load balancer, server, database, storage, computer, phone or printer, and a trophy for a winner. `GraphText.node(…, symbol:)` makes room for it. VoiceOver reads the kind of device, with names from `GraphVocabulary`.

`SwimlaneLayout` puts every step after the steps before it and in the lane of its group. The lanes follow the order of the input.

- Lines have right angles, cross no step and never lie on each other. Parallel lines keep a distance, and lines that go straight ahead are placed first.
- Ways back, loops and parallel edges are allowed. A label stands beside the start of its line, because that is where a decision is read.
- Ways are chosen one after the other, by bends, crossings and length. That is no minimum for the whole drawing.

`GraphNodeShape` gives a step the usual outline of a flowchart: box, capsule (start or end), diamond (decision) or parallelogram (data). Circle and triangle serve networks and decision trees, the AND and OR gates fault trees. `GraphNodeShape.size(for:height:padding:)` and `GraphText.node(…, shape:)` give the size that a label needs. Lines end at the outline in every layout of this section. `GraphvizGraphLayout`, `FamilyTreeLayout`, `DecisionTreeLayout`, `FaultTreeLayout` and `BowTieLayout` do the same. The other tree layouts throw `GraphIssue.unsupported(.nodeShapes, …)`, because their lines would end beside it.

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
- circo can place a loop over a neighboring edge. Where dot leads an edge through the title of a group, the title moves to the side; it stays if there is no free place. Going down or up, groups with edges from outside are wide enough for that in most cases.
- Graphviz only places and routes. Groups, outlines, lines and text are drawn by this package. dot knows the diamond itself; for the other shapes the line goes on from the box to the outline.
- Graphviz never sees text. Labels in any language keep the size the caller measured.
- A layout is at most 100,000 points per side, because Graphviz writes coordinates with five digits. dot places a flowchart with 5,000 nodes in about half a second; fdp and twopi took about 8 seconds for 500.
- A running layout can't be stopped, and other Graphviz calls wait for it.

## Not supported

Matrix, icicle and sunburst charts, circle packing, treemaps, Sankey diagrams, state machines, BPMN, sequence diagrams, complete UML notation, and parsing of DOT, Mermaid or PlantUML. Boxes and arrows alone don't make these. [ElkSwift](ElkComparison.md) was compared and isn't used.

## Use in Swift Diagram Engine

1. Measure all text with `GraphText`, with the font that will draw it, off the main actor.
2. Build `[TreeItem]` or `MeasuredGraph` and choose the provider by profile. Show the error if it throws, don't try another provider.
3. Keep one `GraphLayoutSession` per view. It runs layouts in the background, reuses results by content and provider, and returns `nil` for a request that was overtaken.
4. Show `GraphScene.diagnostics`. A missing route is part of the result.
5. For static output, no view is needed: `SVGExporter(style:).svg(scene)` on every platform, `GraphRenderer(scene, style:).pdf()` on Apple platforms.
6. Take colors from Swift-Styles with `GraphStyle(tokens:)`. A new color never needs a new layout. A profile with node boxes, such as `diagram-rounded-v1`, sets `cornerRadius`, `nodeBorderWidth` and `nodeFill` from `DiagramShape.node`.

Trees, networks, prepared scenes and all exports need no dependency. Control flow needs the product `GraphGraphicsGraphviz` and the trait `Graphviz`. Depend on it with `from: "0.5.0"`; the API can change with a minor version before 1.0.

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
- [ ] In "Decision tree", nodes are read with their kind and value, and lines with their branch.
- [ ] In "Entity relationship", a relation is read with both rows and "one" or "zero or many".
- [ ] In "Family tree", both parents are read as connected to the mark between them, and the mark to the children.
- [ ] With VoiceOver off, arrow keys, `n`, `p` and Escape work, and Tab leaves the graph.
