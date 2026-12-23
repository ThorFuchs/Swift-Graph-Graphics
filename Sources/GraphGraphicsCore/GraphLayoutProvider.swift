// SPDX-License-Identifier: Apache-2.0

/// Names a provider and everything besides the input that decides its result.
public struct GraphLayoutIdentity: Hashable, Sendable, Codable {
    public let name, version: String
    /// Options in a fixed order, such as `indent=28;rowGap=12`.
    public let options: String
    public let seed: UInt64?

    public init(name: String, version: String, options: String = "", seed: UInt64? = nil) {
        self.name = name
        self.version = version
        self.options = options
        self.seed = seed
    }
}

/// A placement algorithm. Each one names the input it admits and returns the same scene type.
///
/// `layout` runs on the calling thread and may take long: call it through ``GraphLayoutSession``
/// from user interfaces. Hosts always choose a provider explicitly, none is substituted.
public protocol GraphLayoutProvider<Input>: Sendable {
    associatedtype Input: Hashable & Sendable
    var identity: GraphLayoutIdentity { get }
    var capabilities: Set<GraphFeature> { get }
    func layout(_ input: Input) throws -> GraphScene
}

extension GraphLayoutProvider where Input == MeasuredGraph {
    /// Throws for the first feature, in declaration order, that the graph needs and the provider lacks.
    public func requireCapabilities(for graph: MeasuredGraph) throws {
        let required = graph.requiredFeatures
        for feature in GraphFeature.allCases where !capabilities.contains(feature) {
            if let element = required[feature] {
                throw GraphIssue.unsupported(feature, provider: identity.name, element: element)
            }
        }
    }
}

/// Runs layouts away from the caller's actor, reuses the last results and drops obsolete ones.
///
/// The key is the provider identity plus the complete measured input, compared by value. Paint
/// and selection aren't part of it. New font metrics change the measured sizes and so the key.
public actor GraphLayoutSession<Provider: GraphLayoutProvider> {
    struct Key: Hashable {
        let identity: GraphLayoutIdentity
        let input: Provider.Input
    }

    private let capacity: Int
    private var cache: [(key: Key, scene: GraphScene)] = []
    private var generation = 0
    /// How often a provider ran, for tests and measurements.
    public private(set) var layoutCount = 0

    public init(capacity: Int = 8) { self.capacity = max(1, capacity) }

    /// The scene for the newest request, or `nil` if a newer request arrived meanwhile.
    ///
    /// A provider call that has already started runs to its end. Its result is cached but not returned.
    /// Errors of obsolete requests are dropped too.
    public func scene(for input: Provider.Input, using provider: Provider) async throws -> GraphScene? {
        generation += 1
        let request = generation
        let key = Key(identity: provider.identity, input: input)
        if let index = cache.firstIndex(where: { $0.key == key }) {
            let hit = cache.remove(at: index)
            cache.append(hit)
            return hit.scene
        }
        // Lets a burst of requests settle, so only the last one starts a layout.
        await Task.yield()
        guard request == generation else { return nil }
        try Task.checkCancellation()
        layoutCount += 1
        let result = await Task.detached(priority: .userInitiated) { Result { try provider.layout(input) } }.value
        if case .success(let scene) = result {
            cache.append((key, scene))
            if cache.count > capacity { cache.removeFirst() }
        }
        guard request == generation, !Task.isCancelled else { return nil }
        return try result.get()
    }

    /// Makes every running request obsolete, for example when the view disappears.
    public func cancel() { generation += 1 }
}
