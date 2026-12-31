# Changelog

## Unreleased

- New product `GraphGraphicsScene` with the trait `DiagramScene`: `DiagramScene(graph, style:)` turns a placed graph into the shared scene of Swift-DiagramKit, on every platform. Nodes, connections, groups and entries of the legend keep their IDs, so an app can select them, show a text at the pointer and offer a context menu. The other products and their drawings do not change.

## 0.5.0

- `GraphLine`: single edges can be dashed, dotted, thicker or colored, in SVG, PDF and SwiftUI. `MeasuredEdge`, `TreeItem` and `GraphScene.Edge` have the optional property `line`, and every layout keeps it.
- Seven layouts without Graphviz, on every platform: `TournamentBracketLayout`, `StructuredDataLayout` for JSON and YAML, `CauseEffectLayout` after Ishikawa, `ContainmentLayout` for boxes in boxes, `ProcessCycleLayout`, `OrganizationChartLayout` with assistants and second reporting lines, and `FamilyTreeLayout` with two parents for a child.
- `GraphvizGraphLayout` accepts capsules, diamonds and parallelograms, so flowcharts can have groups and decisions. Titles of groups move out of the way of lines.
- `GraphSymbol.trophy` marks a winner.
- Eight more layouts without Graphviz: `RingNetworkLayout`, `BipartiteNetworkLayout`, `BundledNetworkLayout`, `CausalLoopLayout`, `DecisionTreeLayout`, `FaultTreeLayout`, `BowTieLayout` and `TableGraphLayout` for entity-relationship diagrams and data lineage. `DecisionValues` and `FaultProbabilities` compute the numbers.
- `ForceNetworkLayout` draws groups as hulls instead of rejecting them. Networks without groups do not change.
- Nodes and groups can have a `color`, nodes a `caption` beside their outline, and scenes a legend with `withLegend(_:gap:)`. `GraphValueScale` turns values into sizes and line widths.
- `GraphNodeShape` has the new cases `circle`, `triangle`, `andGate` and `orGate`. `GraphEnd` marks the ends of a relation in crow's foot notation.
- `RankedNetworkLayout(line: .straight)` draws straight lines, as for neural networks.
- `GraphIssue` has the new cases `notACycle`, `crowdedMatch`, `assistantWithReports`, `invalidFamily`, `sameSide`, `invalidProbability` and `misplaced`, `GraphFeature` the case `captions` and `GraphElementID` the case `legend`. A `switch` over all cases needs them.
- [A matrix](https://github.com/ThorFuchs/Swift-Graph-Graphics/blob/0.5.0/Documentation/LayoutMatrix.md) lists what each new layout promises, its tests and its catalogue key.

Drawings without a `line` do not change, except for titles of groups that Graphviz ran a line through, and narrow groups that dot now makes wider for their title.

Known limits:

- PDFKit finds names with underscores only in parts. Arabic and joined emoji can't be found by searching the PDF of `GraphGraphicsPDF`. Both are drawn right.
- No person has checked the accessibility with VoiceOver yet.

[Profiles and limits](https://github.com/ThorFuchs/Swift-Graph-Graphics/blob/0.5.0/Documentation/Profiles.md). Depend on it with `from: "0.5.0"`. Before 1.0 a minor version may add cases to an enumeration, as this one does.

## 0.4.0

- `LabelLines` breaks long labels into lines, and `TidyTreeLayout.layout(_:fitting:_:)` turns a broad tree to the right when it would not fit. A long word breaks at the joint of a compound or between syllables.
- `GraphStyle` has `lineRadius` for rounded corners of connections, `groupBorderWidth` for groups, lanes and bands without a border, and `nodeDetail`, the color of quiet lines.
- `MeasuredNode.detailLines`: the last lines of a label are quiet, such as an owner or an address below a name.
- `RadialTreeLayout(connector: .curve)` draws one swing from a parent to each child instead of an arc between two rings.
- `GraphStyle.nodePattern` and `groupPattern` fill nodes and groups with a gradient or a pattern (`GraphFill`, `GraphTile`) in SVG, PDF and SwiftUI. The plain color stays where a word on the fill would be harder to read. `SVGExporter.idPrefix` keeps the ids of several drawings in one page apart.

Drawings that use none of this do not change. [Profiles and limits](https://github.com/ThorFuchs/Swift-Graph-Graphics/blob/0.4.0/Documentation/Profiles.md). Depend on it with `from: "0.4.0"`.

## 0.3.0

- `SwimlaneLayout`: a process whose steps stand in the lanes of the people who do them, on every platform. Lines have right angles, run around the steps and never lie on each other.
- `GraphNodeShape`: capsule, diamond and parallelogram for starts and ends, decisions and data, in SVG, PDF and SwiftUI and in the accessible description.
- Control flows need no Graphviz: every network layout and the process chain end their lines at the outline of a node. Tree layouts reject other shapes than boxes. A click counts only inside the outline.
- `GraphDrawing.Shape` has the new case `outline`, `GraphFeature` the case `nodeShapes` and `GraphIssue` the case `noLane`. A `switch` over all cases needs them.
- The trait `VectorKit` needs Swift-VectorKit 0.4. Chinese and Japanese labels keep their weight, and combined emoji are drawn instead of boxes.

Drawings with boxes do not change. [Profiles and limits](https://github.com/ThorFuchs/Swift-Graph-Graphics/blob/0.3.0/Documentation/Profiles.md). Depend on it with `from: "0.3.0"`. Before 1.0 a minor version may add cases to an enumeration, as this one does.

## 0.2.0

- Eight profiles without Graphviz, on every platform: `CircularNetworkLayout`, `ForceNetworkLayout`, `ClusteredNetworkLayout`, `RadialNetworkLayout`, `RankedNetworkLayout`, `ProcessChainLayout` and `WorkBreakdownLayout`, and network topologies with device icons.
- `GraphSymbol`: an icon before the label of a node, in every output and in the accessible description.
- `GraphStyle.nodeBorderWidth`: nodes with their own border width, or none. A selected node always has a border.
- `GraphIssue` has the new cases `unreachable`, `invalidRank` and `notAChain`. A `switch` over all cases needs them.

Existing drawings do not change. [Profiles and limits](https://github.com/ThorFuchs/Swift-Graph-Graphics/blob/0.2.0/Documentation/Profiles.md). Before 1.0 a minor version may change the API, so depend on it with `.upToNextMinor(from: "0.2.0")`.

## 0.1.0

The first version. It needs Swift 6.4, macOS 15 or iOS 18; the core also runs on Linux.

- `GraphGraphicsCore`: checked graphs and trees, the layouts `IndentedTreeLayout`, `TidyTreeLayout`, `RadialTreeLayout` and `MindMapLayout`, SVG export, hit testing and keyboard navigation, without dependencies.
- `GraphGraphicsPDF`: text measurement with Core Text, PDF and bitmaps.
- `GraphGraphicsSwiftUI`: `GraphSceneView` and the interactive `GraphBrowser` with accessibility.
- `GraphGraphicsGraphviz`: automatic layout of graphs with Swift-GraphViz 0.3, behind the trait `Graphviz`.
- `GraphGraphicsVectorKit`: PDF and PNG from the exported SVG, behind the trait `VectorKit`.

Known limits:

- Through the trait `VectorKit`, Chinese and Japanese labels get a very thin face, and combined emoji can become boxes. `GraphGraphicsPDF` doesn't have this problem.
- No person has checked the accessibility with VoiceOver yet.

[Profiles and limits](https://github.com/ThorFuchs/Swift-Graph-Graphics/blob/0.1.0/Documentation/Profiles.md). Before 1.0 a minor version may change the API, so depend on it with `.upToNextMinor(from: "0.1.0")`.
