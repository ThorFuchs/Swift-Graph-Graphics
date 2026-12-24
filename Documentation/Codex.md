# Work in both repositories

Use sibling checkouts of [Swift-Graph-Graphics](https://github.com/ThorFuchs/Swift-Graph-Graphics) and [Swift-GraphViz](https://github.com/ThorFuchs/Swift-GraphViz). Inspect branches, open reviews and local edits first, and preserve unrelated work. Read [the graphics plan](Plan.md), [the bridge plan](https://github.com/ThorFuchs/Swift-GraphViz/blob/main/Documentation/LayoutPlan.md) and the linked issues.

All work packages are implemented; [the plan](Plan.md) lists what is left. A change to `VERSION` on `main` publishes a release, so it needs separate approval, as do downstream applications.

## Rules

- Keep developer-specific paths and unreleased pins out of the root package. To try an unreleased Swift-GraphViz, run `swift package edit Swift-GraphViz --path ../Swift-GraphViz` and don't commit it.
- Swift-GraphViz owns units and the direction of y. Convert nothing twice.
- Build the bridge from source for joint work. Check a clean checkout with the released binary separately.
- Graphviz is the only automatic graph provider. ElkSwift was compared and [not adopted](ElkComparison.md).

## Checks

```sh
swift test
swift test -c release
swift test --traits VectorKit --scratch-path .build-vectorkit     # macOS
swift test --traits Graphviz                                      # macOS
Scripts/check-consumer.sh                                         # no dependencies
Scripts/check-consumer.sh graphviz                                # macOS
cd ../Swift-GraphViz
cargo test --manifest-path Rust/Cargo.toml --locked --release
cargo clippy --manifest-path Rust/Cargo.toml --locked --release -- -D warnings
Scripts/build-xcframework.sh aarch64-apple-darwin aarch64-apple-ios-sim
swift test --manifest-cache none
swift test -c release
```

The XCFramework command assumes Apple silicon. Without `Artifacts/`, `GraphvizEngine.supportsLayout` is false and the layout tests of Swift-GraphViz are skipped, so a green run doesn't cover the new interface. Follow both CI workflows for the simulator and Xcode versions.
