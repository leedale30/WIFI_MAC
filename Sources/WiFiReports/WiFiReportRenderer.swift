import Foundation
import WiFiAnalysis
import WiFiDomain

public struct WiFiReportSummary: Codable, Sendable, Hashable {
    public let capturedAt: Date
    public let interfaceName: String?
    public let networkCount: Int
    public let strongestRSSI: Int?
    public let stabilityScore: Double
    public let confidence: Double
    public let confidenceLevel: ConfidenceLevel
    public let topRecommendation: Recommendation?

    public init(
        capturedAt: Date,
        interfaceName: String?,
        networkCount: Int,
        strongestRSSI: Int?,
        stabilityScore: Double,
        confidence: Double,
        confidenceLevel: ConfidenceLevel,
        topRecommendation: Recommendation?
    ) {
        self.capturedAt = capturedAt
        self.interfaceName = interfaceName
        self.networkCount = networkCount
        self.strongestRSSI = strongestRSSI
        self.stabilityScore = stabilityScore
        self.confidence = confidence
        self.confidenceLevel = confidenceLevel
        self.topRecommendation = topRecommendation
    }

    // Custom Codable so permission-denied snapshots emit explicit `null` for
    // strongestRSSI / topRecommendation / interfaceName instead of having the
    // key silently omitted by the synthesized encoder. Non-nil values encode
    // exactly as before, so existing fixtures stay byte-identical.
    private enum CodingKeys: String, CodingKey {
        case capturedAt
        case interfaceName
        case networkCount
        case strongestRSSI
        case stabilityScore
        case confidence
        case confidenceLevel
        case topRecommendation
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(capturedAt, forKey: .capturedAt)
        try container.encode(interfaceName, forKey: .interfaceName)
        try container.encode(networkCount, forKey: .networkCount)
        try container.encode(strongestRSSI, forKey: .strongestRSSI)
        try container.encode(stabilityScore, forKey: .stabilityScore)
        try container.encode(confidence, forKey: .confidence)
        try container.encode(confidenceLevel, forKey: .confidenceLevel)
        try container.encode(topRecommendation, forKey: .topRecommendation)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        capturedAt = try container.decode(Date.self, forKey: .capturedAt)
        interfaceName = try container.decodeIfPresent(String.self, forKey: .interfaceName)
        networkCount = try container.decode(Int.self, forKey: .networkCount)
        strongestRSSI = try container.decodeIfPresent(Int.self, forKey: .strongestRSSI)
        stabilityScore = try container.decode(Double.self, forKey: .stabilityScore)
        confidence = try container.decode(Double.self, forKey: .confidence)
        confidenceLevel = try container.decode(ConfidenceLevel.self, forKey: .confidenceLevel)
        topRecommendation = try container.decodeIfPresent(Recommendation.self, forKey: .topRecommendation)
    }
}

public struct ReportObservationSource: Codable, Sendable, Hashable {
    public let backend: AcquisitionBackendKind
    public let detail: String
    public let observationCount: Int

    public init(
        backend: AcquisitionBackendKind,
        detail: String,
        observationCount: Int
    ) {
        self.backend = backend
        self.detail = detail
        self.observationCount = observationCount
    }
}

public struct WiFiReportProvenance: Codable, Sendable, Hashable {
    public let recommendedBackend: AcquisitionBackendKind?
    public let observedBackends: [AcquisitionBackendKind]
    public let observationSources: [ReportObservationSource]
    public let supportedExports: [ExportContract]

    public init(
        recommendedBackend: AcquisitionBackendKind?,
        observedBackends: [AcquisitionBackendKind],
        observationSources: [ReportObservationSource],
        supportedExports: [ExportContract]
    ) {
        self.recommendedBackend = recommendedBackend
        self.observedBackends = observedBackends
        self.observationSources = observationSources
        self.supportedExports = supportedExports
    }
}

public struct WiFiAnalysisReport: Codable, Sendable, Hashable {
    public let schemaVersion: String
    public let snapshot: ScanSnapshot
    public let analysis: SnapshotAnalysisSummary
    public let summary: WiFiReportSummary
    public let provenance: WiFiReportProvenance
    public let warnings: [AnalyzerWarning]
    public let regionNotes: [String]
    public let scopeLimitations: [String]
    public let merlinEvidence: [MerlinEvidence]

