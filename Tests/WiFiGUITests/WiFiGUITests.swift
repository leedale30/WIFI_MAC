import Foundation
import Testing
@testable import WiFiAnalysis
@testable import WiFiDomain
@testable import WiFiGUI
@testable import WiFiReports

struct WiFiGUITests {
    @Test
    func emptyStateUsesFirstLaunchGuidanceWithoutCapabilities() {
        let emptyState = WiFiGUIEmptyState.make(capabilities: nil)

        #expect(emptyState.kind == .firstLaunch)
        #expect(emptyState.title == "Run Your First Scan")
        #expect(emptyState.details.contains {
            $0.contains("Exports stay on-device and reuse the shared reporting layer used by the CLI.")
        })
    }

    @Test
    func emptyStateFallsBackToFirstLaunchGuidanceWhenAUsableBackendExists() {
        let emptyState = WiFiGUIEmptyState.make(capabilities: Self.availableCapabilities)

        #expect(emptyState.kind == .firstLaunch)
        #expect(emptyState.title == "Run Your First Scan")
        #expect(emptyState.details.contains {
            $0.contains("shared reporting layer")
        } == false)
    }

    @Test
    func emptyStateExplainsCapabilityFailureWhenNoBackendCanRun() {
        let emptyState = WiFiGUIEmptyState.make(capabilities: Self.unavailableCapabilities)

        #expect(emptyState.kind == .capabilityUnavailable)
        #expect(emptyState.title == "Wi-Fi Scan Capability Is Unavailable")
        #expect(emptyState.details.contains { $0.contains("airport: not present") })
        #expect(emptyState.details.contains { $0.contains("CoreWLAN: blocked") })
    }

    @Test
    func exportPayloadUsesSharedReportRendererOutput() throws {
        let context = WiFiGUIContext(
            snapshot: Self.currentSnapshot,
            history: [Self.previousSnapshot]
        )

        let textPayload = try context.exportPayload(format: .text)
        let jsonPayload = try context.exportPayload(format: .json)

        #expect(textPayload.filename.hasSuffix(".txt"))
        #expect(textPayload.text.contains("Wi-Fi Analyzer Report"))
        #expect(textPayload.text.contains("Provenance:"))
        #expect(textPayload.text.contains("Ranked Recommendations:"))
        #expect(textPayload.text.contains("Scope Limits:"))

        #expect(jsonPayload.filename.hasSuffix(".json"))
        #expect(jsonPayload.text.contains(#""schemaVersion" : "1.0""#))
        #expect(jsonPayload.text.contains(#""provenance""#))
        #expect(jsonPayload.text.contains(#""warnings""#))
        #expect(jsonPayload.text.contains(#""scopeLimitations""#))
    }

    @Test
    func exportPayloadRequiresSnapshotForExportFlowValidation() {
        let context = WiFiGUIContext(
            snapshot: nil,
            history: [],
            capabilityReport: Self.availableCapabilities
        )

        #expect(throws: WiFiGUIExportError.missingSnapshot) {
            try context.exportPayload(format: .json)
        }
    }

    @Test
    func comparisonsSummarizeHistoryDeltas() {
        let context = WiFiGUIContext(
            snapshot: Self.currentSnapshot,
            history: [Self.previousSnapshot]
        )

        let comparison = context.comparisons.first

        #expect(comparison?.networkDelta == 1)
        #expect(comparison?.summary.contains("Network count is up by 1") == true)
        #expect(comparison?.currentRecommendation.isEmpty == false)
        #expect(comparison?.previousRecommendation.isEmpty == false)
    }

    @Test
    func scanStateSortsNetworksAndExposesEffectiveCapabilities() {
        let context = WiFiGUIContext(
            snapshot: Self.currentSnapshot,
            history: [Self.previousSnapshot]
        )

        #expect(context.emptyState == nil)
        #expect(context.effectiveCapabilities == Self.availableCapabilities)
        #expect(context.sortedObservations.map(\.id) == ["current-2", "current-1"])
        #expect(context.analysis?.recommendations.isEmpty == false)
        #expect(context.report?.summary.networkCount == 2)
        #expect(context.scopeLimitations.contains { $0.contains("Same-LAN probing is unavailable in stock builds unless a custom probe implementation is injected.") })
    }

    @Test
    func historyStateStaysEmptyWithoutPriorSnapshots() {
        let context = WiFiGUIContext(
            snapshot: Self.currentSnapshot,
            history: []
        )

        #expect(context.comparisons.isEmpty)
        #expect(context.analysis != nil)
    }
}

