import Foundation
import SwiftUI
import UniformTypeIdentifiers
import WiFiAnalysis
import WiFiDomain
import WiFiReports

public enum WiFiGUISection: String, CaseIterable, Identifiable, Sendable {
    case dashboard
    case networks
    case channels
    case history

    public var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard:
            return "Dashboard"
        case .networks:
            return "Networks"
        case .channels:
            return "Channel Analysis"
        case .history:
            return "History & Comparison"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard:
            return "rectangle.grid.2x2"
        case .networks:
            return "tablecells"
        case .channels:
            return "waveform.path.ecg.rectangle"
        case .history:
            return "clock.arrow.trianglehead.counterclockwise.rotate.90"
        }
    }
}

public enum WiFiGUIEmptyStateKind: Sendable {
    case firstLaunch
    case capabilityUnavailable
}

public struct WiFiGUIEmptyState: Equatable, Sendable {
    public let kind: WiFiGUIEmptyStateKind
    public let title: String
    public let message: String
    public let details: [String]

    public init(
        kind: WiFiGUIEmptyStateKind,
        title: String,
        message: String,
        details: [String]
    ) {
        self.kind = kind
        self.title = title
        self.message = message
        self.details = details
    }

    static func make(capabilities: CapabilityReport?) -> WiFiGUIEmptyState {
        guard let capabilities else {
            return WiFiGUIEmptyState(
                kind: .firstLaunch,
                title: "Run Your First Scan",
                message: "Start with a local scan to populate the dashboard, network table, channel rankings, and report exports.",
                details: [
                    "macOS can redact SSID, BSSID, noise, or other Wi-Fi fields until the system grants access.",
                    "The app keeps missing data empty and surfaces warnings instead of inventing values.",
                    "Exports stay on-device and reuse the shared reporting layer used by the CLI.",
                    "China-oriented guidance stays hint-only unless the product eventually gains an explicit physical-region selector."
                ]
            )
        }

        let airportUnavailable = capabilities.airport.state == .unavailable
        let coreWLANUnavailable = capabilities.coreWLAN.state == .unavailable
        if airportUnavailable && coreWLANUnavailable && capabilities.recommendedBackend == nil {
            return WiFiGUIEmptyState(
                kind: .capabilityUnavailable,
                title: "Wi-Fi Scan Capability Is Unavailable",
                message: "This Mac does not currently expose a usable Wi-Fi acquisition path, so the app cannot collect a first snapshot yet.",
                details: [
                    "airport: \(capabilities.airport.detail)",
                    "CoreWLAN: \(capabilities.coreWLAN.detail)",
                    "Until one backend becomes available, the dashboard and exports stay empty by design."
                ]
            )
        }

        var details = [
            "Grant any required Wi-Fi or location-related access before the first scan if macOS prompts for it.",
            "Some private `airport` integrations are unstable across macOS releases, so the app reports the fallback backend honestly.",
            "Same-LAN router probing is unavailable in stock builds unless a custom probe is injected."
        ]

        if airportUnavailable {
            details.append("`airport` is unavailable on this Mac, so first scans will rely on the fallback capture path when possible.")
        }

        if coreWLANUnavailable {
            details.append("CoreWLAN access is limited on this host, which can reduce scan fidelity or block capture entirely.")
        }

        return WiFiGUIEmptyState(
            kind: .firstLaunch,
            title: "Run Your First Scan",
            message: "Once a snapshot is available, the app shows dashboard metrics, channel recommendations, network details, history comparisons, and reusable exports.",
            details: details
        )
    }
}

public enum WiFiGUIExportFormat: String, CaseIterable, Sendable {
    case json
    case text

    var title: String {
        switch self {
        case .json:
            return "Export JSON"
        case .text:
            return "Export Text"
        }
    }

    var contentType: UTType {
        switch self {
        case .json:
            return .json
        case .text:
            return .plainText
        }
    }

    var fileExtension: String {
        switch self {
        case .json:
            return "json"
        case .text:
            return "txt"
        }
    }
}

public enum WiFiGUIExportError: LocalizedError {
    case missingSnapshot

    public var errorDescription: String? {
        switch self {
        case .missingSnapshot:
            return "A scan snapshot is required before the app can export a report."
        }
    }
}