    public init(
        snapshot: ScanSnapshot,
        analysis: SnapshotAnalysisSummary,
        schemaVersion: String = "1.0"
    ) {
        self.schemaVersion = schemaVersion
        self.snapshot = snapshot
        self.analysis = analysis
        self.summary = WiFiReportSummary(
            capturedAt: snapshot.capturedAt,
            interfaceName: snapshot.interfaceName,
            networkCount: analysis.networkCount,
            strongestRSSI: analysis.strongestRSSI,
            stabilityScore: analysis.stabilityScore,
            confidence: analysis.confidence,
            confidenceLevel: analysis.confidenceLevel,
            topRecommendation: analysis.recommendations.first
        )
        self.provenance = WiFiReportProvenance.make(from: snapshot)
        self.warnings = analysis.warnings
        self.regionNotes = Self.makeRegionNotes(for: analysis.regionResolution)
        self.scopeLimitations = Self.makeScopeLimitations(snapshot: snapshot, analysis: analysis)
        self.merlinEvidence = analysis.merlinEvidence
    }

    private static func makeRegionNotes(for resolution: RegionResolution) -> [String] {
        var notes = resolution.notes

        if !resolution.observedCountryCodes.isEmpty {
            notes.append("Observed router country codes: \(resolution.observedCountryCodes.joined(separator: ", ")).")
        }

        if !resolution.mismatchCountryCodes.isEmpty {
            notes.append("Country-mode mismatch signals: \(resolution.mismatchCountryCodes.joined(separator: ", ")).")
        }

        if notes.isEmpty {
            notes.append("No region-specific notes were derived from the current scan evidence.")
        }

        return notes
    }
}

public struct WiFiReportRenderer {
    private let encoder: JSONEncoder
    private let analyzer: SnapshotAnalyzer

    public init(
        encoder: JSONEncoder = JSONEncoder(),
        analyzer: SnapshotAnalyzer = SnapshotAnalyzer()
    ) {
        self.encoder = encoder
        self.analyzer = analyzer
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder.dateEncodingStrategy = .iso8601
    }

    public func report(
        for snapshot: ScanSnapshot,
        history: [ScanSnapshot] = []
    ) -> WiFiAnalysisReport {
        WiFiAnalysisReport(
            snapshot: snapshot,
            analysis: analyzer.analyze(snapshot: snapshot, history: history)
        )
    }

    public func renderJSON(report: WiFiAnalysisReport) throws -> String {
        let data = try encoder.encode(report)
        return String(decoding: data, as: UTF8.self)
    }

    public func renderJSON(snapshot: ScanSnapshot) throws -> String {
        try renderJSON(report: report(for: snapshot))
    }

