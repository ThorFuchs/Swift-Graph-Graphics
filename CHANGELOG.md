# Changelog

## Unreleased

- `GraphNodeShape`: control flows on every platform, without Graphviz. A node is a box, a start or end with round ends, a decision (rhombus) or data (parallelogram). Lines end at the outline, a click counts only inside it, and the role is announced. `GraphText.node(…, shape:)` and `GraphNodeShape.size(fitting:_:)` give a size that fits the label. All network layouts and the process chain take shapes; tree layouts and Graphviz reject them.
- `GraphDrawing.Shape` has the new case `outline`, and `GraphFeature` has `nodeShapes`. A `switch` over all cases needs them. Drawings with boxes do not change.
- The trait `VectorKit` needs Swift-VectorKit 0.4. Chinese and Japanese labels keep their weight, and combined emoji are drawn instead of boxes.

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