public struct WiFiGUIExportPayload: Sendable {
    public let format: WiFiGUIExportFormat
    public let filename: String
    public let text: String

    public init(format: WiFiGUIExportFormat, filename: String, text: String) {
        self.format = format
        self.filename = filename
        self.text = text
    }

    var data: Data {
        Data(text.utf8)
    }
}

public struct WiFiGUIComparisonSummary: Identifiable, Hashable, Sendable {
    public let id: String
    public let capturedAt: Date
    public let networkDelta: Int
    public let confidenceDelta: Double
    public let stabilityDelta: Double
    public let previousRecommendation: String
    public let currentRecommendation: String
    public let recommendationChanged: Bool
    public let summary: String

    public init(
        id: String,
        capturedAt: Date,
        networkDelta: Int,
        confidenceDelta: Double,
        stabilityDelta: Double,
        previousRecommendation: String,
        currentRecommendation: String,
        recommendationChanged: Bool,
        summary: String
    ) {
        self.id = id
        self.capturedAt = capturedAt
        self.networkDelta = networkDelta
        self.confidenceDelta = confidenceDelta
        self.stabilityDelta = stabilityDelta
        self.previousRecommendation = previousRecommendation
        self.currentRecommendation = currentRecommendation
        self.recommendationChanged = recommendationChanged
        self.summary = summary
    }
}

public struct WiFiGUIContext {
    public let snapshot: ScanSnapshot?
    public let history: [ScanSnapshot]
    public let capabilityReport: CapabilityReport?
    private let analyzer: SnapshotAnalyzer
    private let renderer: WiFiReportRenderer

    public init(
        snapshot: ScanSnapshot?,
        history: [ScanSnapshot] = [],
        capabilityReport: CapabilityReport? = nil,
        analyzer: SnapshotAnalyzer = SnapshotAnalyzer(),
        renderer: WiFiReportRenderer = WiFiReportRenderer()
    ) {
        self.snapshot = snapshot
        self.history = history.sorted { $0.capturedAt > $1.capturedAt }
        self.capabilityReport = capabilityReport
        self.analyzer = analyzer
        self.renderer = renderer
    }

    public var effectiveCapabilities: CapabilityReport? {
        snapshot?.capabilities ?? capabilityReport
    }

    public var analysis: SnapshotAnalysisSummary? {
        guard let snapshot else {
            return nil
        }
        return analyzer.analyze(snapshot: snapshot, history: history)
    }

    public var report: WiFiAnalysisReport? {
        guard let snapshot else {
            return nil
        }
        return renderer.report(for: snapshot, history: history)
    }

    public var scopeLimitations: [String] {
        if let report {
            return report.scopeLimitations
        }

        return [
            "macOS can redact or omit Wi-Fi fields that dedicated spectrum tools would expose.",
            "Private `airport` access is best-effort only and can disappear on future macOS releases.",
            "Same-LAN probing is unavailable unless a custom probe implementation is injected."
        ]
    }

    public var emptyState: WiFiGUIEmptyState? {
        guard snapshot == nil else {
            return nil
        }
        return WiFiGUIEmptyState.make(capabilities: effectiveCapabilities)
    }

    public var sortedObservations: [NetworkObservation] {
        guard let snapshot else {
            return []
        }

        return snapshot.observations.sorted { lhs, rhs in
            let leftRSSI = lhs.rssi ?? Int.min
            let rightRSSI = rhs.rssi ?? Int.min
            if leftRSSI == rightRSSI {
                return lhs.id < rhs.id
            }
            return leftRSSI > rightRSSI
        }
    }

    public var metricsByObservationID: [String: ObservationMetrics] {
        Dictionary(uniqueKeysWithValues: (analysis?.observationMetrics ?? []).map { ($0.observationID, $0) })
    }