    public func renderText(report: WiFiAnalysisReport) -> String {
        let snapshot = report.snapshot
        let analysis = report.analysis
        let regionSummary = Self.regionSummary(for: analysis.regionResolution)
        let backendSummary = Self.backendSummary(for: report.provenance)
        let merlinConfirmationCount = report.merlinEvidence.filter { $0.kind == .confirmedMerlin }.count
        let merlinHintCount = report.merlinEvidence.count - merlinConfirmationCount

        var lines: [String] = [
            "Wi-Fi Analyzer Report",
            "Captured: \(report.summary.capturedAt.ISO8601Format())",
            "Interface: \(report.summary.interfaceName ?? "unknown")",
            "Observed networks: \(report.summary.networkCount)",
            "Source backends: \(backendSummary)",
            "Strongest RSSI: \(Self.string(for: report.summary.strongestRSSI, suffix: " dBm"))",
            "Stability: \(Self.percent(report.summary.stabilityScore))",
            "Confidence: \(Self.percent(report.summary.confidence)) (\(report.summary.confidenceLevel.rawValue))",
            "Region: \(regionSummary)",
            "Same-LAN fingerprints: \(snapshot.sameLANFingerprints.count)"
        ]

        lines.append("")
        lines.append("Top Findings:")
        if let topRecommendation = report.summary.topRecommendation {
            lines.append(
                "- \(topRecommendation.title) [score: \(Self.scoreString(topRecommendation.score)), confidence: \(Self.percent(topRecommendation.confidence))]"
            )
        } else {
            lines.append("- No ranked channel recommendation is available from this snapshot.")
        }
        lines.append("- \(analysis.warnings.count) warning(s) require review before making a final channel change.")
        if let firstRegionNote = analysis.regionResolution.notes.first {
            lines.append("- \(firstRegionNote)")
        }
        if let strongestObservation = Self.strongestObservation(in: snapshot.observations) {
            lines.append("- Strongest observed network: \(Self.networkSummary(for: strongestObservation))")
        }
        if !report.merlinEvidence.isEmpty {
            lines.append("- Merlin confirmations: \(merlinConfirmationCount); ASUS/topology hints: \(merlinHintCount).")
        }

        lines.append("")
        lines.append("Warnings:")
        if report.warnings.isEmpty {
            lines.append("- No warnings.")
        } else {
            for warning in report.warnings {
                lines.append("- [\(warning.severity.rawValue.uppercased())] \(warning.summary)")
            }
        }

        lines.append("")
        lines.append("Region Notes:")
        for note in report.regionNotes {
            lines.append("- \(note)")
        }

        lines.append("")
        lines.append("Scope Limits:")
        for limitation in report.scopeLimitations {
            lines.append("- \(limitation)")
        }

        lines.append("")
        lines.append("Merlin Evidence & Hints:")
        if report.merlinEvidence.isEmpty {
            lines.append("- No Merlin-specific evidence was observed.")
        } else {
            for evidence in report.merlinEvidence {
                lines.append(
                    "- \(Self.merlinEvidenceLabel(for: evidence.kind)): \(evidence.summary) | confidence: \(Self.percent(evidence.confidence)) | source: \(evidence.source)"
                )
            }
        }

        lines.append("")
        lines.append("Provenance:")
        lines.append("- Recommended backend: \(report.provenance.recommendedBackend?.rawValue ?? "unknown")")
        lines.append("- Observed backends: \(backendSummary)")
        if report.provenance.observationSources.isEmpty {
            lines.append("- No per-network provenance entries were captured in this snapshot.")
        } else {
            for source in report.provenance.observationSources {
                lines.append(
                    "- \(source.backend.rawValue) | observations: \(source.observationCount) | \(source.detail)"
                )
            }
        }
        lines.append("- Supported exports: \(Self.supportedExportsSummary(report.provenance.supportedExports))")

        lines.append("")
        lines.append("Ranked Recommendations:")
        if analysis.recommendations.isEmpty {
            lines.append("- No channel recommendation is currently available.")
        } else {
            for (index, recommendation) in analysis.recommendations.prefix(5).enumerated() {
                let channel = recommendation.channel.map(String.init) ?? "n/a"
                let band = recommendation.band?.rawValue ?? "unknown"
                let width = recommendation.channelWidth?.rawValue ?? "unknown"
                lines.append(
                    "\(index + 1). \(recommendation.title) | band: \(band) | channel: \(channel) | width: \(width) | score: \(Self.scoreString(recommendation.score)) | confidence: \(Self.percent(recommendation.confidence))"
                )
                for reason in recommendation.reasons.prefix(2) {
                    lines.append("   - \(reason)")
                }
            }
        }

        lines.append("")
        lines.append("Observed Networks:")
        if snapshot.observations.isEmpty {
            lines.append("- No networks were captured.")
        } else {
            for observation in snapshot.observations.sorted(by: Self.networkSortOrder) {
                lines.append("- \(Self.networkSummary(for: observation))")
            }
        }

        return lines.joined(separator: "\n")
    }

    public func renderText(snapshot: ScanSnapshot) -> String {
        renderText(report: report(for: snapshot))
    }
}

private extension WiFiReportRenderer {
    static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    static func scoreString(_ value: Double?) -> String {
        guard let value else {
            return "n/a"
        }
        return String(format: "%.1f", value)
    }

    static func string(for value: Int?, suffix: String = "") -> String {
        guard let value else {
            return "n/a"
        }
        return "\(value)\(suffix)"
    }

    static func backendSummary(for provenance: WiFiReportProvenance) -> String {
        let backends = provenance.observedBackends.map(\.rawValue)
        if backends.isEmpty {
            return provenance.recommendedBackend?.rawValue ?? "unknown"
        }
        return backends.joined(separator: ", ")
    }

