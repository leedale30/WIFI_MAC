import Foundation

public enum ArchitectureLayer: String, Codable, Sendable {
    case acquisition
    case analysis
    case presentation
    case diagnostics
}

public struct BoundaryRule: Codable, Sendable, Hashable {
    public let producer: ArchitectureLayer
    public let consumer: ArchitectureLayer
    public let rule: String

    public init(producer: ArchitectureLayer, consumer: ArchitectureLayer, rule: String) {
        self.producer = producer
        self.consumer = consumer
        self.rule = rule
    }
}

public enum ArchitectureBoundaries {
    public static let hardRules: [BoundaryRule] = [
        BoundaryRule(
            producer: .acquisition,
            consumer: .analysis,
            rule: "Acquisition emits normalized scan snapshots and capability facts only. It does not rank channels, infer Merlin confidence, or speculate about missing values."
        ),
        BoundaryRule(
            producer: .analysis,
            consumer: .presentation,
            rule: "Analysis consumes shared contracts and emits recommendations, warnings, and evidence. Presentation renders those results without mutating the underlying evidence."
        ),
        BoundaryRule(
            producer: .acquisition,
            consumer: .diagnostics,
            rule: "Optional diagnostics stay isolated from primary scan acquisition so the analyzer can disclose them as supplemental evidence with independent provenance."
        ),
        BoundaryRule(
            producer: .presentation,
            consumer: .analysis,
            rule: "CLI and GUI interactions may request analysis, but user interface code must not implement RF logic or backend-specific parsing."
        )
    ]
}
