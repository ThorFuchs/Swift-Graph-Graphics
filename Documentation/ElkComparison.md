# ElkSwift compared with Graphviz dot

**Recommendation: defer.** ElkSwift draws clear orthogonal routes and handles nested groups and edge labels, but revision `32f8042` ignores ports, ends the process on graphs with groups and ports, can't be cancelled, and takes three to five times as long as dot. Graphviz stays the only automatic graph provider. ElkSwift isn't a dependency of any product; the experiment lives in [Experiments/ElkComparison](../Experiments/ElkComparison).

Look again when a release reads `portConstraints` and the crash is fixed. The test `portsAreStillIgnored` then fails, and `elk-comparison robust` shows whether the crash is gone.

| | dot | ElkSwift |
| --- | --- | --- |
| 25 nodes with groups | ![dot](images/groups-25-dot.svg) | ![ElkSwift](images/groups-25-elk.svg) |

## What was compared

| | Graphviz | ElkSwift |
| --- | --- | --- |
| Version | graphviz-pure 1.2.0 through Swift-GraphViz (branch of the linked pull request) | [lukilabs/elk-swift](https://github.com/lukilabs/elk-swift) `32f8042e3509a4819f00ff9cd46e829ec2b26da0`, its tag 1.0.2 |
| License | EPL-2.0 | EPL-2.0 |
| Platforms | macOS 15, iOS 18 in this portfolio | macOS 12, iOS 15, Mac Catalyst 15, visionOS 1 |
| Form | Prebuilt Rust XCFramework, 8 engines | Swift source, 56,509 lines, layered layout only |
| Machine code | bridge, see its release notes | 2.9 MB (`text` of the x86_64 release object) |
| Build | download | 125 s clean release build on 4 cores |

Both providers get the same measured graphs, with 24 points between nodes and 36 between layers. dot draws splines, ElkSwift orthogonal polylines. The graphs are generated and repeatable: about 1.4 edges per node, with ways back, parallel edges and loops. "Groups" adds two levels of groups and labels on every third edge.

## Does it work?

Twenty random graphs per line, each in its own process. "Defects" means that a route is missing or ends more than 2 points away from its node, group or port, or that nodes overlap.

| 20 graphs with 25 nodes | dot | elk |
| --- | --- | --- |
| nodes and edges | 20 ok | 20 ok |
| + loops | 20 ok | 20 ok |
| + ports | 20 ok | 20 defects |
| + edge labels | 20 ok | 20 ok |
| + groups | 20 ok | 20 ok |
| + nested groups | 20 ok | 20 ok |
| + groups and group endpoints | 20 ok | 20 ok |
| + groups and ports | 20 ok | 20 crash, signal 4 |
| + groups and edge labels | 20 ok | 20 ok |
| everything | 20 ok | 16 crash, signal 4, 4 defects |

- **Ports:** ElkSwift stores the documented option `elk.portConstraints` as text and never interprets it; the enumeration it needs isn't public. Ports are moved to other places on the border.
- **Crash:** with groups and ports together, crossing minimization reads outside of an array (`BinaryIndexedTree.rank` or `add`, called from `CrossingsCounter`). All four port constraint values crash the same way. Swift can't catch this, so the provider rejects every graph with ports.

## Measurements

| Graph | Nodes | Layout | Median ms | p95 ms | Peak MB | Missing routes / loose ends | Node overlaps | Edges through nodes | Label overlaps | Crossings | Turns per edge | Length per edge | Size | Moved after edit, median / max | Repeatable |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| flow | 25 | dot | 4.3 | 4.7 | 4.7 | 0 / 0 | 0 | 0 | 0 | 1 | 0.10 | 65 | 858 × 728 | 0 / 247 | yes |
| flow | 25 | elk | 13.7 | 14.0 | 1.0 | 0 / 0 | 0 | 0 | 0 | 3 | 1.09 | 124 | 909 × 728 | 0 / 138 | yes |
| flow | 100 | dot | 19.0 | 19.4 | 5.0 | 0 / 0 | 0 | 0 | 0 | 9 | 0.14 | 81 | 1471 × 2236 | 22 / 238 | yes |
| flow | 100 | elk | 75.0 | 76.7 | 2.4 | 0 / 0 | 0 | 0 | 0 | 17 | 1.26 | 211 | 1774 × 2555 | 266 / 1673 | yes |
| flow | 500 | dot | 98.0 | 101.2 | 10.2 | 0 / 0 | 0 | 0 | 0 | 100 | 0.15 | 94 | 1974 × 11396 | 194 / 843 | yes |
| flow | 500 | elk | 380.0 | 447.9 | 9.2 | 0 / 0 | 0 | 0 | 0 | 176 | 1.21 | 211 | 2702 × 11328 | 753 / 2826 | not across processes |
| groups | 25 | dot | 10.1 | 10.2 | 4.2 | 0 / 0 | 0 | 0 | 0 | 18 | 0.56 | 261 | 1137 × 1099 | 0 / 158 | yes |
| groups | 25 | elk | 33.8 | 36.0 | 2.2 | 0 / 0 | 0 | 0 | 0 | 71 | 4.86 | 819 | 868 × 1884 | 0 / 0 | yes |
| groups | 100 | dot | 36.3 | 40.6 | 6.2 | 0 / 0 | 0 | 0 | 0 | 79 | 0.55 | 319 | 1919 × 4080 | 0 / 272 | yes |
| groups | 100 | elk | 195.5 | 211.8 | 5.6 | 0 / 0 | 0 | 0 | 0 | 153 | 4.54 | 606 | 1266 × 7378 | 143 / 526 | yes |
| groups | 500 | dot | failed: Rejected graph: The drawing is larger than 16384 points |
| groups | 500 | elk | 1180.3 | 1219.7 | 24.2 | 0 / 0 | 0 | 0 | 0 | 852 | 5.22 | 670 | 1916 × 35366 | 10 / 78 | yes |
| groups, ports | 25 | dot | 14.3 | 14.4 | 4.4 | 0 / 0 | 0 | 1 | 0 | 15 | 0.77 | 273 | 1137 × 1099 | 0 / 165 | yes |
| groups, ports | 25 | elk | failed: crash, signal 4 |
| groups, ports | 100 | dot | 49.5 | 58.9 | 6.7 | 0 / 0 | 0 | 0 | 0 | 89 | 0.76 | 331 | 1919 × 4080 | 12 / 282 | yes |
| groups, ports | 100 | elk | failed: crash, signal 4 |
| groups, ports | 500 | dot | failed: Rejected graph: The drawing is larger than 16384 points |
| groups, ports | 500 | elk | failed: crash, signal 4 |

- **Turns** are all changes of direction in units of 90°, so curves and corners can be compared. **Crossings** are counted between flattened routes.
- **Moved after edit** adds one node with one edge and reports how far the other nodes move, apart from a common shift.
- **Peak MB** is the growth of the resident memory during the first layout.
- **Repeatable** compares all runs in one process and the exact geometry of two processes. ElkSwift gives a different result per process for the plain graph with 500 nodes. That rules out caching or comparing its geometry between launches.
- dot refuses the largest graphs with groups: Swift-GraphViz limits a drawing to 16,384 points per side. ElkSwift draws them 35,366 points high.

Linux x86_64 in a container with 4 cores, Swift 6.4.2, release build, 2026-12-23. Two runs to warm up, then 30 samples (10 for 500 nodes). Other work ran on the machine at times, so treat differences below 30% as noise. CI repeats all of it on Apple silicon and keeps the tables in the artifact `elk-comparison`.

## Time limit and cancellation

`ELK.layout` takes a timeout and checks it between phases: with 1 ms, a graph of 200 nodes and 597 edges stopped after about 10 ms and threw. There is no way to stop a layout from outside, so an obsolete request runs on until it ends or times out; `GraphLayoutSession` drops its result. Graphviz has neither a timeout nor cancellation. Both need the limits on graph size.

## Repeat it

With Swift-GraphViz as a sibling and its bridge built, see the [integration package](Profiles.md#run-the-examples):

```sh
cd Experiments/ElkComparison
swift test
swift run -c release elk-comparison robust
swift run -c release elk-comparison
swift run -c release elk-comparison images /tmp/elk
```