    static func regionSummary(for resolution: RegionResolution) -> String {
        let country = resolution.inferredCountryCode ?? "unknown"
        if resolution.appliesChinaPolicy {
            return "\(country) [China-safe policy active]"
        }
        if resolution.usesConservativeChinaFallback {
            return "\(country) [router-country hint only; no explicit physical region selected]"
        }
        return "\(country) [\(resolution.confidenceLevel.rawValue) confidence]"
    }

    static func merlinEvidenceLabel(for kind: MerlinEvidenceKind) -> String {
        switch kind {
        case .confirmedMerlin:
            return "Confirmed Merlin"
        case .vendorHint:
            return "ASUS vendor hint"
        case .topologyHint:
            return "Topology hint"
        }
    }

    static func strongestObservation(in observations: [NetworkObservation]) -> NetworkObservation? {
        observations.max { lhs, rhs in
            (lhs.rssi ?? Int.min) < (rhs.rssi ?? Int.min)
        }
    }

    static func networkSummary(for observation: NetworkObservation) -> String {
        let name = observation.ssid ?? observation.bssid ?? observation.id
        let band = observation.band?.rawValue ?? "unknown"
        let channel = observation.primaryChannel.map(String.init) ?? "n/a"
        let rssi = string(for: observation.rssi, suffix: " dBm")
        let snr = string(for: observation.snr, suffix: " dB")
        return "\(name) | band: \(band) | channel: \(channel) | RSSI: \(rssi) | SNR: \(snr) | source: \(observation.source.backend.rawValue)"
    }

    static func networkSortOrder(lhs: NetworkObservation, rhs: NetworkObservation) -> Bool {
        let leftRSSI = lhs.rssi ?? Int.min
        let rightRSSI = rhs.rssi ?? Int.min
        if leftRSSI == rightRSSI {
            return lhs.id < rhs.id
        }
        return leftRSSI > rightRSSI
    }

    static func supportedExportsSummary(_ contracts: [ExportContract]) -> String {
        guard !contracts.isEmpty else {
            return "none"
        }

        return contracts.map { contract in
            let flags = [
                contract.includesProvenance ? "provenance" : nil,
                contract.includesWarnings ? "warnings" : nil
            ]
            .compactMap { $0 }
            .joined(separator: ", ")

            if flags.isEmpty {
                return contract.format
            }
            return "\(contract.format) [\(flags)]"
        }
        .joined(separator: "; ")
    }
}

private extension WiFiAnalysisReport {
    static func makeScopeLimitations(
        snapshot: ScanSnapshot,
        analysis: SnapshotAnalysisSummary
    ) -> [String] {
        var limitations = [
            "macOS scan APIs can miss SSID, BSSID, noise, channel-width, or country-code fields; missing values stay empty instead of being fabricated.",
            "Private `airport` access is best-effort only and can disappear or fail on future macOS releases.",
            "Same-LAN probing is unavailable in stock builds unless a custom probe implementation is injected."
        ]

        if analysis.regionResolution.usesConservativeChinaFallback {
            limitations.append("No explicit physical region was selected, so China-oriented guidance is compatibility-only and not a legality determination.")
        }

        if snapshot.observations.contains(where: { $0.band == .band6GHz }) {
            limitations.append("6 GHz observations are surfaced when macOS exposes enough channel clues, but ranked 6 GHz planning remains out of scope in this build.")
        }

        return limitations
    }
}

private extension WiFiReportProvenance {
    static func make(from snapshot: ScanSnapshot) -> WiFiReportProvenance {
        let observedBackends = Array(Set(snapshot.observations.map(\.source.backend)))
            .sorted { $0.rawValue < $1.rawValue }

        let observationSources = Dictionary(
            grouping: snapshot.observations,
            by: { observation in
                "\(observation.source.backend.rawValue)|\(observation.source.detail)"
            }
        )
        .values
        .compactMap { observations -> ReportObservationSource? in
            guard let first = observations.first else {
                return nil
            }

            return ReportObservationSource(
                backend: first.source.backend,
                detail: first.source.detail,
                observationCount: observations.count
            )
        }
        .sorted { lhs, rhs in
            if lhs.backend == rhs.backend {
                return lhs.detail < rhs.detail
            }
            return lhs.backend.rawValue < rhs.backend.rawValue
        }

        return WiFiReportProvenance(
            recommendedBackend: snapshot.capabilities.recommendedBackend,
            observedBackends: observedBackends,
            observationSources: observationSources,
            supportedExports: snapshot.supportedExports
        )
    }
}
