import Foundation
import Testing
@testable import WiFiDomain
@testable import WiFiReports

struct ScenarioFixtureIntegrationTests {
    @Test
    func denseApartmentFixtureCarriesOverlapWarningsIntoSharedReport() {
        let renderer = WiFiReportRenderer()
        let report = renderer.report(for: Self.denseApartmentSnapshot)
        let best24GHz = report.analysis.channelAssessments
            .filter { $0.band == .band2GHz }
            .max { $0.score < $1.score }

        #expect(report.summary.networkCount == 10)
        #expect(report.analysis.warnings.contains { $0.id == "analysis-overlapping-channels" })
        #expect(report.analysis.warnings.contains { $0.id == "analysis-40mhz-interference" })
        #expect(report.summary.topRecommendation?.band == .band5GHz)
        #expect(best24GHz?.channel == 11)
    }

    @Test
    func dfsHeavyFixtureRanksNonDFSChannelsAheadInSharedReport() {
        let renderer = WiFiReportRenderer()
        let report = renderer.report(for: Self.dfsHeavyCurrentSnapshot, history: Self.dfsHeavyHistory)
        let top5GHzRecommendation = report.analysis.recommendations.first { $0.band == .band5GHz }

        #expect(report.analysis.warnings.contains { $0.id == "analysis-dfs-congestion" })
        #expect(top5GHzRecommendation?.channel.map { !(52...144).contains($0) } == true)
        #expect(top5GHzRecommendation?.reasons.contains {
            $0.contains("Non-DFS 5 GHz avoids radar-triggered channel moves")
        } == true)
    }

    @Test
    func merlinChinaMismatchFixturePreservesMerlinEvidenceAndRegionMismatchNotes() {
        let renderer = WiFiReportRenderer()
        let report = renderer.report(for: Self.merlinChinaMismatchSnapshot)

        #expect(report.analysis.regionResolution.usesConservativeChinaFallback)
        #expect(report.analysis.regionResolution.mismatchCountryCodes == ["AU"])
        #expect(report.warnings.contains { $0.id == "analysis-country-mode-hint-mismatch" })
        #expect(report.merlinEvidence.contains { $0.source == "same-lan-httpTitle:asuswrt-merlin" })
        #expect(report.merlinEvidence.contains { $0.source == "passive-aimesh-grouping" })
        #expect(report.regionNotes.contains("Country-mode mismatch signals: AU."))
    }
}