    public var comparisons: [WiFiGUIComparisonSummary] {
        guard let snapshot, let currentAnalysis = analysis else {
            return []
        }

        let currentRecommendation = currentAnalysis.recommendations.first.map(Self.recommendationLabel(for:)) ?? "No ranked recommendation"

        return history.map { previousSnapshot in
            let previousAnalysis = analyzer.analyze(snapshot: previousSnapshot)
            let previousRecommendation = previousAnalysis.recommendations.first.map(Self.recommendationLabel(for:)) ?? "No ranked recommendation"
            let networkDelta = snapshot.observations.count - previousSnapshot.observations.count
            let confidenceDelta = currentAnalysis.confidence - previousAnalysis.confidence
            let stabilityDelta = currentAnalysis.stabilityScore - previousAnalysis.stabilityScore
            let recommendationChanged = previousRecommendation != currentRecommendation
            let summary = Self.comparisonSummary(
                networkDelta: networkDelta,
                confidenceDelta: confidenceDelta,
                stabilityDelta: stabilityDelta,
                previousRecommendation: previousRecommendation,
                currentRecommendation: currentRecommendation,
                recommendationChanged: recommendationChanged
            )

            return WiFiGUIComparisonSummary(
                id: previousSnapshot.capturedAt.ISO8601Format(),
                capturedAt: previousSnapshot.capturedAt,
                networkDelta: networkDelta,
                confidenceDelta: confidenceDelta,
                stabilityDelta: stabilityDelta,
                previousRecommendation: previousRecommendation,
                currentRecommendation: currentRecommendation,
                recommendationChanged: recommendationChanged,
                summary: summary
            )
        }
    }

    public func exportPayload(format: WiFiGUIExportFormat) throws -> WiFiGUIExportPayload {
        guard let snapshot else {
            throw WiFiGUIExportError.missingSnapshot
        }

        let report = renderer.report(for: snapshot, history: history)
        let filename = "wifi-analysis-\(Self.safeTimestamp(snapshot.capturedAt)).\(format.fileExtension)"
        let text: String

        switch format {
        case .json:
            text = try renderer.renderJSON(report: report)
        case .text:
            text = renderer.renderText(report: report)
        }

        return WiFiGUIExportPayload(format: format, filename: filename, text: text)
    }

    private static func comparisonSummary(
        networkDelta: Int,
        confidenceDelta: Double,
        stabilityDelta: Double,
        previousRecommendation: String,
        currentRecommendation: String,
        recommendationChanged: Bool
    ) -> String {
        let networkPhrase = if networkDelta == 0 {
            "Network count is unchanged"
        } else if networkDelta > 0 {
            "Network count is up by \(networkDelta)"
        } else {
            "Network count is down by \(abs(networkDelta))"
        }

        let confidencePoints = Int((confidenceDelta * 100).rounded())
        let confidencePhrase = if confidencePoints == 0 {
            "confidence is steady"
        } else if confidencePoints > 0 {
            "confidence improved by \(confidencePoints) pts"
        } else {
            "confidence dropped by \(abs(confidencePoints)) pts"
        }

        let stabilityPoints = Int((stabilityDelta * 100).rounded())
        let stabilityPhrase = if stabilityPoints == 0 {
            "stability is steady"
        } else if stabilityPoints > 0 {
            "stability improved by \(stabilityPoints) pts"
        } else {
            "stability dropped by \(abs(stabilityPoints)) pts"
        }

        if recommendationChanged {
            return "\(networkPhrase), \(confidencePhrase), and the top recommendation changed from \(previousRecommendation) to \(currentRecommendation); \(stabilityPhrase)."
        }

        return "\(networkPhrase), \(confidencePhrase), the top recommendation stayed at \(currentRecommendation), and \(stabilityPhrase)."
    }

    private static func recommendationLabel(for recommendation: Recommendation) -> String {
        let band = recommendation.band?.rawValue ?? "unknown"
        let channel = recommendation.channel.map(String.init) ?? "n/a"
        return "\(band) ch \(channel)"
    }

    private static func safeTimestamp(_ date: Date) -> String {
        var timestamp = date.ISO8601Format()
        timestamp.removeAll { character in
            character == ":" || character == "/"
        }
        return timestamp.replacingOccurrences(of: "T", with: "-")
    }
}

public struct WiFiGUIExportDocument: FileDocument {
    public static let readableContentTypes: [UTType] = [.json, .plainText]

    public let data: Data
    public let contentType: UTType

    public init(payload: WiFiGUIExportPayload) {
        self.data = payload.data
        self.contentType = payload.format.contentType
    }

    public init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
        self.contentType = configuration.contentType
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
