# Work in both repositories

Use sibling checkouts of [Swift-Graph-Graphics](https://github.com/ThorFuchs/Swift-Graph-Graphics) and [Swift-GraphViz](https://github.com/ThorFuchs/Swift-GraphViz). Inspect branches, open reviews and local edits first, and preserve unrelated work. Read [the graphics plan](Plan.md), [the bridge plan](https://github.com/ThorFuchs/Swift-GraphViz/blob/main/Documentation/LayoutPlan.md) and the linked issues.

All work packages are implemented; [the plan](Plan.md) lists what is left. Publication, the move of the Graphviz provider into the distributable package, and downstream applications need separate approval.

## Rules

- Keep developer-specific paths and unreleased pins out of the root package. The packages in `Integrations` and `Experiments` use relative sibling paths.
- Swift-GraphViz owns units and the direction of y. Convert nothing twice.
- Build the bridge from source for joint work. Check a clean checkout with the released binary separately.
- ElkSwift stays pinned to the measured revision and outside of every product.

## Checks

```sh
swift test
swift test -c release
swift test --traits VectorKit --scratch-path .build-vectorkit     # macOS
cd ../Swift-GraphViz
cargo test --manifest-path Rust/Cargo.toml --locked --release
cargo clippy --manifest-path Rust/Cargo.toml --locked --release -- -D warnings
Scripts/build-xcframework.sh aarch64-apple-darwin aarch64-apple-ios-sim
swift test --manifest-cache none
swift test -c release
cd ../Swift-Graph-Graphics/Integrations/Graphviz && swift test
cd ../../Experiments/ElkComparison && swift test
```

The XCFramework command assumes Apple silicon. Without `Artifacts/`, `GraphvizEngine.supportsLayout` is false and the layout tests of Swift-GraphViz are skipped, so a green run doesn't cover the new interface. Follow both CI workflows for the simulator and Xcode versions.
