# Native graph and tree rendering

Keep semantic input and measured text separate from placement. Providers return one scene that native views and vector exporters can reuse. A graph may contain cycles, parallel edges, groups and isolated vertices. A tree has one root and an explicit sibling order. Preserve this distinction in validation and error reporting.

## Work packages

| Issue | Deliverable | State |
| --- | --- | --- |
| [GG01](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/1) | Measured input, prepared scene, stable IDs and diagnostics | Implemented |
| [GG02](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/2) | Ordered tidy trees with measured contour separation | Implemented |
| [GG03](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/3) | Radial trees and two-sided mind maps | Implemented |
| [GG04](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/4) | SwiftUI interaction, accessibility, PDF and SVG | Implemented; the [VoiceOver check](Profiles.md#check-with-voiceover) needs a person |
| [GG05](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/5) | Graphviz as the first automatic provider | Implemented as a [separate package](../Integrations/Graphviz) |
| [GG06](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/6) | ElkSwift experiment and comparison | Done, [recommendation: defer](ElkComparison.md) |
| [GG07](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/7) | Examples, support matrix and evidence | [Documented](Profiles.md); the clean consumer waits for a binary release |

What remains after a Swift-GraphViz release with layout geometry:

1. Move the target `GraphGraphicsGraphviz` into the root package, behind a trait, with a version requirement instead of the sibling path.
2. Build an empty package that depends on both releases, without any `Artifacts/` folder.
3. Let Swift Diagram Engine adopt the profiles in its own pull request.

## Geometry contract

- Core owns semantic IDs, ordering and diagnostics. Pass measured sizes to providers and immutable scenes to drawing code. Preserve node, port and group endpoints plus edge identity. A path may contain several disjoint sections with line or cubic segments. Carry marker tips and label anchors separately.
- Positive y points down. External coordinate conversion happens once at the provider boundary. The Swift Graphviz wrapper owns the conversion of its own output. Prepared polylines are already in points. A change to color or selection reuses geometry. Changes to font metrics invalidate it.
- Treat layout as bounded work away from the main actor. Include provider, version, options, constraints, measured sizes and seed in layout keys. Cancel obsolete requests and check freshness before presenting. Unsupported capabilities require a diagnostic.
- Keep provider-specific imports in optional integrations. Prove an Apple build with a sibling wrapper checkout first. Keep the portable package independently resolvable. Do not copy upstream sources into the core.
- Specialized band layouts, circle packing, full UML notation and source-language parsers have separate requirements. Placing boxes alone does not deliver those features.

## Shared example

[Input](../Examples/control-flow.json) and [equivalent DOT](../Examples/control-flow.dot) define five 144 × 36 point boxes, one isolated vertex and six directed edges. The parallel pair e2/e3, return e4 and loop e5 must survive. Text stays in the semantic input. DOT uses empty two-inch boxes to avoid remeasuring text. Compare preserved IDs and geometry invariants across engines. Exact coordinates may differ.

See [Codex.md](Codex.md) for execution order, test commands and handoff.
