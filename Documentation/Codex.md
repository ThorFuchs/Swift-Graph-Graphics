# Joint implementation session

Work in sibling checkouts of [Swift-Graph-Graphics](https://github.com/ThorFuchs/Swift-Graph-Graphics) and [Swift-GraphViz](https://github.com/ThorFuchs/Swift-GraphViz). Start graphics from main on a feature branch. Continue the [GraphViz draft](https://github.com/ThorFuchs/Swift-GraphViz/pull/15) on `codex/layout-geometry-preview` if still open. If it has merged, use the merged code. Inspect current branches, instructions, open reviews and local edits first. Preserve unrelated work. Read [the graphics plan](Plan.md), [the bridge plan](https://github.com/ThorFuchs/Swift-GraphViz/blob/main/Documentation/LayoutPlan.md) and each linked issue.

## Execute in order

1. Run baseline tests in both packages. Complete [GG01](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/1) and use the fixed network to start [GG04](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/4). Keep provider-independent geometry and labels usable without the solver.
2. Implement [GG02](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/2) and [GG03](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/3) in Swift, then finish GG04. Show ordered, radial and indented trees and a mind map. Test measured, multilingual labels and interaction without layout changes.
3. Complete [GV01](https://github.com/ThorFuchs/Swift-GraphViz/issues/12) and [GV02](https://github.com/ThorFuchs/Swift-GraphViz/issues/13) in Swift-GraphViz. The draft's internal preview is a starting point. Validate the wire data, normalize once and implement the typed API. Keep released clients functional. Run the existing SVG suite as well as geometry tests.
4. Implement [GG05](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/5) using the local XCFramework. During development use a separate integration harness, with SwiftPM relative paths to the sibling checkouts. Keep developer-specific paths and unreleased pins out of the distributable package. Drive both providers with the same control-flow fixture, extending it with nested groups, ports and edge labels.
5. Run [GG06](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/6) against the Graphviz baseline. Record the exact ElkSwift revision. Isolate this experiment and document whether the extra dependency earns its place.
6. Coordinate [GV03](https://github.com/ThorFuchs/Swift-GraphViz/issues/14) and [GG07](https://github.com/ThorFuchs/Swift-Graph-Graphics/issues/7). Record test outcomes, exact versions, benchmark methodology, unsupported cases, before/after illustrations and the binary release sequence. Open or update linked draft PRs in both repos. Leave publication, production dependency promotion and downstream applications for separate review.

## Essential checks

Run from Swift-Graph-Graphics and then switch to the wrapper. The XCFramework command below assumes Apple silicon. Follow the wrapper CI for the exact simulator and Xcode selection.

```sh
swift test
swift test -c release
cd ../Swift-GraphViz
cargo test --manifest-path Rust/Cargo.toml --locked --release
cargo clippy --manifest-path Rust/Cargo.toml --locked --release -- -D warnings
Scripts/build-xcframework.sh aarch64-apple-darwin aarch64-apple-ios-sim
swift test
swift test -c release
swift test -Xswiftc -DGRAPHVIZ_LAYOUT_PREVIEW --filter layoutPreview
```

Confirm the opt-in test actually executes before retiring its flag. Also build and test both packages on an iOS simulator. Validate the clean, pinned binary separately from the local build. If the release is pending, record the remaining consumer test explicitly and continue all independent work. Report results against each issue. A green build with the preview disabled does not verify the new ABI.