private extension WiFiGUITests {
    static let availableCapabilities = CapabilityReport(
        airport: CapabilityDetail(
            name: "airport",
            state: .available,
            isPreferred: true,
            path: "/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport",
            detail: "present"
        ),
        coreWLAN: CapabilityDetail(
            name: "CoreWLAN",
            state: .available,
            detail: "available"
        ),
        diagnostics: [],
        recommendedBackend: .airport
    )

    static let unavailableCapabilities = CapabilityReport(
        airport: CapabilityDetail(
            name: "airport",
            state: .unavailable,
            path: nil,
            detail: "not present"
        ),
        coreWLAN: CapabilityDetail(
            name: "CoreWLAN",
            state: .unavailable,
            detail: "blocked"
        ),
        diagnostics: [],
        recommendedBackend: nil
    )

    static let previousSnapshot = ScanSnapshot(
        capturedAt: Date(timeIntervalSince1970: 10),
        interfaceName: "en0",
        capabilities: availableCapabilities,
        observations: [
            observation(
                id: "prev-1",
                ssid: "Main24",
                rssi: -48,
                noise: -92,
                band: .band2GHz,
                channel: 1,
                width: .mhz20
            )
        ],
        warnings: [],
        recommendations: [],
        merlinEvidence: [],
        sameLANFingerprints: [],
        supportedExports: [
            ExportContract(format: "json", includesProvenance: true, includesWarnings: true),
            ExportContract(format: "text", includesProvenance: true, includesWarnings: true)
        ]
    )

    static let currentSnapshot = ScanSnapshot(
        capturedAt: Date(timeIntervalSince1970: 20),
        interfaceName: "en0",
        capabilities: availableCapabilities,
        observations: [
            observation(
                id: "current-1",
                ssid: "Main24",
                rssi: -48,
                noise: -92,
                band: .band2GHz,
                channel: 1,
                width: .mhz20
            ),
            observation(
                id: "current-2",
                ssid: "Main5",
                rssi: -44,
                noise: -95,
                band: .band5GHz,
                channel: 149,
                width: .mhz80
            )
        ],
        warnings: [
            AnalyzerWarning(
                id: "permissions-redacted",
                severity: .warning,
                category: .permissions,
                summary: "Some fields are redacted.",
                detail: "The snapshot keeps missing fields empty when macOS redacts values."
            )
        ],
        recommendations: [],
        merlinEvidence: [],
        sameLANFingerprints: [],
        supportedExports: [
            ExportContract(format: "json", includesProvenance: true, includesWarnings: true),
            ExportContract(format: "text", includesProvenance: true, includesWarnings: true)
        ]
    )

    static func observation(
        id: String,
        ssid: String,
        rssi: Int,
        noise: Int,
        band: WiFiBand,
        channel: Int,
        width: WiFiChannelWidth
    ) -> NetworkObservation {
        NetworkObservation(
            id: id,
            ssid: ssid,
            bssid: "\(id)-bssid",
            rssi: rssi,
            noise: noise,
            snr: nil,
            band: band,
            primaryChannel: channel,
            channelWidth: width,
            countryCode: "CN",
            security: "WPA2 Personal",
            isHTEnabled: width != .mhz20,
            source: SourceProvenance(backend: .airport, detail: "fixture"),
            missingFields: [
                MissingField(
                    field: .snr,
                    reason: .notReported,
                    detail: "Derived later from RSSI and noise."
                )
            ]
        )
    }
}