private extension ScenarioFixtureIntegrationTests {
    static let capabilities = CapabilityReport(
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

    static let denseApartmentSnapshot = ScanSnapshot(
        capturedAt: Date(timeIntervalSince1970: 100),
        interfaceName: "en0",
        capabilities: capabilities,
        observations: [
            observation(id: "dense-1", ssid: "Apartment-1", bssid: "00:00:00:00:00:01", rssi: -43, noise: -91, band: .band2GHz, channel: 1, width: .mhz20, countryCode: "US"),
            observation(id: "dense-2", ssid: "Apartment-2", bssid: "00:00:00:00:00:02", rssi: -46, noise: -91, band: .band2GHz, channel: 2, width: .mhz20, countryCode: "US"),
            observation(id: "dense-3", ssid: "Apartment-3", bssid: "00:00:00:00:00:03", rssi: -48, noise: -90, band: .band2GHz, channel: 3, width: .mhz20, countryCode: "US"),
            observation(id: "dense-4", ssid: "Apartment-4", bssid: "00:00:00:00:00:04", rssi: -49, noise: -90, band: .band2GHz, channel: 4, width: .mhz20, countryCode: "US"),
            observation(id: "dense-5", ssid: "Apartment-5", bssid: "00:00:00:00:00:05", rssi: -50, noise: -90, band: .band2GHz, channel: 6, width: .mhz40, countryCode: "US"),
            observation(id: "dense-6", ssid: "Apartment-6", bssid: "00:00:00:00:00:06", rssi: -52, noise: -91, band: .band2GHz, channel: 7, width: .mhz20, countryCode: "US"),
            observation(id: "dense-7", ssid: "Apartment-7", bssid: "00:00:00:00:00:07", rssi: -53, noise: -91, band: .band2GHz, channel: 8, width: .mhz20, countryCode: "US"),
            observation(id: "dense-8", ssid: "Apartment-8", bssid: "00:00:00:00:00:08", rssi: -54, noise: -91, band: .band2GHz, channel: 9, width: .mhz20, countryCode: "US"),
            observation(id: "dense-9", ssid: "Apartment-9", bssid: "00:00:00:00:00:09", rssi: -58, noise: -92, band: .band2GHz, channel: 10, width: .mhz20, countryCode: "US"),
            observation(id: "dense-10", ssid: "Apartment-10", bssid: "00:00:00:00:00:0A", rssi: -62, noise: -94, band: .band5GHz, channel: 149, width: .mhz80, countryCode: "US")
        ],
        warnings: []
    )

    static let dfsHeavyCurrentSnapshot = ScanSnapshot(
        capturedAt: Date(timeIntervalSince1970: 220),
        interfaceName: "en0",
        capabilities: capabilities,
        observations: [
            observation(id: "dfs-100", ssid: "DFS100", bssid: "00:00:00:00:01:00", rssi: -50, noise: -93, band: .band5GHz, channel: 100, width: .mhz80, countryCode: "US"),
            observation(id: "dfs-104", ssid: "DFS104", bssid: "00:00:00:00:01:04", rssi: -52, noise: -93, band: .band5GHz, channel: 104, width: .mhz80, countryCode: "US"),
            observation(id: "dfs-108", ssid: "DFS108", bssid: "00:00:00:00:01:08", rssi: -55, noise: -94, band: .band5GHz, channel: 108, width: .mhz80, countryCode: "US"),
            observation(id: "dfs-149", ssid: "Clean149", bssid: "00:00:00:00:01:49", rssi: -70, noise: -95, band: .band5GHz, channel: 149, width: .mhz80, countryCode: "US")
        ],
        warnings: []
    )

    static let dfsHeavyHistory = [
        ScanSnapshot(
            capturedAt: Date(timeIntervalSince1970: 200),
            interfaceName: "en0",
            capabilities: capabilities,
            observations: [
                observation(id: "dfs-100-h1", ssid: "DFS100", bssid: "00:00:00:00:02:00", rssi: -49, noise: -93, band: .band5GHz, channel: 100, width: .mhz80, countryCode: "US"),
                observation(id: "dfs-104-h1", ssid: "DFS104", bssid: "00:00:00:00:02:04", rssi: -53, noise: -93, band: .band5GHz, channel: 104, width: .mhz80, countryCode: "US"),
                observation(id: "dfs-108-h1", ssid: "DFS108", bssid: "00:00:00:00:02:08", rssi: -54, noise: -94, band: .band5GHz, channel: 108, width: .mhz80, countryCode: "US"),
                observation(id: "dfs-149-h1", ssid: "Clean149", bssid: "00:00:00:00:02:49", rssi: -69, noise: -95, band: .band5GHz, channel: 149, width: .mhz80, countryCode: "US")
            ],
            warnings: []
        ),
        ScanSnapshot(
            capturedAt: Date(timeIntervalSince1970: 210),
            interfaceName: "en0",
            capabilities: capabilities,
            observations: [
                observation(id: "dfs-100-h2", ssid: "DFS100", bssid: "00:00:00:00:03:00", rssi: -51, noise: -93, band: .band5GHz, channel: 100, width: .mhz80, countryCode: "US"),
                observation(id: "dfs-104-h2", ssid: "DFS104", bssid: "00:00:00:00:03:04", rssi: -54, noise: -93, band: .band5GHz, channel: 104, width: .mhz80, countryCode: "US"),
                observation(id: "dfs-108-h2", ssid: "DFS108", bssid: "00:00:00:00:03:08", rssi: -56, noise: -94, band: .band5GHz, channel: 108, width: .mhz80, countryCode: "US"),
                observation(id: "dfs-149-h2", ssid: "Clean149", bssid: "00:00:00:00:03:49", rssi: -68, noise: -95, band: .band5GHz, channel: 149, width: .mhz80, countryCode: "US")
            ],
            warnings: []
        )
    ]

    static let merlinChinaMismatchSnapshot = ScanSnapshot(
        capturedAt: Date(timeIntervalSince1970: 300),
        interfaceName: "en0",
        capabilities: capabilities,
        observations: [
            observation(id: "merlin-main-24", ssid: "ZenWiFi Home 2G", bssid: "3C:7C:3F:00:10:01", rssi: -47, noise: -91, band: .band2GHz, channel: 1, width: .mhz20, countryCode: "CN"),
            observation(id: "merlin-main-5", ssid: "ZenWiFi Home 5G", bssid: "3C:7C:3F:00:10:02", rssi: -45, noise: -92, band: .band5GHz, channel: 149, width: .mhz80, countryCode: "CN"),
            observation(id: "merlin-guest", ssid: "ZenWiFi Home Guest", bssid: "3C:7C:3F:00:10:03", rssi: -56, noise: -91, band: .band5GHz, channel: 153, width: .mhz80, countryCode: "AU"),
            observation(id: "merlin-node", ssid: "ZenWiFi Home Mesh Node", bssid: "3C:7C:3F:00:10:04", rssi: -58, noise: -92, band: .band5GHz, channel: 100, width: .mhz80, countryCode: "AU"),
            observation(id: "merlin-iot", ssid: "ZenWiFi Home IoT", bssid: "3C:7C:3F:00:10:05", rssi: -60, noise: -91, band: .band2GHz, channel: 6, width: .mhz20, countryCode: "CN")
        ],
        warnings: [],
        sameLANFingerprints: [
            SameLANFingerprintEvidence(
                kind: .httpTitle,
                value: "ASUSWRT-Merlin",
                source: "http://router.asus.com",
                detail: "Router admin page title contained ASUSWRT-Merlin branding."
            )
        ],
        supportedExports: [
            ExportContract(format: "json", includesProvenance: true, includesWarnings: true),
            ExportContract(format: "text", includesProvenance: true, includesWarnings: true)
        ]
    )

    static func observation(
        id: String,
        ssid: String,
        bssid: String,
        rssi: Int,
        noise: Int,
        band: WiFiBand,
        channel: Int,
        width: WiFiChannelWidth,
        countryCode: String
    ) -> NetworkObservation {
        NetworkObservation(
            id: id,
            ssid: ssid,
            bssid: bssid,
            rssi: rssi,
            noise: noise,
            snr: nil,
            band: band,
            primaryChannel: channel,
            channelWidth: width,
            countryCode: countryCode,
            security: "WPA2 Personal",
            isHTEnabled: width != .mhz20,
            source: SourceProvenance(backend: .airport, detail: "fixture"),
            missingFields: [
                MissingField(
                    field: .snr,
                    reason: .notReported,
                    detail: "SNR can be derived from RSSI and noise during analysis."
                )
            ]
        )
    }
}
