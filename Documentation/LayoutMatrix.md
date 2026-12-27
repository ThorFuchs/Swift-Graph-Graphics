# Matrix of the layouts since 0.4.0

What each of the fifteen new layouts promises, where that is tested, and which contract of [Swift-Diagram-Catalog](https://github.com/ThorFuchs/Swift-Diagram-Catalog) it can draw. The package reads neither the catalogue nor any source text: the caller measures nodes and edges and maps its data to the input type. All of them are in `GraphGraphicsCore`, need no trait and run on every platform. [Profiles and limits](Profiles.md) has the inputs in detail.

## Layouts, examples and expected geometry

| Layout and example | What must hold | Tests |
| --- | --- | --- |
| `TournamentBracketLayout` · [tournament-bracket](../Examples/tournament-bracket.json) | A round is a column and its matches keep their order. The thick line starts at the row of the winner. | `TournamentTests` |
| `StructuredDataLayout` · [structured-data](../Examples/structured-data.json) | Each part is a row of the card of its parent. A line leads from the row to the card with its content. | `StructuredDataTests` |
| `CauseEffectLayout` · [cause-effect](../Examples/cause-effect.json) | Groups of causes alternate above and below the spine. No box lies on another box or on a line. | `CauseEffectTests` |
| `ContainmentLayout` · [containment](../Examples/containment.json) | Every box lies inside of its parent and beside its siblings. | `ContainmentTests` |
| `ProcessCycleLayout` · [process-cycle](../Examples/process-cycle.json) | Steps have equal angles on a circle, arcs join them in order, in both directions. | `ProcessCycleTests` |
| `OrganizationChartLayout` · [organization-chart](../Examples/organization-chart.json) | Assistants stand between a manager and the team. Second lines go around boxes. | `OrganizationChartTests` |
| `FamilyTreeLayout` · [family-tree](../Examples/family-tree.json) | Two parents stand at one height above all their children, and the children hang from the mark between them. | `FamilyTreeTests` |
| `RingNetworkLayout` · [ring-network](../Examples/ring-network.json) | A node stands on its ring. The title of a ring lies inside of it, free of nodes and names. | `ValueNetworkTests` |
| `BipartiteNetworkLayout` · [bipartite-network](../Examples/bipartite-network.json) | Two columns, and edges only between them. | `ValueNetworkTests` |
| `BundledNetworkLayout` · [bundled-network](../Examples/bundled-network.json) | Nodes stand group by group on a circle, lines stay inside of it. | `BundledNetworkTests` |
| `CausalLoopLayout` · [causal-loop](../Examples/causal-loop.json) | A sign stands at the arrowhead of its link and no line runs through it. `CausalGraph.kind(of:)` agrees with the mark of each loop. | `CausalLoopTests` |
| `DecisionTreeLayout` · [decision-tree](../Examples/decision-tree.json) | Outlines follow the kind. The captions show the expected values, 58 and 42 in the example, and the thick lines the best branches. | `DecisionTreeTests` |
| `FaultTreeLayout` · [fault-tree](../Examples/fault-tree.json) | A gate stands between an event and its causes. The probabilities follow the gates. | `FaultTreeTests` |
| `BowTieLayout` · [bow-tie](../Examples/bow-tie.json) | A path is one row: threat, barriers, event, or event, barriers, consequence. | `BowTieTests` |
| `TableGraphLayout` · [entity-relationship](../Examples/entity-relationship.json), [data-lineage](../Examples/data-lineage.json) | A line ends at the row that it names and crosses no table. Several links between the same rows stand side by side, inside of the row. | `TableGraphTests` |

`QualificationTests` checks all sixteen examples for what they have in common:

- The same input gives the same scene, and a stored scene is read back unchanged.
- German, Japanese, Arabic, Greek, emoji and markup characters change neither an ID nor a coordinate, and stand in the SVG as they were given.
- Every node, caption, label, line and group can be clicked. The keyboard reaches each of them once, forward and backward, and the arrow keys lead away from every node.
- Every text lies on the page, and no title of a group lies on a node.
- Wrong input throws a `GraphIssue` with the element.

Elements that a layout adds have IDs made from the input, such as `gate/power`, `next/Q1`, `content/author` or `child/Paul`. New elements elsewhere don't change them.

| Graphs | Parallel edges | Loops |
| --- | --- | --- |
| `RingNetworkLayout`, `TableGraphLayout` | side by side | drawn |
| `BipartiteNetworkLayout` | side by side | `sameSide` |
| `BundledNetworkLayout` | side by side where they start and end, together in the bundle | `unsupported(.selfLoops, …)` |
| `CausalLoopLayout` | side by side | `unsupported(.selfLoops, …)` |
| `ProcessCycleLayout` | `unsupported(.parallelEdges, …)` | `unsupported(.selfLoops, …)` |

## Catalogue

State of the catalogue on 2026-12-26: release 1.5.0, and `main` at e74cd78.

| Example | Key | Contract | Not covered, or left to the adapter |
| --- | --- | --- | --- |
| tournament-bracket | `trees/tournament/tournament-bracket` | in 1.5.0 | A side that isn't known yet needs a placeholder node. |
| structured-data | `trees/structured-data-tree/structured-data-inspection` | in 1.5.0 | The adapter writes key and value into one label. |
| cause-effect | `trees/cause-effect/ishikawa-cause-effect` | in 1.5.0 | none |
| containment | `trees/containment-layout/packed-containment` | in 1.5.0 | The size of a box is no value. `weighted-packed-containment` is another type and isn't covered. |
| process-cycle | `graphs/workflow/process-cycle` | in 1.5.0 | none |
| organization-chart | `trees/tree/organization-chart` | in 1.5.0 | The contract allows several heads, pictures and names of levels. The layout takes one head and has neither. The contract has no second lines. |
| entity-relationship | `graphs/entity-relationship/entity-relationship` | in 1.5.0 | Relationships name entities, so they end at a table, not at a row. The Chen notation isn't covered. |
| family-tree | `trees/tree/family-tree` | new, not released | The adapter makes a `Family` for each pair of parents and gives it a mark. A child has one family of origin. |
| ring-network | `graphs/network/ring-network` | new, not released | The adapter sorts nodes into rings with the limits of the contract. |
| bipartite-network | `graphs/network/bipartite-network` | new, not released | The same name on both sides needs two IDs. |
| bundled-network | `graphs/network/bundled-network` | new, not released | none |
| causal-loop | `graphs/network/causal-loop` | new, not released | The adapter writes the sign and the mark of a loop. |
| decision-tree | `trees/tree/decision-tree` | new, not released | `DecisionValues` has the option `best` as `lowest:`. The adapter writes the values into captions. |
| fault-tree | `trees/cause-effect/fault-tree` | new, not released | The adapter writes the probabilities. |
| bow-tie | `trees/cause-effect/bow-tie` | new, not released | A barrier on two paths needs two IDs. |
| data-lineage | `graphs/workflow/data-lineage` | new, not released | none |

The catalogue also has the new keys `graphs/network/valued-network`, `concept-map` and `neural-network`. They need no new layout: `ForceNetworkLayout` and `RankedNetworkLayout(line: .straight)` draw them.

## With and without Graphviz

| Need | Without the trait | With the trait `Graphviz`, macOS and iOS |
| --- | --- | --- |
| Given coordinates, with groups, ports, loops and constraints | `GraphScene`, no solver runs | same |
| Groups that lie apart | `ClusteredNetworkLayout` | also dot and fdp |
| Ports | every layout of a `MeasuredGraph` throws `unsupported(.ports, …)` with the edge | all engines |
| Constraints | every layout of a `MeasuredGraph` throws `unsupported(.constraints, …)` with the edge | dot |

- Without the trait, the module `GraphGraphicsGraphviz` is empty. Using `GraphvizGraphLayout` is then an error of the compiler, not a drawing by another layout.
- Both ways return the IDs, ends, groups and labels of the input. `nativeAndGraphvizScenesHaveTheSameIdentities` compares them, and draws a stored scene of Graphviz without Graphviz.
- An edge between a group and its own content gets no route from Graphviz. The smallest case is one node `a` in a group `g` and an edge from `a` to `g`. It stays in the scene with the diagnostic `missingRoute`.

## Outputs

`RenderingTests` draws every example as bitmap, PDF and SwiftUI view and compares the ink of every single label, name, legend entry and line. With the trait `VectorKit` the same comparison goes through the SVG and a second engine. `comparisonNoticesEveryMissingPart` shows that the comparison fails for each part that is left out. `Scripts/check-consumer.sh` places all examples in an empty package that depends on the committed revision, and on macOS with the trait `Graphviz` also draws them in PDF and SwiftUI.

Two limits of searching in a PDF, both of them outside of the drawing:

- PDFKit returns most underscores apart from their words, so it doesn't find a name such as `customer_no` as a whole. This is the same for the PDF of GraphGraphicsPDF and the one that Swift-VectorKit makes from the SVG. The files are right: Poppler reads the names of `data-lineage` in one piece from both.
- Arabic and joined emoji can't be found in the PDF of GraphGraphicsPDF, which Core Graphics writes. In the PDF of Swift-VectorKit they can.

VoiceOver has two states, and they aren't the same:

- **Data, automatic.** `examplesAreReadCompletely` reads the live view of all examples through the accessibility tree of macOS and compares names, values and order.
- **Listening, by a person.** Not done for any layout. The [list](Profiles.md#check-with-voiceover) says what to try.

## For consumers

Before 1.0, `from: "0.4.0"` also takes the next minor versions. A `switch` over all cases of these enumerations needs the new ones, or a `default`:

| Enumeration | New cases |
| --- | --- |
| `GraphIssue` | `notACycle`, `crowdedMatch`, `assistantWithReports`, `invalidFamily`, `sameSide`, `invalidProbability`, `misplaced` |
| `GraphFeature` | `captions` |
| `GraphNodeShape` | `circle`, `triangle`, `andGate`, `orGate` |
| `GraphElementID` | `legend` |
| `GraphSymbol` | `trophy` |

Some initializers have new parameters with defaults. Calls compile as before. A reference to the initializer itself, such as `GraphScene.Node.init(_:origin:)`, needs a closure.
